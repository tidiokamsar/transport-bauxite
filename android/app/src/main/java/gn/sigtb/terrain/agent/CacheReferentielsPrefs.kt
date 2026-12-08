package gn.sigtb.terrain.agent

import android.content.Context
import gn.sigtb.terrain.reseau.CodeArret
import gn.sigtb.terrain.reseau.EnginAgent
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/** Copie des engins et codes d'arret lisibles par chaque agent, dans des preferences privees (aucun secret). */
class CacheReferentielsPrefs(context: Context) : CacheReferentiels {
    private val prefs = context.applicationContext.getSharedPreferences("sigtb_engins_agents", Context.MODE_PRIVATE)

    override fun lire(agent: String): Pair<List<EnginAgent>, Long>? {
        val le = prefs.getLong("$agent:le", -1L).takeIf { it > 0 } ?: return null
        val brut = prefs.getString("$agent:engins", null) ?: return null
        val liste = try {
            (Json.parseToJsonElement(brut) as JsonArray).mapNotNull { e ->
                val o = e as? JsonObject ?: return@mapNotNull null
                EnginAgent(o.t("id") ?: return@mapNotNull null, o.t("immatriculation") ?: return@mapNotNull null, o.t("modele"), o.t("statut"))
            }
        } catch (e: Exception) {
            return null
        }
        return liste to le
    }

    override fun ecrire(agent: String, engins: List<EnginAgent>, luLe: Long) {
        val brut = buildJsonArray {
            engins.forEach { e ->
                add(buildJsonObject { put("id", e.id); put("immatriculation", e.immatriculation); put("modele", e.modele); put("statut", e.statut) })
            }
        }
        prefs.edit().putString("$agent:engins", brut.toString()).putLong("$agent:le", luLe).apply()
    }

    override fun lireCodes(agent: String): Pair<List<CodeArret>, Long>? {
        val le = prefs.getLong("$agent:codes_le", -1L).takeIf { it > 0 } ?: return null
        val brut = prefs.getString("$agent:codes", null) ?: return null
        val liste = try {
            (Json.parseToJsonElement(brut) as JsonArray).mapNotNull { e ->
                val o = e as? JsonObject ?: return@mapNotNull null
                CodeArret(o.t("code") ?: return@mapNotNull null, o.t("libelle") ?: return@mapNotNull null, o.t("classe"))
            }
        } catch (e: Exception) {
            return null
        }
        return liste to le
    }

    override fun ecrireCodes(agent: String, codes: List<CodeArret>, luLe: Long) {
        val brut = buildJsonArray { codes.forEach { c -> add(buildJsonObject { put("code", c.code); put("libelle", c.libelle); put("classe", c.classe) }) } }
        prefs.edit().putString("$agent:codes", brut.toString()).putLong("$agent:codes_le", luLe).apply()
    }

    private fun JsonObject.t(cle: String): String? = (this[cle] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
}
