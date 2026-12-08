package gn.sigtb.terrain.coeur.agent

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull

/**
 * Statuts d'une saisie d'agent dans l'historique (R6, D-283, conception section 4). Le code est
 * celui garde en base locale (`saisies_agent.statut`).
 *
 * VALIDE suppose la lecture de la decision du responsable sur le serveur : elle n'est pas faite
 * par cette version, le statut n'est donc jamais attribue localement (jamais affiche sans preuve).
 */
enum class StatutHistorique(val code: String, val libelle: String, val enFile: Boolean) {
    LOCAL("local", "Brouillon sur la tablette", false),
    EN_ATTENTE("en_attente", "En attente d'envoi", true),
    TRANSMIS("transmis", "Transmis, accuse non recu", true),
    RECU("recu", "Recu par SIGTB", false),
    A_QUALIFIER("a_qualifier", "A qualifier par le bureau", false),
    VALIDE("valide", "Valide", false),
    REJETE("rejete", "Rejete", false),
    A_CORRIGER("a_corriger", "A corriger", false),

    /** Definitivement illisible sur cette tablette (cle perdue, ligne alteree) : gardee, jamais envoyee, a ressaisir. */
    ILLISIBLE("illisible", "Illisible sur cette tablette, a ressaisir", false),
    ;

    companion object {
        fun depuisCode(code: String?): StatutHistorique? = entries.firstOrNull { it.code == code }

        /** Statuts que l'envoi reprend (un TRANSMIS sans accuse est renvoye : la porte est idempotente). */
        val EN_FILE: List<String> = entries.filter { it.enFile }.map { it.code }
    }
}

/** Issue d'une operation apres l'accuse de `synchroniser_saisies_mobile`. */
enum class IssueEnvoi(val statut: StatutHistorique?) {
    RECU(StatutHistorique.RECU),
    A_QUALIFIER(StatutHistorique.A_QUALIFIER),
    A_CORRIGER(StatutHistorique.A_CORRIGER),
    REJETE(StatutHistorique.REJETE),

    /** Erreur passagere : la saisie reste en file (statut EN_ATTENTE). */
    A_RENVOYER(StatutHistorique.EN_ATTENTE),
}

data class AccuseAgent(
    val clientId: String?,
    val issue: IssueEnvoi,
    val code: String?,
    val motif: String?,
    /** Identifiant de l'objet cree (resultat.id), aussi renvoye pour un `deja_recu`. */
    val objetId: String?,
)

/**
 * Lecture des accuses de la porte en mode compte (meme regle que `interpreterAccuse` de la PWA,
 * `src/lib/accusesSync.ts`) : `deja_recu` vaut le statut d'origine ; un refus est definitif
 * (REJETE) quand l'operation elle-meme est mal formee ou interdite, sinon a corriger.
 */
object AccusesAgent {
    val CODES_SANS_CORRECTION = setOf("operation_invalide", "operation_interdite", "client_id_conflit", "correction_invalide")

    fun lire(e: JsonElement?): List<AccuseAgent>? {
        val tableau = e as? JsonArray ?: return null
        return tableau.map { (it as? JsonObject)?.let(::interpreter) ?: return null }
    }

    fun interpreter(o: JsonObject): AccuseAgent {
        val accuse = o.texte("accuse")
        val effectif = if (accuse == "deja_recu") o.texte("statut_origine") else (accuse ?: o.texte("statut"))
        val resultat = o["resultat"] as? JsonObject
        // Un accuse deja_recu ne porte pas le code du refus d'origine : il est dans resultat.
        val code = o.texte("code") ?: resultat?.texte("code")
        val motif = o.texte("motif") ?: resultat?.texte("message")
        val objet = resultat?.texte("id") ?: resultat?.texte("valeur")
        val issue = when {
            effectif == "accepte" || effectif == "ok" -> IssueEnvoi.RECU
            (o["reessayable"] as? JsonPrimitive)?.booleanOrNull == true -> IssueEnvoi.A_RENVOYER
            effectif == "a_arbitrer" -> IssueEnvoi.A_QUALIFIER
            code != null && code in CODES_SANS_CORRECTION -> IssueEnvoi.REJETE
            else -> IssueEnvoi.A_CORRIGER
        }
        return AccuseAgent(o.texte("client_id"), issue, code, motif, if (issue == IssueEnvoi.RECU) objet else null)
    }

    private fun JsonObject.texte(cle: String): String? = (this[cle] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
}
