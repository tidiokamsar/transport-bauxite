package gn.sigtb.terrain.reseau

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement

/** Session GoTrue d'un agent. */
data class SessionServeur(val acces: String, val renouvellement: String, val utilisateur: String)

data class ProfilAgent(val id: String, val nom: String?, val role: String?, val siteId: String?, val actif: Boolean)

data class EnginAgent(val id: String, val immatriculation: String, val modele: String?, val statut: String?)

/** Code d'arret declarable par un compte (codes_temps actifs, saisie chauffeur ou bureau). */
data class CodeArret(val code: String, val libelle: String, val classe: String?)

/**
 * Appels de l'application des agents (R6, D-283), authentifies par le jeton du compte de
 * l'agent (GoTrue), jamais par le jeton de la tablette. Chaque ecriture passe par
 * `synchroniser_saisies_mobile` (porte D-103, mode compte).
 */
interface ApiAgent {
    suspend fun connecter(email: String, motDePasse: String): ResultatApi<SessionServeur>
    suspend fun renouveler(renouvellement: String): ResultatApi<SessionServeur>
    suspend fun profil(jeton: String, id: String): ResultatApi<ProfilAgent>
    suspend fun modulesEcriture(jeton: String): ResultatApi<List<String>>
    suspend fun modulesLecture(jeton: String): ResultatApi<List<String>>
    suspend fun engins(jeton: String): ResultatApi<List<EnginAgent>>
    suspend fun codesArret(jeton: String): ResultatApi<List<CodeArret>>
    suspend fun synchroniser(jeton: String, operations: JsonArray): ResultatApi<JsonElement>
}

object CodesAgent {
    /** GoTrue : identifiants refuses ou jeton de renouvellement invalide, revoque ou deja utilise. */
    val AUTH_REFUSEE = setOf("invalid_credentials", "invalid_grant", "refresh_token_not_found", "refresh_token_already_used", "session_not_found", "user_banned")
}
