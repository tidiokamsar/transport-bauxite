package gn.sigtb.terrain.coeur.agent

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.util.Base64

/** Sujet (identifiant du compte) et echeance (secondes epoch) d'un jeton d'acces. */
data class Revendications(val sujet: String, val expireS: Long?)

/**
 * Lecture des revendications d'un jeton d'acces GoTrue (R6, D-283). La signature n'est pas
 * verifiee ici : c'est le serveur qui la verifie a chaque appel. L'application n'en tire que
 * l'auteur (pour la regle d'envoi) et l'echeance (pour renouveler a temps). L'horloge de la
 * tablette n'est qu'indicative : un refus 401 du serveur declenche aussi un renouvellement.
 */
object JetonAcces {
    private val MOTIF_UUID = Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    fun lire(jeton: String?): Revendications? {
        val parties = jeton?.trim()?.split('.') ?: return null
        if (parties.size != 3 || parties[1].isEmpty()) return null
        return try {
            val brut = String(Base64.getUrlDecoder().decode(parties[1]), Charsets.UTF_8)
            val o = Json.parseToJsonElement(brut).jsonObject
            val sub = o["sub"]?.jsonPrimitive?.contentOrNull?.takeIf { MOTIF_UUID.matches(it) } ?: return null
            Revendications(sub.lowercase(), o["exp"]?.jsonPrimitive?.longOrNull)
        } catch (e: Exception) {
            null
        }
    }

    /** Vrai si le jeton expire dans moins de `margeS` secondes (ou si son echeance est inconnue). */
    fun aRenouveler(r: Revendications, maintenantMs: Long, margeS: Long = 60): Boolean =
        r.expireS == null || r.expireS * 1000 - margeS * 1000 <= maintenantMs

    /** Vrai si `jeton` est un jeton du compte `auteur` (invariant d'auteur, D-283). */
    fun estDe(jeton: String?, auteur: String): Boolean = lire(jeton)?.sujet == auteur.trim().lowercase()
}
