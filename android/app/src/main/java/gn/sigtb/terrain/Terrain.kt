package gn.sigtb.terrain

import android.content.Context
import android.content.Intent
import android.os.Build
import gn.sigtb.terrain.coeur.ActionOperation
import gn.sigtb.terrain.coeur.ClasseEchec
import gn.sigtb.terrain.coeur.DecisionCollecte
import gn.sigtb.terrain.coeur.Drapeau
import gn.sigtb.terrain.coeur.FileEnvoi
import gn.sigtb.terrain.coeur.Mesure
import gn.sigtb.terrain.coeur.PolitiqueCollecte
import gn.sigtb.terrain.coeur.Reprise
import gn.sigtb.terrain.coeur.StatutDeclaration
import gn.sigtb.terrain.coeur.StatutPhoto
import gn.sigtb.terrain.coeur.StatutPosition
import gn.sigtb.terrain.coeur.StatutsSynchronisation
import gn.sigtb.terrain.coeur.TypeDeclaration
import gn.sigtb.terrain.donnees.BaseTerrain
import gn.sigtb.terrain.donnees.DeclarationLocale
import gn.sigtb.terrain.donnees.DepotEtat
import gn.sigtb.terrain.donnees.FrequencesServeur
import gn.sigtb.terrain.donnees.PhotoLocale
import gn.sigtb.terrain.donnees.PositionLocale
import gn.sigtb.terrain.localisation.Capteurs
import gn.sigtb.terrain.localisation.ServiceCollecte
import gn.sigtb.terrain.reseau.ApiTerrain
import gn.sigtb.terrain.reseau.ApiTerrainHttp
import gn.sigtb.terrain.reseau.DemandePiece
import gn.sigtb.terrain.reseau.IdentiteAppareil
import gn.sigtb.terrain.reseau.Inventaire
import gn.sigtb.terrain.reseau.LotPositions
import gn.sigtb.terrain.reseau.OperationTerrain
import gn.sigtb.terrain.reseau.PositionEnvoyee
import gn.sigtb.terrain.reseau.ResultatApi
import gn.sigtb.terrain.reseau.Routes
import gn.sigtb.terrain.reseau.Sante
import gn.sigtb.terrain.securite.CoffreSecrets
import gn.sigtb.terrain.sync.Planificateur
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.util.UUID

enum class ResultatEnvoi { TERMINE, A_REESSAYER, ARRETE }

/**
 * Cas d'usage de l'application, partages par l'interface, le service et les workers.
 * Regle transversale (CDC directeur 5.2) : rien de non confirme par le serveur n'est
 * presente comme synchronise.
 */
class Terrain(
    private val context: Context,
    val etat: DepotEtat,
    private val coffre: CoffreSecrets,
    val base: BaseTerrain,
    private val api: ApiTerrain,
) {
    private val verrouPositions = Mutex()
    private val verrouDeclarations = Mutex()
    private val verrouSession = Mutex()

    private fun maintenant() = System.currentTimeMillis()

    fun identite(): IdentiteAppareil? {
        val id = etat.courant.appareilId ?: return null
        val jeton = coffre.lire(CoffreSecrets.JETON_APPAREIL) ?: return null
        return IdentiteAppareil(id, jeton)
    }

    // ------------------------------------------------------------------ enregistrement

    /** Echange le code d'invitation contre un jeton d'appareil. Renvoie un message d'erreur ou null. */
    suspend fun enregistrer(codeSaisi: String, numeroSerie: String?): String? {
        val code = codeSaisi.trim().uppercase()
        if (code.length < 8) return "Code d'invitation incomplet"
        val inv = Inventaire(
            fabricant = Build.MANUFACTURER.orEmpty(),
            modele = Build.MODEL.orEmpty(),
            numeroSerie = numeroSerie?.trim()?.takeIf { it.isNotEmpty() },
            versionOs = "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
            versionApp = BuildConfig.VERSION_NAME,
        )
        return when (val r = api.activer(code, inv)) {
            is ResultatApi.Succes -> {
                coffre.ecrire(CoffreSecrets.JETON_APPAREIL, r.valeur.jeton)
                etat.maj {
                    // Nouvel appareil : l'etat de l'ancien (revoque) ne s'applique plus.
                    it.copy(
                        appareilId = r.valeur.appareilId, etatAppareil = r.valeur.etat, revoque = false,
                        configurationRecueMs = null, vehicleId = null, immatriculation = null, enService = null,
                        noteInformationSignee = null, finPrevueMs = null, derniereErreur = null,
                    )
                }
                rafraichirConfiguration()
                null
            }
            is ResultatApi.Echec -> when (r.code) {
                "code_invalide" -> "Code d'invitation invalide"
                "code_expire" -> "Code d'invitation expire : demander un nouveau code a l'administrateur"
                "code_deja_utilise", "deja_utilise" -> "Code deja utilise"
                "trop_de_requetes" -> "Trop d'essais, patienter avant de recommencer"
                else -> if (r.http == null) "Pas de reseau : l'enregistrement exige une connexion" else r.message
            }
        }
    }

    // ------------------------------------------------------------------ configuration et sante

    suspend fun rafraichirConfiguration(): Boolean {
        val id = identite() ?: return false
        if (etat.courant.revoque) return false
        return when (val r = api.configuration(id)) {
            is ResultatApi.Succes -> {
                val c = r.valeur
                val recue = maintenant()
                etat.maj {
                    it.copy(
                        etatAppareil = c.etat ?: it.etatAppareil,
                        configurationRecueMs = recue,
                        vehicleId = c.vehicleId,
                        immatriculation = c.immatriculation,
                        frequences = if (c.mouvementS != null && c.lentS != null && c.arretS != null && c.immobilisationS != null)
                            FrequencesServeur(c.mouvementS, c.lentS, c.arretS, c.immobilisationS) else it.frequences,
                        lotMax = c.lotMax ?: it.lotMax,
                        versionMinRequise = null,
                        enService = c.enService,
                        posteLibelle = c.posteLibelle,
                        chauffeurServeur = c.chauffeurNom,
                        noteInformationSignee = c.noteInformationSignee,
                        finPrevueMs = c.finPrevueMs,
                        deriveHorlogeMs = c.serveurLeMs?.let { s -> s - recue },
                        revoque = c.etat == "revoque",
                    )
                }
                if (c.etat == "revoque") marquerRevoque()
                true
            }
            is ResultatApi.Echec -> { traiterEchecAppareil(r); false }
        }
    }

    suspend fun envoyerSante(): Boolean {
        val id = identite() ?: return false
        if (etat.courant.revoque) return false
        val s = etat.courant
        val sante = Sante(
            captureLe = ApiTerrainHttp.iso(maintenant()),
            batteriePct = Capteurs.batteriePct(context),
            gpsActif = Capteurs.gpsActive(context),
            reseau = Capteurs.reseau(context),
            fileEnAttente = base.positions().compterEnAttenteMaintenant(id.appareilId),
            versionApp = BuildConfig.VERSION_NAME,
            derniereErreur = s.derniereErreur,
        )
        return when (val r = api.envoyerSante(id, sante)) {
            is ResultatApi.Succes -> { etat.maj { it.copy(derniereSanteMs = maintenant()) }; true }
            is ResultatApi.Echec -> { traiterEchecAppareil(r); false }
        }
    }

    fun decisionCollecte(): DecisionCollecte {
        val s = etat.courant
        return PolitiqueCollecte.decider(
            enregistree = s.enregistree && identite() != null,
            revoquee = s.revoque,
            versionRefusee = s.versionMinRequise != null,
            permissionLocalisation = Capteurs.permissionPrecise(context),
            service = s.etatService(),
            maintenantMs = maintenant(),
        )
    }

    /** Traitement commun d'un echec sur une route d'appareil. Renvoie la classe. */
    private fun traiterEchecAppareil(r: ResultatApi.Echec): ClasseEchec {
        val classe = Reprise.classer(r.http, r.code, routeAppareil = true)
        when (classe) {
            ClasseEchec.APPAREIL_REVOQUE -> marquerRevoque()
            ClasseEchec.APPAREIL_INACTIF -> etat.maj {
                it.copy(derniereErreur = "Tablette inactive ou sans camion (${r.code})", derniereErreurMs = maintenant())
            }
            ClasseEchec.VERSION_REFUSEE -> etat.maj {
                it.copy(versionMinRequise = r.message, derniereErreur = "Mise a jour requise", derniereErreurMs = maintenant())
            }
            ClasseEchec.PASSERELLE -> etat.noterErreur("Passerelle refusee (cle publique du build ?) : ${r.message}")
            else -> etat.noterErreur(r.message)
        }
        return classe
    }

    /** 401 sur une route d'appareil : la tablette cesse d'envoyer et de collecter, et l'affiche. */
    fun marquerRevoque() {
        etat.maj {
            it.copy(
                revoque = true, etatAppareil = "revoque", collecteActive = false, serviceDemande = false,
                motifBlocage = "Tablette revoquee par l'administrateur",
                derniereErreur = "Jeton d'appareil refuse (revocation)", derniereErreurMs = maintenant(),
            )
        }
        // Le jeton est conserve (inutilisable cote serveur) : un reenregistrement le remplace.
        context.stopService(Intent(context, ServiceCollecte::class.java))
        Planificateur.annuler(context)
    }

    // ------------------------------------------------------------------ positions

    suspend fun enregistrerMesure(m: Mesure, drapeaux: Set<Drapeau>) {
        val appareil = etat.courant.appareilId ?: return
        base.positions().inserer(
            PositionLocale(
                clientId = UUID.randomUUID().toString(),
                appareilId = appareil,
                captureLe = m.captureMs,
                latitude = m.latitude,
                longitude = m.longitude,
                precisionM = m.precisionM,
                vitesseKmh = m.vitesseKmh,
                capDeg = m.capDeg,
                altitudeM = m.altitudeM,
                fournisseur = m.fournisseur,
                drapeaux = drapeaux.joinToString(",") { it.code },
                enregistreeLe = maintenant(),
                statut = StatutPosition.EN_ATTENTE,
            ),
        )
        etat.maj {
            it.copy(
                derniereLatitude = m.latitude, derniereLongitude = m.longitude,
                dernierePrecisionM = m.precisionM, derniereCaptureMs = m.captureMs,
            )
        }
    }

    /** Envoie la file par lots jusqu'a la vider ; purge seulement apres accuse (contrats, section 4). */
    suspend fun envoyerPositions(maxLots: Int = 20): ResultatEnvoi = verrouPositions.withLock {
        val id = identite() ?: return@withLock ResultatEnvoi.ARRETE
        val s0 = etat.courant
        if (s0.revoque || s0.versionMinRequise != null) return@withLock ResultatEnvoi.ARRETE
        val dao = base.positions()
        repeat(maxLots) {
            val taille = FileEnvoi.tailleLot(etat.courant.lotMax, etat.courant.lotReduit)
            val (lot, lignes) = dao.lotAEnvoyer(id.appareilId, taille) ?: return@withLock ResultatEnvoi.TERMINE
            val envoi = LotPositions(
                lotClientId = lot,
                envoyeLe = ApiTerrainHttp.iso(maintenant()),
                positions = lignes.map { p ->
                    PositionEnvoyee(
                        sequence = p.sequence, clientId = p.clientId, captureLe = ApiTerrainHttp.iso(p.captureLe),
                        latitude = p.latitude, longitude = p.longitude, precisionM = p.precisionM,
                        vitesseKmh = p.vitesseKmh, capDeg = p.capDeg, altitudeM = p.altitudeM,
                        fournisseur = p.fournisseur,
                        drapeaux = p.drapeaux.split(',').filter { d -> d.isNotBlank() },
                    )
                },
            )
            when (val r = api.envoyerPositions(id, envoi)) {
                is ResultatApi.Succes -> {
                    val d = FileEnvoi.deciderPurge(lignes.map { it.sequence }, lot, r.valeur)
                    dao.appliquerAccuse(d.aSupprimer, d.aRejeter, d.aRemettre)
                    etat.maj { it.copy(dernierEnvoiPositionsMs = maintenant(), lotReduit = null) }
                    if (d.aSupprimer.isEmpty() && d.aRejeter.isEmpty()) {
                        // Accuse sans effet (autre lot, aucune sequence couverte) : ne pas boucler.
                        etat.noterErreur("Accuse du serveur sans sequence acceptee pour le lot $lot")
                        return@withLock ResultatEnvoi.A_REESSAYER
                    }
                }
                is ResultatApi.Echec -> {
                    return@withLock when (traiterEchecAppareil(r)) {
                        ClasseEchec.LOT_TROP_GRAND -> {
                            etat.maj { it.copy(lotReduit = FileEnvoi.reduireLot(lignes.size)) }
                            ResultatEnvoi.A_REESSAYER
                        }
                        ClasseEchec.DEFINITIF -> {
                            // Lot refuse tel quel (400) : conserve localement avec son motif, jamais corrige en silence.
                            dao.rejeterLot(lot, r.code ?: "refus_${r.http}")
                            ResultatEnvoi.A_REESSAYER
                        }
                        ClasseEchec.APPAREIL_REVOQUE, ClasseEchec.VERSION_REFUSEE -> ResultatEnvoi.ARRETE
                        else -> ResultatEnvoi.A_REESSAYER
                    }
                }
            }
        }
        ResultatEnvoi.A_REESSAYER
    }

    // ------------------------------------------------------------------ chauffeur

    suspend fun connecterChauffeur(identifiant: String, motDePasse: String): String? {
        val appareil = etat.courant.appareilId ?: return "Tablette non enregistree"
        return when (val r = api.connecterChauffeur(identifiant.trim(), motDePasse)) {
            is ResultatApi.Succes -> {
                val sess = r.valeur
                coffre.ecrire(CoffreSecrets.JETON_ACCES, sess.jetonAcces)
                coffre.ecrire(CoffreSecrets.JETON_RAFRAICHISSEMENT, sess.jetonRafraichissement)
                etat.maj {
                    it.copy(chauffeurIdentifiant = identifiant.trim(), sessionExpireMs = maintenant() + sess.expireDansS * 1000)
                }
                when (val t = api.ouvrirSessionTerrain(sess.jetonAcces, appareil)) {
                    is ResultatApi.Succes -> {
                        etat.maj { it.copy(sessionTerrainId = t.valeur.sessionTerrainId, tripIdEnCours = t.valeur.tripIdEnCours) }
                        Planificateur.envoyerBientot(context)
                        null
                    }
                    // Connexion GoTrue valide mais session terrain refusee (profil non chauffeur,
                    // tablette sans camion) : les declarations restent en file, le motif est affiche.
                    is ResultatApi.Echec -> "Connecte, mais session terrain refusee : ${t.message}"
                }
            }
            is ResultatApi.Echec -> when {
                r.http == null -> "Pas de reseau : la connexion du chauffeur exige une connexion"
                r.http == 400 || r.http == 401 -> "Identifiant ou mot de passe incorrect"
                else -> r.message
            }
        }
    }

    fun deconnecterChauffeur() {
        coffre.ecrire(CoffreSecrets.JETON_ACCES, null)
        coffre.ecrire(CoffreSecrets.JETON_RAFRAICHISSEMENT, null)
        etat.maj { it.copy(chauffeurIdentifiant = null, sessionExpireMs = null, sessionTerrainId = null, tripIdEnCours = null) }
    }

    /** Jeton de session valide, rafraichi si besoin ; null si aucune session utilisable. */
    private suspend fun jwt(forcer: Boolean = false): String? = verrouSession.withLock {
        val acces = coffre.lire(CoffreSecrets.JETON_ACCES) ?: return@withLock null
        val expire = etat.courant.sessionExpireMs ?: 0
        if (!forcer && maintenant() < expire - 60_000) return@withLock acces
        val rafraichir = coffre.lire(CoffreSecrets.JETON_RAFRAICHISSEMENT) ?: return@withLock null
        when (val r = api.rafraichirSession(rafraichir)) {
            is ResultatApi.Succes -> {
                coffre.ecrire(CoffreSecrets.JETON_ACCES, r.valeur.jetonAcces)
                coffre.ecrire(CoffreSecrets.JETON_RAFRAICHISSEMENT, r.valeur.jetonRafraichissement)
                etat.maj { it.copy(sessionExpireMs = maintenant() + r.valeur.expireDansS * 1000) }
                r.valeur.jetonAcces
            }
            is ResultatApi.Echec -> {
                if (r.http == 400 || r.http == 401) deconnecterChauffeur()
                null
            }
        }
    }

    // ------------------------------------------------------------------ declarations

    /** Enregistre une declaration dans la file locale ; l'envoi suit des que possible. */
    suspend fun creerDeclaration(type: TypeDeclaration, observation: String?, photos: List<PhotoPrete>) {
        val s = etat.courant
        val appareil = s.appareilId ?: return
        val now = maintenant()
        // Position jointe seulement si elle est recente (2 min) ; sinon aucune, jamais estimee.
        val recente = s.derniereCaptureMs?.let { now - it <= 120_000 } == true
        val decl = DeclarationLocale(
            clientId = UUID.randomUUID().toString(),
            appareilId = appareil,
            type = type.code,
            observation = observation?.trim()?.takeIf { it.isNotEmpty() },
            captureLe = now,
            latitude = if (recente) s.derniereLatitude else null,
            longitude = if (recente) s.derniereLongitude else null,
            positionCaptureLe = if (recente) s.derniereCaptureMs else null,
            vehicleId = s.vehicleId,
            tripId = s.tripIdEnCours,
            statut = StatutDeclaration.EN_ATTENTE,
        )
        val dao = base.declarations()
        dao.inserer(decl)
        photos.forEach { p ->
            dao.insererPhoto(
                PhotoLocale(
                    clientId = UUID.randomUUID().toString(), declarationClientId = decl.clientId,
                    cheminFichier = p.fichier.absolutePath, sha256 = p.sha256, taille = p.taille,
                    typeMime = "image/jpeg", statut = StatutPhoto.EN_ATTENTE,
                ),
            )
        }
        Planificateur.envoyerBientot(context)
    }

    private fun parametres(d: DeclarationLocale, type: TypeDeclaration): String = buildJsonObject {
        put("type", type.code)
        type.parametresFixes.forEach { (k, v) -> put(k, v) }
        put("vehicle_id", d.vehicleId)
        put("trip_id", d.tripId)
        put("description", d.observation)
        put("latitude", d.latitude)
        put("longitude", d.longitude)
        put("position_capture_le", d.positionCaptureLe?.let { ApiTerrainHttp.iso(it) })
        put("appareil_id", d.appareilId)
    }.toString()

    suspend fun envoyerDeclarations(): ResultatEnvoi = verrouDeclarations.withLock {
        val dao = base.declarations()
        val attente = dao.enAttente(50)
        val pieces = dao.piecesEnAttente()
        if (attente.isEmpty() && pieces.isEmpty()) return@withLock ResultatEnvoi.TERMINE
        var jeton = jwt() ?: run {
            etat.noterErreur("Declarations en attente : connexion du chauffeur requise")
            return@withLock ResultatEnvoi.TERMINE // reprise a la connexion du chauffeur
        }
        var resultat = ResultatEnvoi.TERMINE
        if (attente.isNotEmpty()) {
            val ops = attente.mapNotNull { d ->
                val type = TypeDeclaration.depuisCode(d.type) ?: return@mapNotNull null
                OperationTerrain(d.clientId, type.fonction, ApiTerrainHttp.iso(d.captureLe), parametres(d, type))
            }
            var r = api.synchroniser(jeton, ops)
            if (r is ResultatApi.Echec && r.http == 401) {
                jeton = jwt(forcer = true) ?: return@withLock ResultatEnvoi.TERMINE
                r = api.synchroniser(jeton, ops)
            }
            when (r) {
                is ResultatApi.Succes -> {
                    val parClient = r.valeur.associateBy { it.clientId }
                    val now = maintenant()
                    for (d in attente) {
                        val rep = parClient[d.clientId]
                        when (StatutsSynchronisation.interpreter(rep?.statut)) {
                            ActionOperation.SYNCHRONISEE -> {
                                val aPhotos = dao.photosDe(d.clientId).isNotEmpty()
                                val statut = if (aPhotos) StatutDeclaration.PIECES_EN_ATTENTE else StatutDeclaration.SYNCHRONISEE
                                dao.majStatut(d.clientId, statut, null, rep?.objetId, now)
                            }
                            ActionOperation.A_ARBITRER -> dao.majStatut(d.clientId, StatutDeclaration.A_ARBITRER, rep?.message, null, now)
                            ActionOperation.ERREUR_DEFINITIVE -> dao.majStatut(d.clientId, StatutDeclaration.ERREUR_DEFINITIVE, rep?.message, null, now)
                            ActionOperation.A_RENVOYER -> { dao.noterTentative(d.clientId, rep?.message, now); resultat = ResultatEnvoi.A_REESSAYER }
                        }
                    }
                    etat.maj { it.copy(dernierEnvoiDeclarationsMs = maintenant()) }
                }
                is ResultatApi.Echec -> {
                    etat.noterErreur("Declarations : ${r.message}")
                    val classe = Reprise.classer(r.http, r.code, routeAppareil = false)
                    if (classe == ClasseEchec.TEMPORAIRE) return@withLock ResultatEnvoi.A_REESSAYER
                    if (classe == ClasseEchec.SESSION_CHAUFFEUR) return@withLock ResultatEnvoi.TERMINE
                    return@withLock ResultatEnvoi.A_REESSAYER
                }
            }
        }
        if (envoyerPhotos(jeton) == ResultatEnvoi.A_REESSAYER) resultat = ResultatEnvoi.A_REESSAYER
        resultat
    }

    /** Photos envoyees apres leur declaration : enregistrer, televerser, confirmer (D-083). */
    private suspend fun envoyerPhotos(jeton: String): ResultatEnvoi {
        val dao = base.declarations()
        var resultat = ResultatEnvoi.TERMINE
        for (d in dao.piecesEnAttente()) {
            val objet = d.objetServeurId
            if (objet == null) {
                dao.majStatut(d.clientId, StatutDeclaration.A_ARBITRER, "Le serveur n'a pas renvoye l'identifiant de la declaration : photo non rattachable", null, maintenant())
                continue
            }
            var toutes = true
            for (p in dao.photosDe(d.clientId)) {
                if (p.statut == StatutPhoto.CONFIRMEE) continue
                if (p.statut == StatutPhoto.ERREUR_DEFINITIVE) { toutes = false; continue }
                val fichier = File(p.cheminFichier)
                var pieceId = p.pieceId
                var chemin = p.cheminServeur
                if (p.statut == StatutPhoto.EN_ATTENTE) {
                    when (val r = api.enregistrerPiece(jeton, DemandePiece(Routes.OBJET_PIECE_DECLARATION, objet, fichier.name, p.typeMime, p.taille, p.sha256))) {
                        is ResultatApi.Succes -> {
                            pieceId = r.valeur.id; chemin = "${r.valeur.bucket}/${r.valeur.chemin}"
                            dao.majPhoto(p.clientId, StatutPhoto.ENREGISTREE, pieceId, chemin, null)
                        }
                        is ResultatApi.Echec -> { toutes = false; resultat = traiterEchecPhoto(p, r) ?: resultat; continue }
                    }
                }
                if (pieceId == null || chemin == null) { toutes = false; continue }
                if (p.statut == StatutPhoto.EN_ATTENTE || p.statut == StatutPhoto.ENREGISTREE) {
                    if (!fichier.exists()) {
                        dao.majPhoto(p.clientId, StatutPhoto.ERREUR_DEFINITIVE, null, null, "Fichier photo absent de la tablette")
                        toutes = false; continue
                    }
                    when (val r = api.televerserPiece(jeton, chemin, fichier, p.typeMime)) {
                        is ResultatApi.Succes -> dao.majPhoto(p.clientId, StatutPhoto.TELEVERSEE, null, null, null)
                        is ResultatApi.Echec -> {
                            // 409 : objet deja present (televersement precedent sans accuse) -> on confirme.
                            if (r.http != 409) { toutes = false; resultat = traiterEchecPhoto(p, r) ?: resultat; continue }
                        }
                    }
                }
                when (val r = api.confirmerPiece(jeton, pieceId)) {
                    is ResultatApi.Succes -> {
                        dao.majPhoto(p.clientId, StatutPhoto.CONFIRMEE, null, null, null)
                        fichier.delete()
                    }
                    is ResultatApi.Echec -> { toutes = false; resultat = traiterEchecPhoto(p, r) ?: resultat }
                }
            }
            val refusee = dao.photosDe(d.clientId).firstOrNull { it.statut == StatutPhoto.ERREUR_DEFINITIVE }
            when {
                toutes -> dao.majStatut(d.clientId, StatutDeclaration.SYNCHRONISEE, null, null, maintenant())
                // Declaration recue mais photo refusee : jamais presentee comme synchronisee.
                refusee != null -> dao.majStatut(d.clientId, StatutDeclaration.A_ARBITRER, "Photo refusee : ${refusee.motif}", null, maintenant())
            }
        }
        return resultat
    }

    private suspend fun traiterEchecPhoto(p: PhotoLocale, r: ResultatApi.Echec): ResultatEnvoi? {
        val classe = Reprise.classer(r.http, r.code, routeAppareil = false)
        etat.noterErreur("Photo : ${r.message}")
        return when (classe) {
            ClasseEchec.TEMPORAIRE, ClasseEchec.SESSION_CHAUFFEUR -> ResultatEnvoi.A_REESSAYER
            else -> {
                base.declarations().majPhoto(p.clientId, StatutPhoto.ERREUR_DEFINITIVE, null, null, r.message)
                null
            }
        }
    }
}

/** Photo compressee, prete a joindre (voir Photos.kt). */
data class PhotoPrete(val fichier: File, val sha256: String, val taille: Long)
