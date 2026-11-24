package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/** Position d'un pneu du plan d'essieux du modele du camion (D-091, lue du serveur). */
@Serializable
data class PositionPneu(
    val code: String,
    val libelle: String,
    val essieu: Int? = null,
    val cote: String? = null,
    val rang: String? = null,
    val secours: Boolean = false,
)

/** `positions_pneus` de `appareil_listes_terrain` (D-234). */
@Serializable
data class PositionsPneus(
    val configuration: String? = null,
    val positions: List<PositionPneu> = emptyList(),
    val note: String? = null,
)

/**
 * Messages courts du chauffeur (D-234, `appareil_envoyer_message_court`, porte seulement) : un
 * appui sur un message du catalogue = un evenement d'information mis en file. Le libelle est
 * conserve localement pour l'affichage ; le serveur fige le sien a la reception.
 */
object MessagesCourts {

    const val TYPE = "message_chauffeur"
    const val FONCTION = "appareil_envoyer_message_court"
    const val LIBELLE = "Message au bureau"

    private val json = Json { ignoreUnknownKeys = true }

    fun encoderValeurs(m: Choix): String = buildJsonObject { put("code", m.code); put("libelle", m.libelle) }.toString()

    fun decoder(valeurs: String?): Choix? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            val o = json.parseToJsonElement(valeurs) as? JsonObject ?: return null
            val code = (o["code"] as? JsonPrimitive)?.contentOrNull ?: return null
            Choix(code, (o["libelle"] as? JsonPrimitive)?.contentOrNull ?: code)
        } catch (e: Exception) {
            null
        }
    }

    /** Parametres (cle `k` -> `p_k`) : code, heure ; voyage et chauffeur envoyes comme controle. */
    fun parametres(code: String, clientId: String, captureLe: String, tripId: String?, driverId: String?): String = buildJsonObject {
        put("client_id", clientId)
        put("capture_le", captureLe)
        put("code", code)
        tripId?.let { put("trip_id", it) }
        driverId?.let { put("driver_id", it) }
    }.toString()

    fun resume(valeurs: String?): String = decoder(valeurs)?.let { "Message : ${it.libelle}" } ?: "Message illisible"
}

/**
 * Probleme de pneu avec position (D-234). Avec une position, la declaration part par
 * `appareil_declarer_probleme_pneu` ; sans position, par `declarer_evenement_terrain` comme
 * avant (appel toujours accepte). Camion sans plan d'essieux : position libre, non verifiee.
 */
object PneusPosition {

    const val FONCTION = "appareil_declarer_probleme_pneu"
    const val POSITION_MAX = 40

    private val ESPACES = Regex("""\s+""")

    private val json = Json { ignoreUnknownKeys = true }

    /** Normalisation du serveur (`normaliser_position_pneu`) : bords retires, espaces reduits, majuscules. */
    fun normaliser(position: String?): String? = position?.trim()?.replace(ESPACES, " ")?.uppercase()?.takeIf { it.isNotEmpty() }

    /** Erreur lisible, ou null. Avec un plan, la position doit en faire partie. */
    fun valider(position: String?, plan: PositionsPneus?): String? {
        val p = normaliser(position) ?: return null
        return when {
            p.length > POSITION_MAX -> "Position de $POSITION_MAX caracteres au plus"
            plan != null && plan.positions.isNotEmpty() && plan.positions.none { normaliser(it.code) == p } ->
                "Position absente du plan d'essieux du camion"
            else -> null
        }
    }

    /** Ligne d'un essieu, cote gauche puis droit, exterieur avant interieur ; roues de secours a part. */
    data class Essieu(val numero: Int?, val gauche: List<PositionPneu>, val droite: List<PositionPneu>, val autres: List<PositionPneu>)

    private fun ordreRang(r: String?): Int = when (r) { "exterieure" -> 0; "simple" -> 1; "interieure" -> 2; else -> 3 }

    /** Schema simple par essieu ; null si le plan ne porte pas d'essieu (affichage en liste). */
    fun schema(plan: PositionsPneus?): List<Essieu>? {
        val pos = plan?.positions?.filter { !it.secours }.orEmpty()
        if (pos.isEmpty() || pos.any { it.essieu == null }) return null
        return pos.groupBy { it.essieu }.toSortedMap(compareBy { it ?: Int.MAX_VALUE }).map { (n, l) ->
            Essieu(
                n,
                l.filter { it.cote == "gauche" }.sortedBy { ordreRang(it.rang) },
                l.filter { it.cote == "droite" }.sortedBy { ordreRang(it.rang) }.reversed(),
                l.filter { it.cote != "gauche" && it.cote != "droite" },
            )
        }
    }

    fun secours(plan: PositionsPneus?): List<PositionPneu> = plan?.positions?.filter { it.secours }.orEmpty()

    fun encoderValeurs(position: String?): String? = normaliser(position)?.let { p -> buildJsonObject { put("position", p) }.toString() }

    fun positionDe(valeurs: String?): String? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            ((json.parseToJsonElement(valeurs) as? JsonObject)?.get("position") as? JsonPrimitive)?.contentOrNull
        } catch (e: Exception) {
            null
        }
    }

    /** Parametres de `appareil_declarer_probleme_pneu` (cle `k` -> `p_k`). */
    fun parametres(position: String, clientId: String, captureLe: String, description: String?, contexte: ContexteSaisie): String =
        buildJsonObject {
            put("client_id", clientId)
            put("capture_le", captureLe)
            put("position", position)
            description?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
            if (contexte.latitude != null && contexte.longitude != null && contexte.positionCaptureLe != null) {
                put("latitude", contexte.latitude)
                put("longitude", contexte.longitude)
                put("position_capture_le", contexte.positionCaptureLe)
            }
            contexte.tripId?.let { put("trip_id", it) }
            contexte.driverId?.let { put("driver_id", it) }
        }.toString()
}

/**
 * Refus du serveur rendus lisibles pour le chauffeur. Le motif d'origine reste conserve ; seul
 * l'affichage est traduit, d'apres le prefixe du message (`code : texte`).
 */
object MotifsServeur {

    private val TRADUCTIONS = mapOf(
        "arret_deja_ouvert" to "Un arret est deja en cours sur ce camion : declarer d'abord sa fin",
        "aucun_arret_ouvert" to "Aucun arret en cours sur ce camion (deja termine ?)",
        "code_inconnu" to "Motif d'arret inconnu ou desactive : actualiser la liste des arrets",
        "code_different" to "La fin ne correspond pas a l'arret en cours",
        "ordre_arret" to "Fin anterieure au debut de l'arret : verifier l'heure de la tablette",
        "service_non_ouvert" to "Aucun service chauffeur ouvert a cette heure sur la tablette",
        "appareil_non_associe" to "Tablette sans camion a cette heure : voir le chef de parc",
        "message_inconnu" to "Message inconnu ou desactive : actualiser les listes",
        "position_inconnue" to "Position du pneu absente du plan d'essieux du camion",
    )

    fun lisible(motif: String?): String? {
        if (motif.isNullOrBlank()) return motif
        val code = motif.substringBefore(' ').substringBefore(':').trim()
        return TRADUCTIONS[code]?.let { "$it ($code)" } ?: motif
    }
}
