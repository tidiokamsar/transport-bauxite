package gn.sigtb.terrain.ui.agent

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.agent.ResultatAgent
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import gn.sigtb.terrain.coeur.agent.CodeLu
import gn.sigtb.terrain.coeur.agent.DeclarationArret
import gn.sigtb.terrain.coeur.agent.DeclarationProbleme
import gn.sigtb.terrain.coeur.agent.DemandeAtelier
import gn.sigtb.terrain.coeur.agent.PointageBaseVie
import gn.sigtb.terrain.coeur.agent.Geste
import gn.sigtb.terrain.coeur.agent.ObjetScanne
import gn.sigtb.terrain.coeur.agent.ScanSigtb
import gn.sigtb.terrain.donnees.AgentLocal
import gn.sigtb.terrain.donnees.SaisieAgent
import gn.sigtb.terrain.reseau.CodeArret
import gn.sigtb.terrain.reseau.EnginAgent
import gn.sigtb.terrain.sync.Planificateur
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import java.util.UUID

/**
 * Session et saisies de l'agent dont l'espace est ouvert (R6, D-283). L'agent actif n'est garde
 * qu'en memoire : l'application redemarree, l'espace est verrouille.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class AgentsViewModel(app: Application) : AndroidViewModel(app) {
    private val sigtb = app as SigtbTerrainApp
    private val espace = sigtb.espace
    private val base = sigtb.terrain.base

    val agents: StateFlow<List<AgentLocal>> = base.agents().observer()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    private val actifId = MutableStateFlow<String?>(null)

    val actif: StateFlow<AgentLocal?> = combine(agents, actifId) { l, id -> l.firstOrNull { it.id == id } }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val historique: StateFlow<List<SaisieAgent>> = actifId
        .flatMapLatest { id -> if (id == null) flowOf(emptyList()) else base.saisiesAgent().observerDe(id).map { l -> l.map(espace::pourAffichage) } }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val enFile: StateFlow<Int> = actifId
        .flatMapLatest { id -> if (id == null) flowOf(0) else base.saisiesAgent().compterEnFile(id) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    /** Anciennes saisies du mode camion jamais envoyees : conservees, sans auteur, plus envoyees (D-264). */
    val anciennesEnAttente: StateFlow<Int> = base.declarations().compterEnAttente()
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), 0)

    private val _engins = MutableStateFlow<Pair<List<EnginAgent>, Long>?>(null)
    val engins: StateFlow<Pair<List<EnginAgent>, Long>?> = _engins.asStateFlow()
    private val _codesArret = MutableStateFlow<Pair<List<CodeArret>, Long>?>(null)
    val codesArret: StateFlow<Pair<List<CodeArret>, Long>?> = _codesArret.asStateFlow()

    private val _message = MutableStateFlow<String?>(null)
    val message: StateFlow<String?> = _message.asStateFlow()

    private val _occupe = MutableStateFlow(false)
    val occupe: StateFlow<Boolean> = _occupe.asStateFlow()

    /** Engin choisi par le scanner, propose aux gestes qui portent sur un engin. */
    private val _enginScanne = MutableStateFlow<String?>(null)
    val enginScanne: StateFlow<String?> = _enginScanne.asStateFlow()

    fun effacerMessage() { _message.value = null }

    fun signalerErreur(texte: String) { _message.value = texte }

    // ------------------------------------------------------------------ mise a jour integree (D-221)

    private val terrain = sigtb.terrain
    private val installateur = sigtb.installateur

    /** Etat local de la tablette : fiche de version proposee, derniere verification, message. */
    val etatTablette = terrain.etat.etat

    private val _progression = MutableStateFlow<Pair<Long, Long>?>(null)
    val progression: StateFlow<Pair<Long, Long>?> = _progression.asStateFlow()

    fun verifierMiseAJour() = lancer { terrain.verifierMiseAJour() ?: terrain.etat.courant.majMessage }

    fun installationAutorisee(): Boolean = installateur.installationAutorisee()

    /** Telecharge, controle (taille, SHA-256, paquet, signature) puis lance l'installation par-dessus ; les files restent. */
    fun installerMiseAJour() = lancer {
        val e = terrain.etat.courant
        val fiche = e.majFiche
        val adresse = e.majAdresse
        if (fiche == null || adresse == null) return@lancer "Aucune mise a jour proposee : verifier d'abord"
        if (!installateur.installationAutorisee()) return@lancer "Autoriser d'abord SIGTB Terrain a installer des applications"
        try {
            val apk = installateur.telecharger(MiseAJourIntegree.Proposition(fiche, adresse)) { recu, total -> _progression.value = recu to total }
                ?: return@lancer terrain.etat.courant.majMessage
            installateur.installer(apk) ?: "Confirmer l'installation sur l'ecran d'Android"
        } finally {
            _progression.value = null
        }
    }

    private companion object {
        const val CLE_ILLISIBLE = "Saisie non enregistree : espace chiffre de l'agent illisible, se reconnecter en ligne"
        /** Verrouillage de l'espace apres cette duree sans action (revue R6, constat 2). */
        const val INACTIVITE_MS = 5 * 60_000L
    }

    @Volatile private var derniereAction = System.currentTimeMillis()

    init {
        viewModelScope.launch {
            while (true) {
                delay(30_000L)
                if (actifId.value != null && System.currentTimeMillis() - derniereAction > INACTIVITE_MS) {
                    verrouillerAutomatiquement("Espace verrouille apres ${INACTIVITE_MS / 60_000} minutes sans action")
                }
            }
        }
    }

    /** Toute action de l'agent sur l'ecran repousse le verrouillage automatique. */
    fun toucher() {
        derniereAction = System.currentTimeMillis()
    }

    /**
     * Verrouillage sans geste de l'agent : application quittee, ecran eteint ou inactivite.
     * Une saisie d'un autre agent ne peut donc pas partir sous le compte reste ouvert.
     */
    fun verrouillerAutomatiquement(motif: String) {
        if (actifId.value == null) return
        verrouiller()
        _message.value = motif
    }

    private fun lancer(action: suspend () -> String?) {
        if (_occupe.value) return
        _occupe.value = true
        toucher()
        viewModelScope.launch {
            try {
                action()?.let { _message.value = it }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                // Jamais d'arret de l'application : l'erreur est dite, les saisies restent en file.
                _message.value = "Erreur inattendue : ${e.message ?: e.javaClass.simpleName}"
            } finally {
                _occupe.value = false
            }
        }
    }

    private fun ouvrir(a: AgentLocal) {
        toucher()
        actifId.value = a.id
        _engins.value = espace.enginsConnus(a.id)
        _codesArret.value = espace.codesArretConnus(a.id)
        _enginScanne.value = null
        Planificateur.envoyerBientot(getApplication())
    }

    suspend fun connuSurTablette(email: String): Boolean = espace.connuSurTablette(email) != null

    fun connecter(email: String, motDePasse: String, code: String?, confirmation: String?, fait: () -> Unit) = lancer {
        when (val r = espace.connecter(email, motDePasse, code?.takeIf { it.isNotBlank() }, confirmation)) {
            is ResultatAgent.Ok -> { ouvrir(r.agent); fait(); null }
            is ResultatAgent.Erreur -> r.message
        }
    }

    fun deverrouiller(agentId: String, code: String, fait: () -> Unit) = lancer {
        when (val r = espace.deverrouiller(agentId, code)) {
            is ResultatAgent.Ok -> { ouvrir(r.agent); fait(); null }
            is ResultatAgent.Erreur -> r.message
        }
    }

    /** Changer d'agent : l'espace est verrouille, ses saisies en file partiront avec son jeton. */
    fun verrouiller() {
        actifId.value = null
        _engins.value = null
        _codesArret.value = null
        _enginScanne.value = null
    }

    /** Fin de poste : tentative d'envoi, puis verrouillage ; ce qui reste en file est annonce. */
    fun finDePoste() = lancer {
        val id = actifId.value
        val bilan = espace.envoyer()
        val reste = id?.let { base.saisiesAgent().compterEnFile(it).first() } ?: 0
        verrouiller()
        when {
            reste > 0 && id in bilan.reconnexions -> "Fin de poste : $reste saisie(s) en attente d'une reconnexion en ligne de l'agent"
            reste > 0 && bilan.retenues > 0 -> "Fin de poste : $reste saisie(s) en attente, dont des saisies retenues derriere une saisie anterieure du meme engin non encore envoyee"
            reste > 0 -> "Fin de poste : $reste saisie(s) en attente ; elles partiront avec le compte de leur auteur des que le reseau le permet"
            else -> "Fin de poste : toutes les saisies sont recues par SIGTB"
        }
    }

    fun actualiser() = lancer {
        val id = actifId.value ?: return@lancer null
        val erreur = espace.actualiserDroits(id)
        _engins.value = espace.enginsConnus(id)
        _codesArret.value = espace.codesArretConnus(id)
        val bilan = espace.envoyer()
        erreur ?: bilan.message ?: "Droits, engins et envois a jour"
    }

    fun envoyerMaintenant() = lancer {
        val bilan = espace.envoyer()
        when {
            bilan.reconnexions.contains(actifId.value) -> "Session expiree : reconnectez-vous en ligne pour envoyer vos saisies"
            bilan.message != null -> bilan.message
            bilan.envoyees == 0 && bilan.retenues > 0 -> "${bilan.retenues} saisie(s) retenue(s) derriere une saisie anterieure du meme engin non encore envoyee"
            bilan.envoyees == 0 -> "Aucune saisie a envoyer"
            else -> "${bilan.recues} saisie(s) recue(s) par SIGTB, ${bilan.refusees} refusee(s)"
        }
    }

    fun gestesPermis(a: AgentLocal?): List<Geste> =
        Geste.permis(a?.modulesEcriture?.let(::ensemble), a?.modulesLecture?.let(::ensemble))

    private fun ensemble(csv: String): Set<String> = csv.split(',').map { it.trim() }.filter { it.isNotEmpty() }.toSet()

    fun declarerProbleme(type: String?, vehicleId: String?, description: String, fait: () -> Unit) = lancer {
        val auteur = actifId.value ?: return@lancer "Espace verrouille : ouvrez votre espace"
        val maintenant = System.currentTimeMillis()
        val s = DeclarationProbleme.Saisie(type, vehicleId, maintenant, description)
        DeclarationProbleme.erreurs(s, maintenant).values.firstOrNull()?.let { return@lancer it }
        val immat = _engins.value?.first?.firstOrNull { it.id == vehicleId }?.immatriculation
        espace.enregistrer(auteur, Geste.DECLARER_PROBLEME, DeclarationProbleme.resume(s, immat),
            DeclarationProbleme.arguments(s, UUID.randomUUID().toString()), maintenant) ?: return@lancer CLE_ILLISIBLE
        Planificateur.envoyerBientot(getApplication())
        fait()
        "Probleme enregistre sur la tablette ; il part des que le reseau le permet"
    }

    private fun immatriculation(id: String?) = _engins.value?.first?.firstOrNull { it.id == id }?.immatriculation

    fun demanderAtelier(vehicleId: String?, categorie: String?, gravite: String?, description: String, immobilisant: Boolean, fait: () -> Unit) = lancer {
        val auteur = actifId.value ?: return@lancer "Espace verrouille : ouvrez votre espace"
        val maintenant = System.currentTimeMillis()
        val s = DemandeAtelier.Saisie(vehicleId, categorie, gravite, description, maintenant, immobilisant)
        DemandeAtelier.erreurs(s, maintenant).values.firstOrNull()?.let { return@lancer it }
        espace.enregistrer(auteur, Geste.DEMANDE_ATELIER, DemandeAtelier.resume(s, immatriculation(vehicleId)),
            DemandeAtelier.arguments(s, UUID.randomUUID().toString()), maintenant) ?: return@lancer CLE_ILLISIBLE
        Planificateur.envoyerBientot(getApplication())
        fait()
        "Demande a l'atelier enregistree ; elle part des que le reseau le permet"
    }

    fun pointerBaseVie(vehicleId: String?, type: String?, note: String, fait: () -> Unit) = lancer {
        val auteur = actifId.value ?: return@lancer "Espace verrouille : ouvrez votre espace"
        val maintenant = System.currentTimeMillis()
        val s = PointageBaseVie.Saisie(vehicleId, type, maintenant, note)
        PointageBaseVie.erreurs(s, maintenant).values.firstOrNull()?.let { return@lancer it }
        espace.enregistrer(auteur, Geste.BASE_VIE, PointageBaseVie.resume(s, immatriculation(vehicleId)), PointageBaseVie.arguments(s), maintenant) ?: return@lancer CLE_ILLISIBLE
        Planificateur.envoyerBientot(getApplication())
        fait()
        "Pointage enregistre ; le serveur l'accepte ou le refuse (poste ouvert, engin immobilise) a l'envoi"
    }

    fun declarerArret(vehicleId: String?, phase: String?, code: String?, description: String, fait: () -> Unit) = lancer {
        val auteur = actifId.value ?: return@lancer "Espace verrouille : ouvrez votre espace"
        val maintenant = System.currentTimeMillis()
        val codes = _codesArret.value?.first.orEmpty()
        val connus = codes.map { it.code }.toSet()
        val s = DeclarationArret.Saisie(vehicleId, phase, code, maintenant, description)
        DeclarationArret.erreurs(s, maintenant, connus).values.firstOrNull()?.let { return@lancer it }
        val libelle = codes.firstOrNull { it.code == code }?.libelle
        espace.enregistrer(auteur, Geste.ARRET, DeclarationArret.resume(s, libelle, immatriculation(vehicleId)),
            DeclarationArret.arguments(s, UUID.randomUUID().toString(), connus), maintenant) ?: return@lancer CLE_ILLISIBLE
        Planificateur.envoyerBientot(getApplication())
        fait()
        if (phase == "fin") "Fin d'arret enregistree ; le serveur la rattache a l'arret en cours du camion"
        else "Debut d'arret enregistre ; il part des que le reseau le permet"
    }

    /** Code lu par le scanner : seule une etiquette d'engin connue ouvre ses gestes. */
    fun codeScanne(brut: String?) {
        _enginScanne.value = null
        _message.value = when (val c = ScanSigtb.analyser(brut)) {
            CodeLu.Vide -> "Aucun code lu"
            is CodeLu.Refuse -> c.raison
            is CodeLu.CodePneu -> "Pneu ${c.code} : aucun geste de pneu dans cette version"
            is CodeLu.Texte -> {
                val e = _engins.value?.first?.firstOrNull { it.immatriculation.equals(c.texte.trim(), ignoreCase = true) }
                if (e != null) { _enginScanne.value = e.id; null } else "Aucun engin avec ce code dans vos sites : « ${c.texte} »"
            }
            is CodeLu.Fiche -> when (c.objet) {
                ObjetScanne.ENGIN -> {
                    val e = _engins.value?.first?.firstOrNull { it.id == c.id }
                    if (e != null) { _enginScanne.value = e.id; null } else "Engin inconnu dans vos sites (actualiser la liste des engins)"
                }
                ObjetScanne.PNEU -> "Etiquette de pneu : aucun geste de pneu dans cette version"
                ObjetScanne.ARTICLE -> "Etiquette d'article : aucun geste de stock dans cette version"
            }
        }
    }

    fun oublierEnginScanne() { _enginScanne.value = null }
}
