package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/** Code d'arret declarable par le chauffeur (`codes_temps` actif, saisie chauffeur, D-231). */
@Serializable
data class CodeArret(val code: String, val libelle: String, val classe: String? = null)

/** Arret en cours du camion connu du serveur (`appareil_codes_arret().arret_ouvert`). */
@Serializable
data class ArretServeur(
    val evenementId: String? = null,
    val code: String? = null,
    val libelle: String? = null,
    val debutLeMs: Long? = null,
    val clientId: String? = null,
)

/**
 * Lecture `appareil_codes_arret` (D-231), copiee avec l'heure du serveur et l'heure de reception :
 * hors connexion la copie est affichee avec sa date, jamais comme actuelle (CDC 15).
 */
@Serializable
data class LectureCodesArret(
    val serveurLeMs: Long?,
    val recueLeMs: Long,
    val codes: List<CodeArret> = emptyList(),
    val arretOuvert: ArretServeur? = null,
)

/** Phase d'un arret declare (`p_phase`). */
enum class PhaseArret(val code: String, val type: String) {
    DEBUT("debut", "arret_debut"),
    FIN("fin", "arret_fin");

    companion object {
        fun depuisType(type: String?): PhaseArret? = entries.firstOrNull { it.type == type }
    }
}

/** Arret local de la file, reduit a ce qui compte pour le calcul de l'etat. */
data class ArretLocal(
    val clientId: String,
    val phase: PhaseArret,
    val code: String?,
    val libelle: String?,
    val captureLeMs: Long,
    val statut: String,
)

/** Arret en cours tel que la tablette l'affiche. */
data class ArretEnCours(
    val code: String?,
    val libelle: String?,
    val debutLeMs: Long?,
    /** Vrai : declare sur la tablette, pas encore confirme par le serveur. */
    val enAttente: Boolean,
)

/**
 * Arrets declares par le chauffeur (D-231, porte `appareil_synchroniser`, fonction
 * `appareil_declarer_arret`). Un arret a la fois par camion ; la fin ferme l'arret ouvert. Le
 * serveur fixe camion, chauffeur, voyage et site ; la tablette n'envoie que le code, la phase,
 * l'heure, la position recente et une description facultative.
 */
object Arrets {

    const val FONCTION = "appareil_declarer_arret"
    const val LIBELLE = "J'ai un arret"
    const val DESCRIPTION_MAX = 2000

    private val json = Json { ignoreUnknownKeys = true }

    /** Statuts locaux qui ne comptent pas (refuse, a arbitrer, corrige). */
    private val ECARTES = setOf(StatutDeclaration.A_ARBITRER, StatutDeclaration.ERREUR_DEFINITIVE, StatutDeclaration.REMPLACEE)

    /**
     * Etat de l'arret : la derniere declaration locale retenue (non refusee) fait foi si elle n'est
     * pas encore envoyee ou si elle est posterieure a la lecture du serveur ; sinon l'arret ouvert
     * lu du serveur. Aucune lecture et aucune declaration : aucun arret connu.
     */
    fun enCours(lecture: LectureCodesArret?, locaux: List<ArretLocal>): ArretEnCours? {
        val dernier = locaux.filter { it.statut !in ECARTES }.maxByOrNull { it.captureLeMs }
        val recue = lecture?.recueLeMs
        val localPrime = dernier != null &&
            (dernier.statut == StatutDeclaration.EN_ATTENTE || recue == null || dernier.captureLeMs >= recue)
        if (localPrime && dernier != null) {
            return when (dernier.phase) {
                PhaseArret.DEBUT -> ArretEnCours(dernier.code, dernier.libelle, dernier.captureLeMs,
                    enAttente = dernier.statut != StatutDeclaration.SYNCHRONISEE)
                PhaseArret.FIN -> null
            }
        }
        val s = lecture?.arretOuvert ?: return null
        return ArretEnCours(s.code, s.libelle, s.debutLeMs, enAttente = false)
    }

    /** Duree lisible depuis le debut (heures et minutes) ; null sans heure de debut. */
    fun duree(debutLeMs: Long?, maintenantMs: Long): String? {
        if (debutLeMs == null) return null
        val min = (maintenantMs - debutLeMs) / 60_000L
        return when {
            min < 0 -> "heure de debut dans le futur (horloge ?)"
            min < 60 -> "$min min"
            else -> "${min / 60} h ${"%02d".format(min % 60)}"
        }
    }

    /** Erreur lisible, ou null si le debut peut partir (meme regle que le serveur). */
    fun validerDebut(code: String?, codes: List<CodeArret>, enCours: ArretEnCours?, description: String?): String? = when {
        enCours != null -> "Un arret est deja en cours : declarer d'abord sa fin"
        code.isNullOrBlank() -> "Choisir le motif de l'arret"
        codes.none { it.code == code } -> "Motif inconnu : actualiser la liste des arrets"
        (description?.trim()?.length ?: 0) > DESCRIPTION_MAX -> "$DESCRIPTION_MAX caracteres au plus"
        else -> null
    }

    fun validerFin(enCours: ArretEnCours?): String? = if (enCours == null) "Aucun arret en cours" else null

    fun encoderValeurs(phase: PhaseArret, code: String?, libelle: String?): String = buildJsonObject {
        put("phase", phase.code)
        code?.let { put("code", it) }
        libelle?.let { put("libelle", it) }
    }.toString()

    data class Valeurs(val phase: PhaseArret, val code: String?, val libelle: String?)

    fun decoderValeurs(type: String, valeurs: String?): Valeurs? {
        val phase = PhaseArret.depuisType(type) ?: return null
        if (valeurs.isNullOrBlank()) return Valeurs(phase, null, null)
        return try {
            val o = json.parseToJsonElement(valeurs) as? JsonObject ?: return Valeurs(phase, null, null)
            Valeurs(phase, (o["code"] as? JsonPrimitive)?.contentOrNull, (o["libelle"] as? JsonPrimitive)?.contentOrNull)
        } catch (e: Exception) {
            Valeurs(phase, null, null)
        }
    }

    /**
     * Parametres de `appareil_declarer_arret` (cle `k` -> `p_k`). La fin envoie le code de l'arret
     * ouvert s'il est connu (le serveur refuse un code different, `code_different`). Position
     * seulement avec son heure ; voyage et chauffeur envoyes comme controle, jamais substitues.
     */
    fun parametres(v: Valeurs, clientId: String, captureLe: String, description: String?, contexte: ContexteSaisie): String =
        buildJsonObject {
            put("client_id", clientId)
            put("capture_le", captureLe)
            put("phase", v.phase.code)
            v.code?.let { put("code", it) }
            description?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
            if (contexte.latitude != null && contexte.longitude != null && contexte.positionCaptureLe != null) {
                put("latitude", contexte.latitude)
                put("longitude", contexte.longitude)
                put("position_capture_le", contexte.positionCaptureLe)
            }
            contexte.tripId?.let { put("trip_id", it) }
            contexte.driverId?.let { put("driver_id", it) }
        }.toString()

    fun resume(type: String, valeurs: String?): String {
        val v = decoderValeurs(type, valeurs) ?: return "Arret illisible"
        val motif = v.libelle ?: v.code ?: "motif non transmis"
        return when (v.phase) {
            PhaseArret.DEBUT -> "Debut d'arret : $motif"
            PhaseArret.FIN -> "Fin d'arret" + (v.libelle?.let { " : $it" } ?: "")
        }
    }
}
