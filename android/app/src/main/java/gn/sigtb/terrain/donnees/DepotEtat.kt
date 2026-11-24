package gn.sigtb.terrain.donnees

import android.content.Context
import android.util.Log
import gn.sigtb.terrain.coeur.EtapeEnAttente
import gn.sigtb.terrain.coeur.EtapeRejetee
import gn.sigtb.terrain.coeur.ConsigneChauffeur
import gn.sigtb.terrain.coeur.MissionVoyage
import gn.sigtb.terrain.coeur.VoyageSuivant
import gn.sigtb.terrain.coeur.EtatService
import gn.sigtb.terrain.coeur.ListesTerrain
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import gn.sigtb.terrain.coeur.ParametresFrequence
import gn.sigtb.terrain.coeur.ParametresQualification
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Etat non secret de la tablette, persiste en JSON dans des preferences privees et publie en
 * StateFlow pour l'interface et le service (meme processus). Les secrets sont dans CoffreSecrets.
 */
@Serializable
data class EtatLocal(
    // Enregistrement
    val appareilId: String? = null,
    val etatAppareil: String? = null,
    val revoque: Boolean = false,
    val versionMinRequise: String? = null,
    // Configuration recue du serveur
    val configurationRecueMs: Long? = null,
    val vehicleId: String? = null,
    val immatriculation: String? = null,
    val frequences: FrequencesServeur? = null,
    val lotMax: Int? = null,
    val lotReduit: Int? = null,
    val enService: Boolean? = null,
    val posteLibelle: String? = null,
    val chauffeurServeur: String? = null,
    val noteInformationSignee: Boolean? = null,
    val finPrevueMs: Long? = null,
    /** serveur_le moins l'heure locale a la reception : affiche, jamais applique aux captures. */
    val deriveHorlogeMs: Long? = null,
    val jetonExpireMs: Long? = null,
    // gps_parametres() si lisible par l'appareil (sinon valeurs par defaut)
    val seuilArretKmh: Double? = null,
    val precisionImpreciseM: Float? = null,
    val parametresGpsEssaiMs: Long? = null,
    // Service du chauffeur (code chauffeur + tablette, contrats 3.7)
    val driverId: String? = null,
    val sessionServiceId: String? = null,
    /** `collecte_autorisee` de l'objet service (session ouverte sur la tablette, D-157). */
    val collecteAutorisee: Boolean? = null,
    val serviceRecuMs: Long? = null,
    val tripIdEnCours: String? = null,
    // Voyage engage et etapes declarees (D-213), tels que lus dans l'objet service.
    val tripReference: String? = null,
    val tripEtat: String? = null,
    val etapesEnAttente: List<EtapeEnAttente> = emptyList(),
    val derniereEtapeRejetee: EtapeRejetee? = null,
    // Mission, voyages suivants et consignes du dispatch (D-215), tels que lus dans l'objet service.
    val mission: MissionVoyage? = null,
    val voyagesSuivants: List<VoyageSuivant> = emptyList(),
    val consignes: List<ConsigneChauffeur> = emptyList(),
    // Service et collecte
    val serviceDemande: Boolean = false,
    val serviceActif: Boolean = false,
    val collecteActive: Boolean = false,
    val motifBlocage: String? = null,
    val etatDeplacement: String? = null,
    val intervalleS: Int? = null,
    val fournisseurLocalisation: String? = null,
    // Derniere mesure enregistree
    val derniereLatitude: Double? = null,
    val derniereLongitude: Double? = null,
    val dernierePrecisionM: Float? = null,
    val derniereCaptureMs: Long? = null,
    // Diagnostic
    val dernierEnvoiPositionsMs: Long? = null,
    val dernierEnvoiDeclarationsMs: Long? = null,
    val derniereSanteMs: Long? = null,
    val derniereErreur: String? = null,
    val derniereErreurMs: Long? = null,
    val dernierDemarrageServiceMs: Long? = null,
    val dernierArretServiceMs: Long? = null,
    // Saisies structurees (D-221)
    /** Profil d'accueil choisi sur la tablette (chauffeur, pointeur, peseur) : presentation seulement. */
    val profil: String? = null,
    /** Derniere copie des listes de choix lue du serveur, avec son heure. */
    val listes: ListesTerrain? = null,
    val listesErreur: String? = null,
    /** Derniere lecture en ligne des points du controle avant depart (D-217), avec son heure. */
    val controlePoints: gn.sigtb.terrain.coeur.LecturePointsControle? = null,
    val controlePointsErreur: String? = null,
    /** Codes d'arret et arret en cours lus du serveur (D-231), avec leur heure. */
    val codesArret: gn.sigtb.terrain.coeur.LectureCodesArret? = null,
    val codesArretErreur: String? = null,
    /** Derniere releve de passation et defauts ouverts lus du serveur (D-232), avec leur heure. */
    val lectureReleve: gn.sigtb.terrain.coeur.LectureReleve? = null,
    val lectureReleveErreur: String? = null,
    // Mise a jour integree (D-221)
    val majFiche: MiseAJourIntegree.Fiche? = null,
    val majAdresse: String? = null,
    val majVerifieeMs: Long? = null,
    /** Etape en cours ou derniere issue lisible (telechargement, verification, installation, refus). */
    val majMessage: String? = null,
) {
    val enregistree: Boolean get() = appareilId != null

    /** Service ouvert par un chauffeur sur cette tablette (sinon pas de collecte, D-151). */
    val serviceOuvert: Boolean get() = sessionServiceId != null

    /**
     * Etat de service pour la politique D-151. L'anciennete retenue est la plus ancienne des deux
     * informations (etat de l'appareil, ouverture du service) : la plus perimee fait foi.
     */
    fun etatService(): EtatService? {
        val config = configurationRecueMs ?: return null
        val recue = serviceRecuMs?.let { minOf(it, config) } ?: config
        return EtatService(etatAppareil, vehicleId, enService, noteInformationSignee, finPrevueMs, recue, collecteAutorisee)
    }

    fun parametresFrequence(): ParametresFrequence {
        val defaut = ParametresFrequence()
        val f = frequences
        return defaut.copy(
            mouvementS = f?.mouvementS ?: defaut.mouvementS,
            lentS = f?.lentS ?: defaut.lentS,
            arretS = f?.arretS ?: defaut.arretS,
            immobilisationS = f?.immobilisationS ?: defaut.immobilisationS,
            vitesseArretKmh = seuilArretKmh ?: defaut.vitesseArretKmh,
        )
    }

    fun parametresQualification(): ParametresQualification {
        val defaut = ParametresQualification()
        return defaut.copy(precisionMaxM = precisionImpreciseM ?: defaut.precisionMaxM)
    }
}

@Serializable
data class FrequencesServeur(val mouvementS: Int, val lentS: Int, val arretS: Int, val immobilisationS: Int)

class DepotEtat(context: Context) {

    private val prefs = context.applicationContext.getSharedPreferences(FICHIER, Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = false }
    private val flux = MutableStateFlow(charger())

    val etat: StateFlow<EtatLocal> = flux.asStateFlow()

    val courant: EtatLocal get() = flux.value

    @Synchronized
    fun maj(transformation: (EtatLocal) -> EtatLocal): EtatLocal {
        val nouveau = transformation(flux.value)
        if (nouveau != flux.value) {
            prefs.edit().putString(CLE, json.encodeToString(EtatLocal.serializer(), nouveau)).commit()
            flux.value = nouveau
        }
        return nouveau
    }

    fun noterErreur(message: String, maintenantMs: Long = System.currentTimeMillis()) {
        maj { it.copy(derniereErreur = message, derniereErreurMs = maintenantMs) }
    }

    private fun charger(): EtatLocal {
        val brut = prefs.getString(CLE, null) ?: return EtatLocal()
        return try {
            json.decodeFromString(EtatLocal.serializer(), brut)
        } catch (e: Exception) {
            Log.e("SigtbEtat", "Etat local illisible, reinitialise", e)
            EtatLocal()
        }
    }

    companion object {
        private const val FICHIER = "sigtb_etat"
        private const val CLE = "etat"
    }
}
