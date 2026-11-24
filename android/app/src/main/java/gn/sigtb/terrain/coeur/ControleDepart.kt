package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/** Point de controle avant depart applicable au type du camion (lu du serveur, jamais invente). */
@Serializable
data class PointControle(
    val id: String,
    val libelle: String,
    val categorie: String? = null,
    val bloquant: Boolean = false,
    val ordre: Int? = null,
)

/** Dernier controle du jour connu du serveur (`dernier_controle_du_jour`, D-217). */
@Serializable
data class DernierControle(
    val id: String? = null,
    val effectueLeMs: Long? = null,
    val resultat: String? = null,
    val source: String? = null,
)

/**
 * Lecture `appareil_points_controle_depart` (en ligne) : points, exigence au depart et dernier
 * controle du jour, avec l'heure du serveur et l'heure de reception (affichees, CDC 15).
 */
@Serializable
data class LecturePointsControle(
    val serveurLeMs: Long?,
    val recueLeMs: Long,
    val vehiculeType: String? = null,
    val exige: Boolean = false,
    val points: List<PointControle> = emptyList(),
    val dernierDuJour: DernierControle? = null,
    /** Defauts ouverts du camion (D-232) ; null : serveur anterieur. */
    val defautsOuverts: List<DefautOuvert>? = null,
)

/** Reponse du chauffeur a un point (codes de `controles_depart_points.resultat`). */
enum class ResultatPoint(val code: String, val libelle: String) {
    CONFORME("conforme", "Conforme"),
    NON_CONFORME("non_conforme", "Non conforme"),
    SANS_OBJET("sans_objet", "Sans objet");

    companion object {
        fun depuisCode(code: String?): ResultatPoint? = entries.firstOrNull { it.code == code }
    }
}

data class ReponsePoint(val point: String, val resultat: ResultatPoint, val observation: String? = null)

/** Controle du jour tel que la tablette le connait (serveur ou file locale). */
data class ControleDuJour(val heureMs: Long?, val resultat: String?, val origine: String, val statutLocal: String? = null)

/**
 * Controle avant depart saisi sur la tablette (D-217, contrat 7.3). Le serveur calcule le
 * resultat (regle D-054 commune au bureau) ; la tablette verifie seulement ce que le serveur
 * refuserait (point sans reponse, non conforme sans observation, compteur invalide).
 */
object ControleDepart {

    const val TYPE = "controle_depart"
    const val FONCTION = "appareil_enregistrer_controle_depart"
    const val LIBELLE = "Controle avant depart"
    const val OBSERVATION_MAX = 1000
    const val NOTE_MAX = 2000

    private val json = Json { ignoreUnknownKeys = true }

    /** Points a afficher : lecture en ligne la plus recente, sinon copie hors ligne des listes. */
    fun points(lecture: LecturePointsControle?, listes: ListesTerrain?): List<PointControle> {
        val l = lecture?.points
        val c = listes?.pointsControleDepart
        val pts = when {
            lecture != null && (listes == null || lecture.recueLeMs >= listes.recueLeMs) -> l
            c != null -> c
            else -> l
        }.orEmpty()
        return pts.sortedWith(compareBy<PointControle> { it.ordre ?: Int.MAX_VALUE }.thenBy { it.libelle })
    }

    /** Exigence au depart (parametre `controle_depart_exige`) de la source la plus recente. */
    fun exige(lecture: LecturePointsControle?, listes: ListesTerrain?): Boolean = when {
        lecture != null && (listes == null || lecture.recueLeMs >= listes.recueLeMs) -> lecture.exige
        listes != null -> listes.controleDepartExige
        else -> false
    }

    /** Observation obligatoire pour un point non conforme (D-054). */
    fun observationObligatoire(r: ResultatPoint?): Boolean = r == ResultatPoint.NON_CONFORME

    /**
     * Erreur lisible, ou null si le controle peut partir. Chaque point applicable doit avoir une
     * reponse ; un non conforme exige une observation ; compteur facultatif, fini et positif.
     */
    fun valider(points: List<PointControle>, reponses: Map<String, ReponsePoint>, compteurKm: String?, note: String?): String? {
        if (points.isEmpty()) return "Aucun point de controle parametre pour ce camion"
        val manquants = points.filter { reponses[it.id] == null }
        if (manquants.isNotEmpty()) return "Repondre a chaque point (${manquants.size} sans reponse)"
        points.forEach { p ->
            val r = reponses.getValue(p.id)
            val obs = r.observation?.trim().orEmpty()
            if (observationObligatoire(r.resultat) && obs.isEmpty()) return "Observation obligatoire : « ${p.libelle} » non conforme"
            if (obs.length > OBSERVATION_MAX) return "Observation de $OBSERVATION_MAX caracteres au plus : « ${p.libelle} »"
        }
        compteurKm?.trim()?.takeIf { it.isNotEmpty() }?.let { c ->
            val v = c.replace(',', '.').toDoubleOrNull()
            if (v == null || !v.isFinite() || v < 0) return "Compteur : nombre positif ou nul"
        }
        if ((note?.trim()?.length ?: 0) > NOTE_MAX) return "Note de $NOTE_MAX caracteres au plus"
        return null
    }

    fun compteur(compteurKm: String?): Double? = compteurKm?.trim()?.replace(',', '.')?.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }

    /** Valeurs conservees dans la file locale : reponses et compteur (la note va dans l'observation). */
    fun encoderValeurs(reponses: List<ReponsePoint>, compteurKm: Double?): String = buildJsonObject {
        putJsonArray("points") {
            reponses.forEach { r ->
                addJsonObject {
                    put("point", r.point)
                    put("resultat", r.resultat.code)
                    r.observation?.trim()?.takeIf { it.isNotEmpty() }?.let { put("observation", it) }
                }
            }
        }
        compteurKm?.let { put("compteur_km", it) }
    }.toString()

    data class Valeurs(val reponses: List<ReponsePoint>, val compteurKm: Double?)

    fun decoderValeurs(valeurs: String?): Valeurs? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            val o = json.parseToJsonElement(valeurs) as? JsonObject ?: return null
            val pts = (o["points"] as? JsonArray).orEmpty().mapNotNull { e ->
                val p = e as? JsonObject ?: return@mapNotNull null
                val id = (p["point"] as? JsonPrimitive)?.contentOrNull ?: return@mapNotNull null
                val r = ResultatPoint.depuisCode((p["resultat"] as? JsonPrimitive)?.contentOrNull) ?: return@mapNotNull null
                ReponsePoint(id, r, (p["observation"] as? JsonPrimitive)?.contentOrNull)
            }
            if (pts.isEmpty()) null else Valeurs(pts, (o["compteur_km"] as? JsonPrimitive)?.doubleOrNull)
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Parametres de `appareil_enregistrer_controle_depart` (contrat 7.3) ; la porte ajoute `p_`.
     * Camion, chauffeur et voyage sont fixes par le serveur : jamais envoyes.
     */
    fun parametres(clientId: String, captureLe: String, reponses: List<ReponsePoint>, compteurKm: Double?, note: String?): String =
        buildJsonObject {
            put("client_id", clientId)
            put("capture_le", captureLe)
            putJsonArray("points") {
                reponses.forEach { r ->
                    addJsonObject {
                        put("point", r.point)
                        put("resultat", r.resultat.code)
                        r.observation?.trim()?.takeIf { it.isNotEmpty() }?.let { put("observation", it) }
                    }
                }
            }
            compteurKm?.let { put("compteur_km", it) }
            note?.trim()?.takeIf { it.isNotEmpty() }?.let { put("note", it) }
        }.toString()

    private fun memeJour(a: Long, b: Long, zone: ZoneId): Boolean =
        LocalDate.ofInstant(Instant.ofEpochMilli(a), zone) == LocalDate.ofInstant(Instant.ofEpochMilli(b), zone)

    /** Statuts locaux qui ne comptent pas comme un controle fait (refuse ou remplace). */
    private val ECARTES = setOf(StatutDeclaration.A_ARBITRER, StatutDeclaration.ERREUR_DEFINITIVE, StatutDeclaration.REMPLACEE)

    /**
     * Dernier controle du jour : le plus recent entre celui du serveur (lecture du jour meme) et
     * ceux de la file locale du jour (non refuses). Null si aucun.
     */
    fun dernierDuJour(
        serveur: DernierControle?, lectureRecueLeMs: Long?, locaux: List<ControleDuJour>, maintenantMs: Long,
        zone: ZoneId = ZoneId.systemDefault(),
    ): ControleDuJour? {
        val s = serveur?.takeIf { d ->
            val quand = d.effectueLeMs ?: lectureRecueLeMs
            quand != null && memeJour(quand, maintenantMs, zone)
        }?.let { ControleDuJour(it.effectueLeMs, it.resultat, if (it.source == "bureau") "bureau" else "serveur") }
        val l = locaux.filter { it.heureMs != null && memeJour(it.heureMs, maintenantMs, zone) && it.statutLocal !in ECARTES }
        return (listOfNotNull(s) + l).maxByOrNull { it.heureMs ?: Long.MIN_VALUE }
    }

    /**
     * Le bouton est mis en avant quand le depart exige un controle du jour et qu'aucun controle
     * du jour n'est connu, ou que le dernier est non conforme (depart refuse par le serveur).
     */
    fun aMettreEnAvant(exige: Boolean, dernier: ControleDuJour?): Boolean =
        exige && (dernier == null || dernier.resultat == ResultatPoint.NON_CONFORME.code)

    fun libelleResultat(code: String?): String = when (code) {
        "conforme" -> "Conforme"
        "reserves" -> "Avec reserves"
        "non_conforme" -> "Non conforme : depart a revoir avec le chef de parc"
        null -> "Resultat calcule par le serveur a la reception"
        else -> code
    }

    fun resume(valeurs: String?): String {
        val v = decoderValeurs(valeurs) ?: return "Controle illisible"
        val nc = v.reponses.count { it.resultat == ResultatPoint.NON_CONFORME }
        return "${v.reponses.size} point(s), $nc non conforme(s)" + (v.compteurKm?.let { " ; compteur ${it.toLong()} km" } ?: "")
    }
}
