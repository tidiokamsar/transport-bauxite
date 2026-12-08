package gn.sigtb.terrain.agent

import gn.sigtb.terrain.coeur.agent.AccusesAgent
import gn.sigtb.terrain.coeur.agent.ChiffreSaisies
import gn.sigtb.terrain.coeur.agent.CodeDeverrouillage
import gn.sigtb.terrain.coeur.agent.DecisionEnvoi
import gn.sigtb.terrain.coeur.agent.Geste
import gn.sigtb.terrain.coeur.agent.IssueEnvoi
import gn.sigtb.terrain.coeur.agent.JetonAcces
import gn.sigtb.terrain.coeur.agent.RegleEnvoi
import gn.sigtb.terrain.coeur.agent.SaisieEnFile
import gn.sigtb.terrain.coeur.agent.StatutHistorique
import gn.sigtb.terrain.donnees.AgentDao
import gn.sigtb.terrain.donnees.AgentLocal
import gn.sigtb.terrain.donnees.SaisieAgent
import gn.sigtb.terrain.donnees.SaisieAgentDao
import gn.sigtb.terrain.reseau.ApiAgent
import gn.sigtb.terrain.reseau.CodeArret
import gn.sigtb.terrain.reseau.CodesAgent
import gn.sigtb.terrain.reseau.EnginAgent
import gn.sigtb.terrain.reseau.ResultatApi
import gn.sigtb.terrain.securite.CoffreAgents
import gn.sigtb.terrain.securite.EtatEntree
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.security.SecureRandom
import java.time.Instant
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/** Copie locale datee des referentiels lisibles par un agent : engins et codes d'arret (affichage et choix seulement). */
interface CacheReferentiels {
    fun lire(agent: String): Pair<List<EnginAgent>, Long>?
    fun ecrire(agent: String, engins: List<EnginAgent>, luLe: Long)
    fun lireCodes(agent: String): Pair<List<CodeArret>, Long>?
    fun ecrireCodes(agent: String, codes: List<CodeArret>, luLe: Long)
}

sealed class ResultatAgent {
    data class Ok(val agent: AgentLocal) : ResultatAgent()
    data class Erreur(val message: String) : ResultatAgent()
}

sealed class EtatJeton {
    data class Valide(val jeton: String) : EtatJeton()
    /** Serveur injoignable : on reessaiera, la session reste. */
    data object HorsLigne : EtatJeton()
    /** Session refusee par le serveur : reconnexion en ligne exigee. */
    data object Refuse : EtatJeton()
}

data class BilanEnvoi(
    val envoyees: Int = 0,
    val recues: Int = 0,
    val refusees: Int = 0,
    val aReessayer: Boolean = false,
    /** Agents dont les saisies attendent une reconnexion en ligne. */
    val reconnexions: Set<String> = emptySet(),
    /** Saisies gardees en file, non envoyees : Keystore momentanement illisible. */
    val illisibles: Int = 0,
    /** Saisies definitivement illisibles (cle perdue, ligne alteree), sorties de la file au statut « illisible ». */
    val perdues: Int = 0,
    /** Saisies retenues derriere une saisie anterieure non envoyee du meme engin (ou du meme geste illisible). */
    val retenues: Int = 0,
    val message: String? = null,
)

/**
 * Espace des agents d'une tablette partagee (R6, D-283).
 *
 * - Connexion en ligne par le compte SIGTB (mot de passe jamais conserve) ; le code de
 *   deverrouillage local ouvre ensuite l'espace de l'agent, y compris hors connexion.
 * - Une saisie porte son auteur des sa creation ; elle ne part qu'avec un jeton dont le sujet
 *   est cet auteur (RegleEnvoi), un lot par auteur. Agent verrouille ou fin de poste : ses
 *   saisies partent en arriere-plan avec son propre jeton, garde chiffre par le Keystore.
 * - Saisies chiffrees par agent (ChiffreSaisies) : arguments, resume et motif ne sont jamais
 *   ecrits en clair ; une saisie indechiffrable est gardee, affichee, jamais envoyee.
 * - Renouvellement des jetons sous un verrou par agent ; le nouveau jeton de renouvellement est
 *   ecrit avant tout usage du nouveau jeton d'acces (GoTrue fait tourner les jetons de
 *   renouvellement : un jeton deja utilise est refuse).
 */
class EspaceAgents(
    private val agents: AgentDao,
    private val saisies: SaisieAgentDao,
    private val coffre: CoffreAgents,
    private val api: ApiAgent,
    private val engins: CacheReferentiels,
    private val horloge: () -> Long = System::currentTimeMillis,
    private val alea: SecureRandom = SecureRandom(),
    private val iterations: Int = CodeDeverrouillage.ITERATIONS,
    private val nouvelId: () -> String = { UUID.randomUUID().toString() },
    /** Taille d'une page de lecture de la file d'envoi. */
    private val lectureFile: Int = LECTURE_FILE,
) {
    init {
        require(lectureFile > 0) { "taille de page de la file : strictement positive" }
    }

    private val verrous = ConcurrentHashMap<String, Mutex>()
    private val verrouEnvoi = Mutex()
    private val json = Json { ignoreUnknownKeys = true }

    private fun verrou(agent: String) = verrous.getOrPut(agent) { Mutex() }

    suspend fun connuSurTablette(email: String): AgentLocal? = agents.parEmail(email.trim().lowercase())

    /**
     * Connexion en ligne. `code` : nouveau code de deverrouillage, exige pour un agent inconnu de
     * la tablette ; fourni par un agent connu, il remplace l'ancien (le mot de passe vient de
     * prouver son identite : c'est la voie du code oublie).
     */
    suspend fun connecter(email: String, motDePasse: String, code: String?, confirmation: String?): ResultatAgent {
        val adresse = email.trim().lowercase()
        if (adresse.isEmpty() || motDePasse.isEmpty()) return ResultatAgent.Erreur("Adresse et mot de passe requis")
        val parEmail = agents.parEmail(adresse)
        val nouveauCode = !code.isNullOrBlank() || parEmail == null
        if (nouveauCode) CodeDeverrouillage.valider(code, confirmation)?.let { return ResultatAgent.Erreur(it) }
        val session = when (val r = api.connecter(adresse, motDePasse)) {
            is ResultatApi.Succes -> r.valeur
            is ResultatApi.Echec -> return ResultatAgent.Erreur(
                when {
                    r.http == null -> "Pas de reseau : la premiere connexion d'un agent exige le reseau"
                    r.code in CodesAgent.AUTH_REFUSEE || r.http == 400 -> "Adresse ou mot de passe incorrect"
                    else -> "Connexion refusee : ${r.message}"
                },
            )
        }
        val sujet = JetonAcces.lire(session.acces)?.sujet
        if (sujet == null || sujet != session.utilisateur.trim().lowercase()) {
            return ResultatAgent.Erreur("Reponse d'authentification incoherente : connexion refusee")
        }
        if (parEmail != null && parEmail.id != sujet) {
            return ResultatAgent.Erreur("Cette adresse est deja rattachee a un autre compte sur la tablette : contacter l'administrateur")
        }
        val existant = agents.parId(sujet)
        if (existant == null && code.isNullOrBlank()) return ResultatAgent.Erreur("Choisir un code de deverrouillage")
        val profil = when (val r = api.profil(session.acces, sujet)) {
            is ResultatApi.Succes -> r.valeur
            is ResultatApi.Echec -> return ResultatAgent.Erreur("Profil illisible : ${r.message}")
        }
        if (!profil.actif) return ResultatAgent.Erreur("Compte inactif : contacter l'administrateur")
        val coffreOk = verrou(sujet).withLock {
            coffre.enregistrerSession(sujet, session.acces, session.renouvellement) &&
                // Cle des saisies creee ici seulement ; illisible, elle est remplacee par une nouvelle
                // cle sous un autre nom (les saisies de l'ancienne restent, intactes).
                (coffre.cleActive(sujet) != null || coffre.activerNouvelleCle(sujet, ChiffreSaisies.nouvelleCle(alea)))
        }
        if (!coffreOk) return ResultatAgent.Erreur("Coffre securise de la tablette indisponible : reessayer, sinon contacter l'administrateur")
        if (!code.isNullOrBlank()) {
            val sel = ByteArray(16).also(alea::nextBytes)
            // PBKDF2 hors du fil principal (revue R6, constat 7).
            val empreinte = withContext(Dispatchers.Default) { CodeDeverrouillage.encoder(CodeDeverrouillage.empreinte(code, sel, iterations)) }
            if (!coffre.enregistrerEmpreinte(sujet, empreinte)) {
                return ResultatAgent.Erreur("Code de deverrouillage non enregistre (coffre indisponible) : reessayer")
            }
        }
        val maintenant = horloge()
        agents.enregistrer(
            AgentLocal(
                id = sujet, email = adresse, nom = profil.nom, role = profil.role, siteId = profil.siteId,
                modulesEcriture = existant?.modulesEcriture, modulesLecture = existant?.modulesLecture, modulesLusLe = existant?.modulesLusLe,
                premiereConnexionLe = existant?.premiereConnexionLe ?: maintenant, derniereConnexionLe = maintenant,
                essaisCode = 0, reconnexionRequise = false,
            ),
        )
        actualiserDroits(sujet)
        return ResultatAgent.Ok(agents.parId(sujet)!!)
    }

    /** Ouvre l'espace d'un agent deja connecte sur cette tablette, avec son code (hors connexion possible). */
    suspend fun deverrouiller(agentId: String, code: String): ResultatAgent {
        val a = agents.parId(agentId) ?: return ResultatAgent.Erreur("Agent inconnu sur cette tablette")
        if (a.reconnexionRequise) return ResultatAgent.Erreur("Connexion en ligne requise avec le mot de passe")
        val empreinte = coffre.empreinteCode(agentId) ?: return ResultatAgent.Erreur("Code non defini : se connecter en ligne")
        if (withContext(Dispatchers.Default) { CodeDeverrouillage.verifier(code, empreinte) }) {
            agents.majEssais(agentId, 0, false)
            return ResultatAgent.Ok(agents.parId(agentId)!!)
        }
        val essais = a.essaisCode + 1
        val bloque = essais >= CodeDeverrouillage.ESSAIS_MAX
        agents.majEssais(agentId, essais, bloque)
        return ResultatAgent.Erreur(
            if (bloque) "Trop d'essais : se reconnecter en ligne avec le mot de passe"
            else "Code incorrect (${CodeDeverrouillage.ESSAIS_MAX - essais} essai(s) restant(s))",
        )
    }

    /**
     * Jeton d'acces valide de l'agent, renouvele si besoin. `refuse` : jeton que le serveur vient
     * de refuser (401) ; s'il a deja ete remplace par un autre appel, le nouveau est rendu.
     */
    suspend fun jeton(agent: String, refuse: String? = null): EtatJeton = verrou(agent).withLock {
        val acces = coffre.acces(agent)
        val rev = JetonAcces.lire(acces)
        if (acces != null && acces != refuse && rev?.sujet == agent && !JetonAcces.aRenouveler(rev, horloge())) {
            return@withLock EtatJeton.Valide(acces)
        }
        val renouvellement = coffre.renouvellement(agent) ?: return@withLock EtatJeton.Refuse
        when (val r = api.renouveler(renouvellement)) {
            is ResultatApi.Succes -> {
                // Un jeton d'un autre compte n'est jamais garde sous cet agent.
                if (JetonAcces.lire(r.valeur.acces)?.sujet != agent) return@withLock EtatJeton.Refuse
                coffre.enregistrerSession(agent, r.valeur.acces, r.valeur.renouvellement)
                EtatJeton.Valide(r.valeur.acces)
            }
            is ResultatApi.Echec -> {
                // Seul un refus explicite du service d'authentification efface la session ; une
                // route absente, une passerelle ou une reponse illisible n'est jamais une revocation.
                if (refusParAuthentification(r)) {
                    coffre.oublierSession(agent)
                    agents.exigerReconnexion(agent)
                    EtatJeton.Refuse
                } else {
                    EtatJeton.HorsLigne
                }
            }
        }
    }

    /** Droits et engins lus sur le serveur (copie datee, affichage seulement). Message d'erreur ou null. */
    suspend fun actualiserDroits(agentId: String): String? {
        val j = (jeton(agentId) as? EtatJeton.Valide)?.jeton ?: return "Droits non actualises : reseau ou reconnexion requis"
        val ecriture = api.modulesEcriture(j)
        val lecture = api.modulesLecture(j)
        if (ecriture is ResultatApi.Succes && lecture is ResultatApi.Succes) {
            agents.parId(agentId)?.let { a ->
                agents.enregistrer(
                    a.copy(
                        modulesEcriture = ecriture.valeur.joinToString(","), modulesLecture = lecture.valeur.joinToString(","),
                        modulesLusLe = horloge(),
                    ),
                )
            }
        }
        when (val e = api.engins(j)) {
            is ResultatApi.Succes -> engins.ecrire(agentId, e.valeur, horloge())
            is ResultatApi.Echec -> return "Engins non lus : ${e.message}"
        }
        when (val c = api.codesArret(j)) {
            is ResultatApi.Succes -> engins.ecrireCodes(agentId, c.valeur, horloge())
            is ResultatApi.Echec -> return "Codes d'arret non lus : ${c.message}"
        }
        return (ecriture as? ResultatApi.Echec)?.message ?: (lecture as? ResultatApi.Echec)?.message
    }

    /**
     * Met une saisie en file au nom de son auteur, chiffree par sa cle active. Renvoie son
     * client_id, ou null si l'auteur est inconnu ou sa cle illisible (reconnexion en ligne).
     */
    suspend fun enregistrer(auteur: String, geste: Geste, resume: String, args: JsonObject, captureLe: Long): String? {
        agents.parId(auteur) ?: return null
        val cle = coffre.cleActive(auteur) ?: return null
        val id = nouvelId()
        saisies.inserer(
            SaisieAgent(
                clientId = id, auteur = auteur, geste = geste.code, fonction = geste.fonction,
                resume = ChiffreSaisies.chiffrer(cle, auteur, id, "resume", resume, alea),
                args = ChiffreSaisies.chiffrer(cle, auteur, id, "args", args.toString(), alea),
                captureLe = captureLe, statut = StatutHistorique.EN_ATTENTE.code,
            ),
        )
        return id
    }

    /** Cles deja lues (jamais effacees ni remplacees sous le meme nom : la copie reste exacte). */
    private val cles = ConcurrentHashMap<String, ChiffreSaisies.Cle>()

    private fun cle(agent: String, kid: String): ChiffreSaisies.Cle? =
        cles["$agent:$kid"] ?: coffre.cle(agent, kid)?.also { cles["$agent:$kid"] = it }

    /** Valeur dechiffree d'un champ d'une saisie, avec la cle designee par la valeur elle-meme. */
    private fun clair(s: SaisieAgent, champ: String, valeur: String?): String? {
        val kid = ChiffreSaisies.kid(valeur) ?: return null
        return ChiffreSaisies.dechiffrer(cle(s.auteur, kid), s.auteur, s.clientId, champ, valeur)
    }

    /** Saisie lisible pour l'historique de son auteur ; une valeur indechiffrable est signalee, jamais devinee. */
    fun pourAffichage(s: SaisieAgent): SaisieAgent = s.copy(
        resume = clair(s, "resume", s.resume) ?: "Saisie illisible sur cette tablette : gardee, non envoyee, a ressaisir",
        args = "",
        motif = s.motif?.let { clair(s, "motif", it) ?: "Motif illisible" },
    )

    private fun motif(s: SaisieAgent, texte: String?): String? {
        if (texte == null) return null
        val kid = ChiffreSaisies.kid(s.args) ?: return null
        val cle = cle(s.auteur, kid) ?: return null
        return ChiffreSaisies.chiffrer(cle, s.auteur, s.clientId, "motif", texte, alea)
    }

    private suspend fun remettre(lot: List<SaisieAgent>, texte: String) =
        lot.forEach { saisies.remettreEnAttente(listOf(it.clientId), motif(it, texte)) }

    /**
     * Envoie la file dans l'ordre global de capture : lots successifs d'un seul auteur, chacun
     * avec le jeton de cet auteur seulement (RegleEnvoi). La file est lue par pages qui se suivent
     * (curseur heure de capture, client_id), sans relire une page : ce qui ne peut pas partir en
     * tete n'affame pas la suite. L'etat des chaines traverse les pages : une saisie d'une chaine
     * (base vie, arret) posterieure a une saisie non envoyee de la meme chaine attend son tour, et
     * une saisie momentanement illisible (Keystore indisponible) de base vie ou d'arret retient
     * toutes les suivantes du meme geste (son engin est chiffre, la chaine exacte est inconnue).
     * Une saisie definitivement illisible (cle absente ou perdue, ligne alteree) sort de la file
     * au statut « illisible » : gardee, jamais envoyee, a ressaisir ; elle ne retient rien, la
     * retenir derriere une saisie qui ne partira jamais ne protegerait rien. Panne du reseau ou du
     * serveur pendant un lot : l'envoi s'arrete, tout reste en file.
     */
    suspend fun envoyer(): BilanEnvoi = verrouEnvoi.withLock {
        var bilan = BilanEnvoi()
        val parcours = Parcours()
        while (true) {
            val page = envoyerUnePage(bilan, parcours)
            bilan = page.bilan
            // Un auteur hors ligne (aReessayer) n'arrete pas la lecture : les pages suivantes partent.
            if (page.lus < lectureFile || page.arreter) break
        }
        bilan
    }

    /** Etat d'un envoi qui traverse les pages de la file. */
    private class Parcours {
        var apresLe = Long.MIN_VALUE
        var apresId = ""
        /** Chaines dont une saisie lue n'est pas partie. */
        val chainesBloquees = mutableSetOf<String>()
        /** Gestes dependants dont une saisie lue est momentanement illisible. */
        val gestesBloques = mutableSetOf<String>()
        /** Auteurs sans jeton valide pendant cet envoi (hors ligne ou refuse) : pas de nouvel essai a chaque page. */
        val jetonsManquants = mutableMapOf<String, EtatJeton>()
    }

    private class Page(val bilan: BilanEnvoi, val lus: Int, val arreter: Boolean)

    private suspend fun envoyerUnePage(avant: BilanEnvoi, parcours: Parcours): Page {
        val tout = saisies.enFile(parcours.apresLe, parcours.apresId, lectureFile)
        if (tout.isEmpty()) return Page(avant, 0, false)
        tout.last().let { parcours.apresLe = it.captureLe; parcours.apresId = it.clientId }
        // Arguments dechiffres par la cle de l'auteur de la ligne ; une ligne indechiffrable
        // (cle illisible, auteur modifie) reste en file, intacte, et n'est jamais envoyee.
        val clairs = tout.associate { it.clientId to clair(it, "args", it.args) }
        val (perdues, douteuses) = tout.filter { clairs[it.clientId] == null }.partition { illisibleDefinitivement(it) }
        if (perdues.isNotEmpty()) saisies.marquerIllisibles(perdues.map { it.clientId })
        val douteusesIds = douteuses.map { it.clientId }.toSet()
        var bloqueesParGeste = 0
        val file = tout.filter { s ->
            if (s.clientId in douteusesIds && s.geste in GESTES_ENCHAINES) parcours.gestesBloques += s.geste
            val lisible = clairs[s.clientId] != null
            if (lisible && s.geste in parcours.gestesBloques) bloqueesParGeste++
            lisible && s.geste !in parcours.gestesBloques
        }
        var bilan = avant.copy(
            illisibles = avant.illisibles + douteuses.size, perdues = avant.perdues + perdues.size,
            retenues = avant.retenues + bloqueesParGeste,
        )
        if (bilan.illisibles > 0) {
            bilan = bilan.copy(aReessayer = true, message = "Coffre de la tablette momentanement illisible : saisies gardees, nouvel essai plus tard")
        }
        if (bilan.perdues > 0) {
            bilan = bilan.copy(message = "${bilan.perdues} saisie(s) definitivement illisible(s) sur cette tablette : gardee(s), non envoyee(s), a ressaisir")
        }
        if (file.isEmpty()) return Page(bilan, tout.size, false)
        val chaines = file.associate { it.clientId to chaine(it, clairs[it.clientId]!!) }
        val etats = file.map { it.auteur }.distinct().associateWith { a ->
            parcours.jetonsManquants[a] ?: jeton(a).also { if (it !is EtatJeton.Valide) parcours.jetonsManquants[a] = it }
        }
        val jetons = etats.mapValues { (it.value as? EtatJeton.Valide)?.jeton }
        val plan = RegleEnvoi.planifier(
            file.map { SaisieEnFile(it.clientId, it.auteur, it.captureLe, chaines[it.clientId]) },
            jetons, dejaBloquees = parcours.chainesBloquees,
        )
        val parties = mutableSetOf<String>()
        try {
            for (d in plan) {
                when (d) {
                    is DecisionEnvoi.ReconnexionRequise -> bilan = if (etats[d.auteur] == EtatJeton.HorsLigne) {
                        bilan.copy(aReessayer = true, message = "Serveur injoignable : les saisies restent sur la tablette")
                    } else {
                        bilan.copy(reconnexions = bilan.reconnexions + d.auteur)
                    }
                    is DecisionEnvoi.Retenues -> bilan = bilan.copy(retenues = bilan.retenues + d.clientIds.size)
                    is DecisionEnvoi.Envoyer -> {
                        // Une saisie non partie d'un lot precedent retient la suite de sa chaine.
                        val lot = file.filter { it.clientId in d.clientIds && chaines[it.clientId] !in parcours.chainesBloquees }
                        bilan = bilan.copy(retenues = bilan.retenues + d.clientIds.size - lot.size)
                        if (lot.isEmpty()) continue
                        val r = envoyerLot(d, lot, clairs, bilan)
                        bilan = r.bilan
                        r.nonParties.forEach { id -> chaines[id]?.let { parcours.chainesBloquees += it } }
                        lot.forEach { if (it.clientId !in r.nonParties) parties += it.clientId }
                        if (r.arreter) return Page(bilan, tout.size, true)
                    }
                }
            }
        } finally {
            // Toute saisie lue et non partie (reconnexion, retenue, lot interrompu) bloque sa chaine
            // pour les pages suivantes.
            file.forEach { s -> if (s.clientId !in parties) chaines[s.clientId]?.let { parcours.chainesBloquees += it } }
        }
        return Page(bilan, tout.size, false)
    }

    /**
     * Vrai si la saisie ne sera plus jamais lisible : valeur alteree, cle absente ou perdue, ou cle
     * lisible qui refuse le dechiffrement (auteur ou contenu altere). Faux si le Keystore est
     * seulement momentanement indisponible.
     */
    private fun illisibleDefinitivement(s: SaisieAgent): Boolean {
        val kid = ChiffreSaisies.kid(s.args) ?: return true
        return coffre.etatCle(s.auteur, kid) != EtatEntree.INDISPONIBLE
    }

    /** Cle de chaine d'une saisie dependante : base vie et arret, par engin. */
    private fun chaine(s: SaisieAgent, args: String): String? {
        if (s.geste !in GESTES_ENCHAINES) return null
        val o = try { json.parseToJsonElement(args) as? JsonObject } catch (e: Exception) { null } ?: return null
        val engin = (o["p_vehicle"] ?: o["p_vehicle_id"])?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content } ?: return null
        return "${s.geste}:$engin"
    }

    private class IssueLot(val bilan: BilanEnvoi, val nonParties: List<String>, val arreter: Boolean)

    private suspend fun envoyerLot(d: DecisionEnvoi.Envoyer, lot: List<SaisieAgent>, clairs: Map<String, String?>, avant: BilanEnvoi): IssueLot {
        val ids = lot.map { it.clientId }
        val operations = JsonArray(lot.map { operation(it, clairs[it.clientId]!!) })
        saisies.marquerTransmis(ids, horloge())
        var r = api.synchroniser(d.jeton, operations)
        if (r is ResultatApi.Echec && r.http == 401) {
            when (val nouveau = jeton(d.auteur, refuse = d.jeton)) {
                is EtatJeton.Valide -> if (JetonAcces.estDe(nouveau.jeton, d.auteur)) r = api.synchroniser(nouveau.jeton, operations)
                EtatJeton.HorsLigne -> {
                    remettre(lot, "Serveur injoignable pendant le renouvellement de la session : saisie renvoyee")
                    return IssueLot(avant.copy(aReessayer = true, message = "Serveur injoignable : les saisies restent sur la tablette"), ids, true)
                }
                EtatJeton.Refuse -> {
                    remettre(lot, "Session refusee : reconnexion en ligne requise")
                    return IssueLot(avant.copy(reconnexions = avant.reconnexions + d.auteur), ids, false)
                }
            }
        }
        return when (r) {
            is ResultatApi.Succes -> {
                val accuses = AccusesAgent.lire(r.valeur)?.associateBy { it.clientId }
                if (accuses == null) {
                    remettre(lot, "Reponse du serveur illisible : saisie renvoyee")
                    return IssueLot(avant.copy(aReessayer = true, message = "Reponse du serveur illisible"), ids, true)
                }
                var recues = 0
                var refusees = 0
                val nonParties = mutableListOf<String>()
                val le = horloge()
                for (s in lot) {
                    val a = accuses[s.clientId]
                    if (a == null || a.issue == IssueEnvoi.A_RENVOYER) {
                        saisies.remettreEnAttente(listOf(s.clientId), motif(s, a?.motif ?: "Aucun accuse recu : saisie renvoyee"))
                        nonParties += s.clientId
                        continue
                    }
                    saisies.appliquerAccuse(s.clientId, a.issue.statut!!.code, a.code, motif(s, a.motif), a.objetId, le)
                    if (a.issue == IssueEnvoi.RECU) recues++ else refusees++
                }
                IssueLot(
                    avant.copy(
                        envoyees = avant.envoyees + lot.size, recues = avant.recues + recues, refusees = avant.refusees + refusees,
                        aReessayer = avant.aReessayer || nonParties.isNotEmpty(),
                    ),
                    nonParties, false,
                )
            }
            is ResultatApi.Echec -> {
                remettre(lot, "Envoi interrompu (${r.http ?: "reseau"}) : ${r.message}")
                if (r.message.contains("Compte actif requis")) {
                    // Compte desactive : la reconnexion dira « compte inactif » ; la session n'est pas effacee.
                    agents.exigerReconnexion(d.auteur)
                    IssueLot(avant.copy(reconnexions = avant.reconnexions + d.auteur, message = r.message), ids, false)
                } else {
                    // Reseau, passerelle ou serveur (401 apres renouvellement compris) : jamais une revocation.
                    IssueLot(avant.copy(aReessayer = true, message = r.message), ids, true)
                }
            }
        }
    }

    private fun operation(s: SaisieAgent, args: String): JsonObject = buildJsonObject {
        put("client_id", s.clientId)
        put("fonction", s.fonction)
        put("capture_le", Instant.ofEpochMilli(s.captureLe).toString())
        put("args", json.parseToJsonElement(args))
    }

    private fun refusParAuthentification(r: ResultatApi.Echec): Boolean =
        r.http in setOf(400, 401, 403) && r.code in CodesAgent.AUTH_REFUSEE

    companion object {
        const val LECTURE_FILE = 500
        private val GESTES_ENCHAINES = setOf(Geste.BASE_VIE.code, Geste.ARRET.code)
    }

    fun enginsConnus(agent: String): Pair<List<EnginAgent>, Long>? = engins.lire(agent)

    fun codesArretConnus(agent: String): Pair<List<CodeArret>, Long>? = engins.lireCodes(agent)
}
