package gn.sigtb.terrain

import android.annotation.SuppressLint
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import gn.sigtb.terrain.coeur.ActionOperation
import gn.sigtb.terrain.coeur.ClasseEchec
import gn.sigtb.terrain.coeur.Codes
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
import gn.sigtb.terrain.donnees.EtatLocal
import gn.sigtb.terrain.donnees.PhotoLocale
import gn.sigtb.terrain.donnees.PositionLocale
import gn.sigtb.terrain.localisation.Capteurs
import gn.sigtb.terrain.localisation.ServiceCollecte
import gn.sigtb.terrain.reseau.ApiTerrain
import gn.sigtb.terrain.reseau.ApiTerrainHttp
import gn.sigtb.terrain.reseau.ChauffeurAffecte
import gn.sigtb.terrain.reseau.DemandePiece
import gn.sigtb.terrain.reseau.IdentiteAppareil
import gn.sigtb.terrain.reseau.Inventaire
import gn.sigtb.terrain.reseau.LotPositions
import gn.sigtb.terrain.reseau.OperationTerrain
import gn.sigtb.terrain.reseau.ParametresDeclaration
import gn.sigtb.terrain.reseau.PositionEnvoyee
import gn.sigtb.terrain.reseau.ResultatApi
import gn.sigtb.terrain.reseau.Routes
import gn.sigtb.terrain.reseau.Sante
import gn.sigtb.terrain.reseau.ServiceChauffeur
import gn.sigtb.terrain.securite.CoffreSecrets
import gn.sigtb.terrain.sync.Planificateur
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.util.UUID

enum class ResultatEnvoi { TERMINE, A_REESSAYER, ARRETE }

/**
 * Cas d'usage de l'application, partages par l'interface, le service et les workers.
 * Toutes les ecritures sont authentifiees par le jeton d'appareil ; le chauffeur s'identifie
 * par son nom et son code a 6 chiffres (decision du proprietaire du 2026-11-22).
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

    private fun maintenant() = System.currentTimeMillis()

    fun identite(): IdentiteAppareil? {
        val id = etat.courant.appareilId ?: return null
        val jeton = coffre.lire(CoffreSecrets.JETON_APPAREIL) ?: return null
        return IdentiteAppareil(id, jeton)
    }

    // ------------------------------------------------------------------ enregistrement (lot 2)

    @SuppressLint("HardwareIds")
    private fun identifiantMateriel(): String =
        Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID).orEmpty()

    /** Echange le code d'invitation contre un jeton d'appareil. Renvoie un message d'erreur ou null. */
    suspend fun enregistrer(codeSaisi: String, numeroSerie: String?): String? {
        val code = Codes.invitation(codeSaisi) ?: return "Code d'invitation incomplet (XXXX-XXXX-XXXX)"
        val inv = Inventaire(
            identifiantMateriel = identifiantMateriel(),
            modele = "${Build.MANUFACTURER} ${Build.MODEL}".trim(),
            numeroSerie = numeroSerie?.trim()?.takeIf { it.isNotEmpty() },
            versionAndroid = Build.VERSION.RELEASE.orEmpty(),
            versionApp = BuildConfig.VERSION_NAME,
        )
        return when (val r = api.echangerInvitation(code, inv)) {
            is ResultatApi.Succes -> {
                coffre.ecrire(CoffreSecrets.JETON_APPAREIL, r.valeur.jeton)
                etat.maj {
                    // Nouvel appareil : l'etat de l'ancien ne s'applique plus.
                    EtatLocal(
                        appareilId = r.valeur.appareilId, etatAppareil = "en_attente",
                        jetonExpireMs = r.valeur.jetonExpireMs, serviceDemande = it.serviceDemande,
                    )
                }
                rafraichirConfiguration()
                null
            }
            is ResultatApi.Echec -> when {
                r.http == null -> "Pas de reseau : l'enregistrement exige une connexion"
                r.code == Routes.CODE_JETON_REFUSE -> "Code invalide, expire ou deja utilise : demander un nouveau code"
                r.code == "23505" -> "Tablette deja enregistree : demander une invitation de reenregistrement"
                r.code == "22023" -> "Identifiant de la tablette illisible : ${r.message}"
                else -> r.message
            }
        }
    }

    // ------------------------------------------------------------------ etat, configuration, sante

    /**
     * Etat de l'appareil (`appareil_authentifier`), etat du service (`appareil_etat_service`),
     * parametres GPS si lisibles, rotation du jeton a moins de 14 jours de son expiration. Appelee meme apres un
     * refus du jeton : c'est la sonde qui leve le refus si l'appareil est reactive.
     */
    suspend fun rafraichirConfiguration(): Boolean {
        val id = identite() ?: return false
        when (val r = api.authentifier(id)) {
            is ResultatApi.Succes -> {
                val a = r.valeur
                val recue = maintenant()
                etat.maj {
                    it.copy(
                        etatAppareil = a.statut, vehicleId = a.vehicleId, immatriculation = a.immatriculation,
                        jetonExpireMs = a.jetonExpireMs ?: it.jetonExpireMs, configurationRecueMs = recue,
                        revoque = false, versionMinRequise = null,
                    )
                }
                // Camion change ou retire : le service ouvert sur l'ancien camion ne vaut plus.
                if (etat.courant.vehicleId == null) effacerService()
            }
            is ResultatApi.Echec -> {
                traiterEchec(r)
                return false
            }
        }
        // Etat du service (appareil_etat_service) : seulement pour un appareil actif.
        if (etat.courant.etatAppareil == "actif") {
            when (val c = api.etatService(id)) {
                is ResultatApi.Succes -> appliquerService(c.valeur)
                is ResultatApi.Echec -> traiterEchec(c)
            }
        }
        lireParametresGps(id)
        renouvelerJetonSiBesoin(id)
        return true
    }

    /**
     * `gps_parametres()` : seuil d'arret et precision imprecise. En production, la fonction n'est
     * accordee qu'aux comptes, pas au role anon de la tablette : l'essai est fait au plus toutes
     * les 6 h, son echec est silencieux et les valeurs par defaut restent en vigueur.
     */
    private suspend fun lireParametresGps(id: IdentiteAppareil) {
        val dernier = etat.courant.parametresGpsEssaiMs
        if (dernier != null && maintenant() - dernier < 6 * 3_600_000L) return
        etat.maj { it.copy(parametresGpsEssaiMs = maintenant()) }
        val r = api.parametresGps(id)
        if (r is ResultatApi.Succes) {
            val recue = maintenant()
            etat.maj {
                it.copy(
                    seuilArretKmh = r.valeur.arretKmh ?: it.seuilArretKmh,
                    precisionImpreciseM = r.valeur.precisionImpreciseM ?: it.precisionImpreciseM,
                    deriveHorlogeMs = r.valeur.serveurLeMs?.let { s -> s - recue } ?: it.deriveHorlogeMs,
                )
            }
        }
    }

    private suspend fun renouvelerJetonSiBesoin(id: IdentiteAppareil) {
        val expire = etat.courant.jetonExpireMs ?: return
        if (expire - maintenant() > 14L * 86_400_000L) return
        when (val r = api.renouvelerJeton(id)) {
            is ResultatApi.Succes -> {
                coffre.ecrire(CoffreSecrets.JETON_APPAREIL, r.valeur.jeton)
                etat.maj { it.copy(jetonExpireMs = r.valeur.jetonExpireMs) }
            }
            is ResultatApi.Echec -> traiterEchec(r)
        }
    }

    /** Diagnostic de l'appareil (`appareil_diagnostic`, lot 2). */
    suspend fun envoyerSante(): Boolean {
        val id = identite() ?: return false
        if (etat.courant.revoque) return false
        val sante = Sante(
            batteriePct = Capteurs.batteriePct(context),
            versionAndroid = Build.VERSION.RELEASE.orEmpty(),
            versionApp = BuildConfig.VERSION_NAME,
            derniereErreur = etat.courant.derniereErreur,
        )
        return when (val r = api.diagnostic(id, sante)) {
            is ResultatApi.Succes -> { etat.maj { it.copy(derniereSanteMs = maintenant()) }; true }
            is ResultatApi.Echec -> { traiterEchec(r); false }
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

    /** Traitement commun d'un echec. Renvoie la classe. */
    private fun traiterEchec(r: ResultatApi.Echec): ClasseEchec {
        val classe = Reprise.classer(r.http, r.code, r.message)
        when (classe) {
            ClasseEchec.JETON_REFUSE -> marquerJetonRefuse(r.message)
            ClasseEchec.APPAREIL_INACTIF -> etat.noterErreur("Tablette inactive ou sans camion (${r.code})")
            ClasseEchec.VERSION_REFUSEE -> etat.maj {
                it.copy(versionMinRequise = r.message, derniereErreur = "Mise a jour requise", derniereErreurMs = maintenant())
            }
            ClasseEchec.PASSERELLE -> etat.noterErreur("Passerelle refusee (cle publique du build ?) : ${r.message}")
            else -> etat.noterErreur(r.message)
        }
        return classe
    }

    /**
     * Jeton refuse (revocation, suspension, remplacement, expiration) : la tablette cesse d'envoyer
     * et de collecter, et l'affiche. La surveillance continue d'interroger l'etat de l'appareil :
     * une reactivation par l'administrateur leve le refus.
     */
    fun marquerJetonRefuse(message: String) {
        etat.maj {
            it.copy(
                revoque = true, collecteActive = false, serviceDemande = false,
                motifBlocage = "Jeton refuse par le serveur",
                derniereErreur = "Jeton d'appareil refuse : $message", derniereErreurMs = maintenant(),
            )
        }
        effacerService()
        context.stopService(Intent(context, ServiceCollecte::class.java))
    }

    // ------------------------------------------------------------------ service du chauffeur

    suspend fun chauffeursAffectes(): Pair<List<ChauffeurAffecte>, String?> {
        val id = identite() ?: return emptyList<ChauffeurAffecte>() to "Tablette non enregistree"
        return when (val r = api.chauffeursAffectes(id)) {
            is ResultatApi.Succes ->
                r.valeur to if (r.valeur.isEmpty()) "Aucun chauffeur affecte a ce camion : voir le chef de poste" else null
            is ResultatApi.Echec -> {
                traiterEchec(r)
                emptyList<ChauffeurAffecte>() to if (r.http == null) "Pas de reseau" else r.message
            }
        }
    }

    /** Ouverture du service : nom choisi et code a 6 chiffres, verifies par le serveur (contrats 3.7). */
    suspend fun ouvrirService(chauffeur: ChauffeurAffecte, code: String): String? {
        if (!Codes.codeChauffeurValide(code)) return "Le code chauffeur compte 6 chiffres"
        val id = identite() ?: return "Tablette non enregistree"
        return when (val r = api.ouvrirService(id, chauffeur.driverId, code)) {
            is ResultatApi.Succes -> {
                val s = r.valeur
                appliquerService(s)
                Planificateur.envoyerBientot(context)
                when {
                    // Note non signee : le serveur n'ouvre pas de session (D-151) et le dit.
                    s.noteInformationSignee != true -> "Note d'information non signee : service non ouvert, pas de collecte"
                    s.sessionId == null || s.collecteAutorisee != true -> "Service non ouvert par le serveur"
                    s.enService != true -> "Aucun shift ouvert pour ce camion : pas de collecte"
                    else -> null
                }
            }
            is ResultatApi.Echec -> {
                val classe = traiterEchec(r)
                when {
                    r.http == null -> "Pas de reseau : l'ouverture du service exige une connexion"
                    classe == ClasseEchec.JETON_REFUSE -> "Tablette refusee par le serveur"
                    // 403 + 42501 : code incorrect, trop d'essais, chauffeur non affecte, poste termine.
                    // Refus du code, jamais une revocation de la tablette.
                    r.code == "42501" -> messageRefusService(r.message)
                    else -> r.message
                }
            }
        }
    }

    private fun messageRefusService(message: String): String = when {
        message.startsWith("chauffeur_non_affecte") -> "Chauffeur non affecte a ce camion dans un poste ouvert"
        message.startsWith("poste_termine") -> "Fin prevue du poste depassee"
        message.contains("tentatives") -> "Trop d'essais : reessayer dans quelques minutes"
        message.contains("incorrect") -> "Code chauffeur incorrect"
        else -> message
    }

    suspend fun fermerService(): String? {
        val id = identite()
        val r = if (id != null) api.fermerService(id) else null
        if (r is ResultatApi.Succes) appliquerService(r.valeur) else effacerService()
        return if (r is ResultatApi.Echec) "Service ferme sur la tablette ; serveur non informe (${r.message})" else null
    }

    /** Objet service du serveur applique tel quel : aucune valeur locale ne survit a sa reponse. */
    private fun appliquerService(s: ServiceChauffeur) {
        val ouvert = s.sessionId != null
        etat.maj {
            it.copy(
                driverId = if (ouvert) s.driverId else null,
                chauffeurServeur = if (ouvert) s.chauffeurNom else null,
                sessionServiceId = s.sessionId,
                collecteAutorisee = s.collecteAutorisee,
                enService = s.enService,
                posteLibelle = s.posteLibelle,
                noteInformationSignee = if (ouvert) s.noteInformationSignee else null,
                finPrevueMs = s.finPrevueMs,
                tripIdEnCours = s.tripIdEnCours,
                vehicleId = s.vehicleId ?: it.vehicleId,
                immatriculation = s.immatriculation ?: it.immatriculation,
                serviceRecuMs = maintenant(),
            )
        }
    }

    private fun effacerService() {
        etat.maj {
            it.copy(
                driverId = null, chauffeurServeur = null, sessionServiceId = null, collecteAutorisee = null, enService = null,
                posteLibelle = null, noteInformationSignee = null, finPrevueMs = null, tripIdEnCours = null,
                serviceRecuMs = null,
            )
        }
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
                    return@withLock when (traiterEchec(r)) {
                        ClasseEchec.LOT_TROP_GRAND -> {
                            etat.maj { it.copy(lotReduit = FileEnvoi.reduireLot(lignes.size)) }
                            ResultatEnvoi.A_REESSAYER
                        }
                        ClasseEchec.DEFINITIF -> {
                            // Lot refuse tel quel (400) : conserve localement avec son motif, jamais corrige en silence.
                            dao.rejeterLot(lot, r.code ?: "refus_${r.http}")
                            ResultatEnvoi.A_REESSAYER
                        }
                        ClasseEchec.JETON_REFUSE, ClasseEchec.VERSION_REFUSEE -> ResultatEnvoi.ARRETE
                        else -> ResultatEnvoi.A_REESSAYER
                    }
                }
            }
        }
        ResultatEnvoi.A_REESSAYER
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
            driverId = s.driverId,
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

    private fun parametres(d: DeclarationLocale, type: TypeDeclaration): String = ParametresDeclaration.json(
        type = type,
        clientId = d.clientId,
        captureLe = ApiTerrainHttp.iso(d.captureLe),
        description = d.observation,
        latitude = d.latitude,
        longitude = d.longitude,
        positionCaptureLe = d.positionCaptureLe?.let { ApiTerrainHttp.iso(it) },
        tripId = d.tripId,
        driverId = d.driverId,
    )

    /** Porte `appareil_synchroniser` (D-159), authentifiee par l'en-tete X-SIGTB-Jeton. */
    suspend fun envoyerDeclarations(): ResultatEnvoi = verrouDeclarations.withLock {
        val id = identite() ?: return@withLock ResultatEnvoi.ARRETE
        if (etat.courant.revoque) return@withLock ResultatEnvoi.ARRETE
        val dao = base.declarations()
        val attente = dao.enAttente(50)
        var resultat = ResultatEnvoi.TERMINE
        if (attente.isNotEmpty()) {
            val ops = attente.mapNotNull { d ->
                val type = TypeDeclaration.depuisCode(d.type) ?: return@mapNotNull null
                OperationTerrain(d.clientId, type.fonction, ApiTerrainHttp.iso(d.captureLe), parametres(d, type))
            }
            when (val r = api.synchroniser(id, ops)) {
                is ResultatApi.Succes -> {
                    val parClient = r.valeur.associateBy { it.clientId }
                    val now = maintenant()
                    for (d in attente) {
                        val rep = parClient[d.clientId]
                        when (StatutsSynchronisation.interpreter(rep?.statut, rep?.reessayable == true, rep?.statutOrigine)) {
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
                    return@withLock when (traiterEchec(r)) {
                        ClasseEchec.JETON_REFUSE, ClasseEchec.VERSION_REFUSEE -> ResultatEnvoi.ARRETE
                        else -> ResultatEnvoi.A_REESSAYER
                    }
                }
            }
        }
        if (envoyerPhotos(id) == ResultatEnvoi.A_REESSAYER) resultat = ResultatEnvoi.A_REESSAYER
        resultat
    }

    /** Photos envoyees apres leur declaration : enregistrer, televerser, confirmer (D-083). */
    private suspend fun envoyerPhotos(id: IdentiteAppareil): ResultatEnvoi {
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
                    when (val r = api.enregistrerPiece(id, DemandePiece(objet, fichier.name, p.typeMime, p.taille, p.sha256))) {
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
                    when (val r = api.televerserPiece(id, chemin, fichier, p.typeMime)) {
                        is ResultatApi.Succes -> dao.majPhoto(p.clientId, StatutPhoto.TELEVERSEE, null, null, null)
                        is ResultatApi.Echec -> {
                            // 409 : objet deja present (televersement precedent sans accuse) -> on confirme.
                            // Autre refus du stockage : la photo reste en file, le motif est affiche,
                            // jamais presentee comme envoyee (depot par jeton a verifier sur la pile reelle).
                            if (r.http != 409) {
                                toutes = false
                                val motif = "Televersement de la photo refuse par le stockage (${r.http ?: "reseau"}) : ${r.message}"
                                dao.majPhoto(p.clientId, StatutPhoto.ENREGISTREE, null, null, motif)
                                etat.noterErreur(motif)
                                resultat = ResultatEnvoi.A_REESSAYER
                                continue
                            }
                        }
                    }
                }
                when (val r = api.confirmerPiece(id, pieceId)) {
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
        return when (traiterEchec(r)) {
            ClasseEchec.TEMPORAIRE, ClasseEchec.PASSERELLE, ClasseEchec.JETON_REFUSE -> ResultatEnvoi.A_REESSAYER
            else -> {
                base.declarations().majPhoto(p.clientId, StatutPhoto.ERREUR_DEFINITIVE, null, null, r.message)
                null
            }
        }
    }
}

/** Photo compressee, prete a joindre (voir Photos.kt). */
data class PhotoPrete(val fichier: File, val sha256: String, val taille: Long)
