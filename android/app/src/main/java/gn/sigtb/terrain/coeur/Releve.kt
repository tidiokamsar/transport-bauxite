package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray

/** Defaut ouvert du camion (D-232) : lu du serveur, jamais ecrit par la tablette. */
@Serializable
data class DefautOuvert(
    val id: String,
    val libelle: String,
    val bloquant: Boolean = false,
    val observation: String? = null,
    val constateLeMs: Long? = null,
    val derniereObservation: String? = null,
    val dernierConstatLeMs: Long? = null,
    val nbConstats: Int? = null,
)

/** Derniere releve de passation du camion (declarative, chauffeur precedent). */
@Serializable
data class ReleveServeur(
    val id: String? = null,
    val captureLeMs: Long? = null,
    val chauffeurNom: String? = null,
    val compteur: Double? = null,
    val uniteCompteur: String? = null,
    val niveauCarburant: String? = null,
    val defautsConstates: List<String> = emptyList(),
    val remarque: String? = null,
    val incoherences: List<String> = emptyList(),
)

/** Lecture `appareil_derniere_releve` (D-232), avec l'heure du serveur et l'heure de reception. */
@Serializable
data class LectureReleve(
    val serveurLeMs: Long?,
    val recueLeMs: Long,
    val derniere: ReleveServeur? = null,
    val defautsOuverts: List<DefautOuvert> = emptyList(),
)

/** Defauts ouverts avec leur heure de lecture (source la plus recente). */
data class DefautsLus(val defauts: List<DefautOuvert>, val recueLeMs: Long)

/** Niveaux de carburant estimes (contrainte `releves_camion.niveau_carburant`) : jamais des litres. */
enum class NiveauCarburant(val code: String, val libelle: String) {
    RESERVE("reserve", "Reserve"),
    QUART("quart", "1/4"),
    MOITIE("moitie", "1/2"),
    TROIS_QUARTS("trois_quarts", "3/4"),
    PLEIN("plein", "Plein");

    companion object {
        fun depuisCode(code: String?): NiveauCarburant? = entries.firstOrNull { it.code == code }
    }
}

/** Unite du compteur de la releve (contrainte `releves_camion.compteur_unite`). */
enum class UniteReleve(val code: String, val libelle: String) {
    KM("km", "Kilometres"),
    HEURE("heure", "Heures moteur");

    companion object {
        fun depuisCode(code: String?): UniteReleve? = entries.firstOrNull { it.code == code }
    }
}

/**
 * Fiche de releve de fin de service (D-232, `appareil_declarer_releve`, porte seulement) :
 * compteur et unite obligatoires, niveau de carburant estime, defauts ouverts constates, remarque.
 * Declarative : n'alimente ni la facturation ni le carburant.
 */
object Releve {

    const val TYPE = "releve_camion"
    const val FONCTION = "appareil_declarer_releve"
    const val LIBELLE = "Releve de fin de service"
    const val REMARQUE_MAX = 2000
    const val DEFAUTS_MAX = 100

    private val json = Json { ignoreUnknownKeys = true }

    /** Niveaux proposes : libelles du serveur s'il les a envoyes, sinon ceux de la contrainte. */
    fun niveaux(listes: ListesTerrain?): List<Choix> =
        listes?.niveauxCarburant?.takeIf { it.isNotEmpty() } ?: NiveauCarburant.entries.map { Choix(it.code, it.libelle) }

    fun compteur(texte: String?): Double? = texte?.trim()?.replace(',', '.')?.toDoubleOrNull()?.takeIf { it.isFinite() && it >= 0 }

    /** Erreur lisible, ou null si la releve peut partir (memes regles que le serveur). */
    fun valider(compteurTexte: String?, unite: String?, niveau: String?, defauts: Collection<String>, remarque: String?): String? = when {
        compteurTexte.isNullOrBlank() -> "Saisir le compteur"
        compteur(compteurTexte) == null -> "Compteur : nombre positif ou nul"
        UniteReleve.depuisCode(unite) == null -> "Choisir l'unite du compteur (km ou heures)"
        niveau != null && NiveauCarburant.depuisCode(niveau) == null -> "Niveau de carburant inconnu"
        defauts.toSet().size > DEFAUTS_MAX -> "$DEFAUTS_MAX defauts au plus"
        (remarque?.trim()?.length ?: 0) > REMARQUE_MAX -> "Remarque de $REMARQUE_MAX caracteres au plus"
        else -> null
    }

    data class Valeurs(val compteur: Double, val unite: String, val niveau: String?, val defauts: List<String>)

    fun encoderValeurs(v: Valeurs): String = buildJsonObject {
        put("compteur", v.compteur)
        put("unite_compteur", v.unite)
        v.niveau?.let { put("niveau_carburant", it) }
        putJsonArray("defauts_constates") { v.defauts.distinct().forEach { add(JsonPrimitive(it)) } }
    }.toString()

    fun decoderValeurs(valeurs: String?): Valeurs? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            val o = json.parseToJsonElement(valeurs) as? JsonObject ?: return null
            val c = (o["compteur"] as? JsonPrimitive)?.doubleOrNull ?: return null
            val u = (o["unite_compteur"] as? JsonPrimitive)?.contentOrNull ?: return null
            Valeurs(c, u, (o["niveau_carburant"] as? JsonPrimitive)?.contentOrNull,
                (o["defauts_constates"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull })
        } catch (e: Exception) {
            null
        }
    }

    /** Parametres de `appareil_declarer_releve` (cle `k` -> `p_k`) ; camion et chauffeur fixes par le serveur. */
    fun parametres(v: Valeurs, clientId: String, captureLe: String, remarque: String?): String = buildJsonObject {
        put("client_id", clientId)
        put("capture_le", captureLe)
        put("compteur", v.compteur)
        put("unite_compteur", v.unite)
        v.niveau?.let { put("niveau_carburant", it) }
        if (v.defauts.isNotEmpty()) putJsonArray("defauts_constates") { v.defauts.distinct().forEach { add(JsonPrimitive(it)) } }
        remarque?.trim()?.takeIf { it.isNotEmpty() }?.let { put("remarque", it) }
    }.toString()

    fun libelleCompteur(valeur: Double?, unite: String?): String {
        if (valeur == null) return Mission.NON_RENSEIGNE
        val v = if (valeur % 1.0 == 0.0) valeur.toLong().toString() else valeur.toString()
        return "$v " + when (unite) { "heure" -> "h"; null -> ""; else -> unite }
    }

    fun libelleNiveau(code: String?): String =
        NiveauCarburant.depuisCode(code)?.let { "${it.libelle} (estimation du chauffeur)" } ?: Mission.NON_RENSEIGNE

    fun resume(valeurs: String?): String {
        val v = decoderValeurs(valeurs) ?: return "Releve illisible"
        return "Compteur ${libelleCompteur(v.compteur, v.unite)}" +
            (v.niveau?.let { " ; carburant ${libelleNiveau(it)}" } ?: "") +
            (if (v.defauts.isNotEmpty()) " ; ${v.defauts.size} defaut(s) constate(s)" else "")
    }

    /**
     * Defauts ouverts de la source la plus recente parmi la lecture du controle, la copie des listes
     * et la lecture de la releve. Null : aucune source ne les a fournis (serveur anterieur).
     */
    fun defautsOuverts(controle: LecturePointsControle?, listes: ListesTerrain?, releve: LectureReleve?): DefautsLus? =
        listOfNotNull(
            controle?.defautsOuverts?.let { DefautsLus(it, controle.recueLeMs) },
            listes?.defautsOuverts?.let { DefautsLus(it, listes.recueLeMs) },
            releve?.let { DefautsLus(it.defautsOuverts, it.recueLeMs) },
        ).maxByOrNull { it.recueLeMs }

    /** Derniere releve la plus recente entre la lecture en ligne et la copie des listes. */
    fun derniere(releve: LectureReleve?, listes: ListesTerrain?): Pair<ReleveServeur?, Long>? = listOfNotNull(
        releve?.let { it.derniere to it.recueLeMs },
        listes?.takeIf { it.derniereReleveFournie }?.let { it.derniereReleve to it.recueLeMs },
    ).maxByOrNull { it.second }
}
