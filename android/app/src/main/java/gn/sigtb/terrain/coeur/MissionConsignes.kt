package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/**
 * Espace chauffeur (D-215, migration 20261228090000_mission_consignes_chauffeur) : mission du
 * voyage engage, voyages suivants du poste, consignes du dispatch avec accuse de lecture, demande
 * d'assistance. Tout vient de l'objet service lu par le jeton ; une valeur absente est affichee
 * « non renseigne », jamais devinee. L'accuse et la demande partent par la file hors ligne et la
 * porte `appareil_synchroniser` ; le serveur fixe camion, chauffeur et voyage.
 */
@Serializable
data class MissionVoyage(
    val tripId: String? = null,
    val reference: String? = null,
    val etat: String? = null,
    val datePrevue: String? = null,
    val ordre: Int? = null,
    val posteLibelle: String? = null,
    val siteChargement: String? = null,
    val destination: String? = null,
    val chargeuse: String? = null,
    val immatriculation: String? = null,
    val chauffeurNom: String? = null,
    val distancePrevueKm: Double? = null,
)

@Serializable
data class VoyageSuivant(
    val tripId: String,
    val reference: String? = null,
    val etat: String? = null,
    val datePrevue: String? = null,
    val ordre: Int? = null,
    val siteChargement: String? = null,
    val destination: String? = null,
)

@Serializable
data class ConsigneChauffeur(
    val id: String,
    val categorie: String? = null,
    val texte: String,
    val cible: String? = null,
    val tripReference: String? = null,
    val emiseLeMs: Long? = null,
    val expireLeMs: Long? = null,
    /** Heure de lecture connue du serveur ; null = pas encore d'accuse recu par le serveur. */
    val luLeMs: Long? = null,
)

/** Etat d'une consigne pour l'ecran, file locale comprise. */
enum class EtatLecture(val libelle: String) {
    NON_LUE("Non lue"),
    LUE_EN_ATTENTE("Lue : en cours de transmission au bureau"),
    LUE("Lue, accuse recu par le bureau"),
}

/** Accuse local d'une consigne, reduit a ce qui compte pour le calcul. */
data class AccuseLocal(val consigneId: String, val statut: String)

object Mission {

    const val NON_RENSEIGNE = "non renseigne"

    fun texte(v: String?): String = v?.trim()?.takeIf { it.isNotEmpty() } ?: NON_RENSEIGNE

    fun distance(km: Double?): String = km?.let { "${"%.0f".format(java.util.Locale.FRANCE, it)} km (prevue)" } ?: NON_RENSEIGNE

    /** Libelle court d'un voyage suivant : ordre, reference, trajet. */
    fun resumeSuivant(v: VoyageSuivant): String {
        val ordre = v.ordre?.let { "n° $it - " } ?: ""
        return "$ordre${texte(v.reference)} : ${texte(v.siteChargement)} vers ${texte(v.destination)}"
    }
}

object Consignes {

    const val TYPE_LECTURE = "consigne_lue"
    const val FONCTION_LECTURE = "appareil_accuser_lecture_consigne"
    const val LIBELLE_LECTURE = "Consigne lue"

    private val json = Json { ignoreUnknownKeys = true }

    private val CATEGORIES = mapOf(
        "information" to "Information",
        "itineraire" to "Itineraire",
        "chargement" to "Chargement",
        "dechargement" to "Dechargement",
        "attente" to "Attente",
        "securite" to "Securite",
        "autre" to "Autre",
    )

    fun libelleCategorie(c: String?): String = c?.let { CATEGORIES[it] ?: it } ?: "Consigne"

    /** Statuts locaux qui ne comptent plus : refusee, a arbitrer ou corrigee. */
    private val ECARTES = setOf(StatutDeclaration.ERREUR_DEFINITIVE, StatutDeclaration.A_ARBITRER, StatutDeclaration.REMPLACEE)

    /**
     * Etat d'une consigne : lue si le serveur a l'heure de lecture ; lue en attente si un accuse
     * local est en file (ou envoye, avant la prochaine lecture de l'objet service) ; sinon non lue.
     */
    fun etat(c: ConsigneChauffeur, locaux: List<AccuseLocal>): EtatLecture = when {
        c.luLeMs != null -> EtatLecture.LUE
        locaux.any { it.consigneId == c.id && it.statut !in ECARTES } -> EtatLecture.LUE_EN_ATTENTE
        else -> EtatLecture.NON_LUE
    }

    /** Nombre de consignes encore a lire (ni accuse serveur, ni accuse en file). */
    fun nonLues(consignes: List<ConsigneChauffeur>, locaux: List<AccuseLocal>): Int =
        consignes.count { etat(it, locaux) == EtatLecture.NON_LUE }

    /** Les non lues d'abord, puis les plus recentes. */
    fun ordonner(consignes: List<ConsigneChauffeur>, locaux: List<AccuseLocal>): List<ConsigneChauffeur> =
        consignes.sortedWith(compareBy<ConsigneChauffeur> { etat(it, locaux) != EtatLecture.NON_LUE }.thenByDescending { it.emiseLeMs ?: 0L })

    fun encoderValeurs(consigneId: String): String = buildJsonObject { put("consigne_id", consigneId) }.toString()

    fun consigneDe(valeurs: String?): String? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            ((json.parseToJsonElement(valeurs) as? JsonObject)?.get("consigne_id") as? JsonPrimitive)?.contentOrNull
        } catch (e: Exception) {
            null
        }
    }

    /** Parametres de `appareil_accuser_lecture_consigne` (cle `k` -> `p_k`). */
    fun parametres(consigneId: String, clientId: String, captureLe: String, driverId: String?): String = buildJsonObject {
        put("client_id", clientId)
        put("capture_le", captureLe)
        put("consigne_id", consigneId)
        driverId?.let { put("driver_id", it) }
    }.toString()
}

/** Motif d'une demande d'assistance : codes de `assistance_motifs()` cote serveur. */
enum class MotifAssistance(val code: String, val libelle: String) {
    PANNE("panne", "Panne"),
    CREVAISON("crevaison", "Crevaison"),
    ACCIDENT("accident", "Accident"),
    ROUTE_BLOQUEE("route_bloquee", "Route bloquee"),
    CHARGEMENT("chargement", "Probleme de chargement"),
    CARBURANT("carburant", "Carburant"),
    SANTE("sante", "Sante"),
    SECURITE("securite", "Securite"),
    AUTRE("autre", "Autre (preciser)");

    companion object {
        fun depuisCode(code: String?): MotifAssistance? = entries.firstOrNull { it.code == code }
    }
}

object Assistance {

    const val TYPE = "demande_assistance"
    const val FONCTION = "appareil_demander_assistance"
    const val LIBELLE = "Demande d'aide"

    private val json = Json { ignoreUnknownKeys = true }

    /** Erreur lisible, ou null si la demande peut partir (meme regle que le serveur). */
    fun valider(motif: MotifAssistance?, description: String?): String? = when {
        motif == null -> "Choisir le motif"
        motif == MotifAssistance.AUTRE && description.isNullOrBlank() -> "Preciser la difficulte pour « Autre »"
        (description?.trim()?.length ?: 0) > 2000 -> "2000 caracteres au plus"
        else -> null
    }

    fun encoderValeurs(motif: MotifAssistance): String = buildJsonObject { put("motif", motif.code) }.toString()

    fun motifDe(valeurs: String?): MotifAssistance? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            MotifAssistance.depuisCode(((json.parseToJsonElement(valeurs) as? JsonObject)?.get("motif") as? JsonPrimitive)?.contentOrNull)
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Parametres de `appareil_demander_assistance`. Le voyage envoye n'est qu'un controle : le
     * serveur derive le voyage engage et conserve un ecart. Position seulement avec son heure.
     */
    fun parametres(motif: MotifAssistance, clientId: String, captureLe: String, description: String?, contexte: ContexteSaisie): String =
        buildJsonObject {
            put("client_id", clientId)
            put("capture_le", captureLe)
            put("motif", motif.code)
            description?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
            if (contexte.latitude != null && contexte.longitude != null && contexte.positionCaptureLe != null) {
                put("latitude", contexte.latitude)
                put("longitude", contexte.longitude)
                put("position_capture_le", contexte.positionCaptureLe)
            }
            contexte.tripId?.let { put("trip_id", it) }
            contexte.driverId?.let { put("driver_id", it) }
        }.toString()

    fun resume(valeurs: String?): String = motifDe(valeurs)?.let { "Aide demandee : ${it.libelle} (a traiter par le bureau)" } ?: "Motif inconnu"
}
