package gn.sigtb.terrain.reseau

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit

/**
 * Client HTTP de l'application des agents. La cle anon publique va en `apikey` ; le porteur
 * (`Authorization`) est le jeton du compte de l'agent. `X-SIGTB-Plateforme: android` et
 * `X-SIGTB-App-Version` sont lus par la porte (version minimale par plateforme).
 */
class ApiAgentHttp(
    private val baseUrl: String,
    private val cleAnon: String,
    private val versionApp: String,
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(20, TimeUnit.SECONDS)
        .readTimeout(40, TimeUnit.SECONDS)
        .writeTimeout(40, TimeUnit.SECONDS)
        .build(),
) : ApiAgent {
    private val json = AnalyseReponses.json
    private val typeJson = "application/json; charset=utf-8".toMediaType()

    override suspend fun connecter(email: String, motDePasse: String): ResultatApi<SessionServeur> =
        jeton("password", buildJsonObject { put("email", email.trim()); put("password", motDePasse) })

    override suspend fun renouveler(renouvellement: String): ResultatApi<SessionServeur> =
        jeton("refresh_token", buildJsonObject { put("refresh_token", renouvellement) })

    override suspend fun profil(jeton: String, id: String): ResultatApi<ProfilAgent> {
        val url = adresse("/rest/v1/profiles")?.newBuilder()
            ?.addQueryParameter("select", "id,full_name,role,site_id,status")
            ?.addQueryParameter("id", "eq.$id")?.build() ?: return adresseInvalide()
        return appel(Request.Builder().url(url).get().entetes(jeton).build()) { e ->
            val o = (e as? JsonArray)?.firstOrNull() as? JsonObject ?: return@appel null
            ProfilAgent(o.texte("id") ?: return@appel null, o.texte("full_name"), o.texte("role"), o.texte("site_id"), o.texte("status") == "active")
        }
    }

    override suspend fun modulesEcriture(jeton: String) = rpcListe(jeton, "mes_modules_ecriture")

    override suspend fun modulesLecture(jeton: String) = rpcListe(jeton, "mes_modules_lecture")

    override suspend fun engins(jeton: String): ResultatApi<List<EnginAgent>> {
        val url = adresse("/rest/v1/vehicles")?.newBuilder()
            ?.addQueryParameter("select", "id,registration,brand_model,status")
            ?.addQueryParameter("order", "registration")?.build() ?: return adresseInvalide()
        return appel(Request.Builder().url(url).get().entetes(jeton).build()) { e ->
            (e as? JsonArray)?.mapNotNull { l ->
                val o = l as? JsonObject ?: return@mapNotNull null
                EnginAgent(o.texte("id") ?: return@mapNotNull null, o.texte("registration") ?: return@mapNotNull null, o.texte("brand_model"), o.texte("status"))
            }
        }
    }

    override suspend fun codesArret(jeton: String): ResultatApi<List<CodeArret>> {
        val url = adresse("/rest/v1/codes_temps")?.newBuilder()
            ?.addQueryParameter("select", "code,libelle,classe")
            ?.addQueryParameter("actif", "is.true")
            ?.addQueryParameter("saisie", "in.(chauffeur,bureau)")
            ?.addQueryParameter("order", "ordre")?.build() ?: return adresseInvalide()
        return appel(Request.Builder().url(url).get().entetes(jeton).build()) { e ->
            (e as? JsonArray)?.mapNotNull { l ->
                val o = l as? JsonObject ?: return@mapNotNull null
                CodeArret(o.texte("code") ?: return@mapNotNull null, o.texte("libelle") ?: return@mapNotNull null, o.texte("classe"))
            }
        }
    }

    override suspend fun synchroniser(jeton: String, operations: JsonArray): ResultatApi<JsonElement> {
        val url = adresse("/rest/v1/rpc/synchroniser_saisies_mobile") ?: return adresseInvalide()
        val corps = buildJsonObject { put("p_operations", operations) }
        return appel(Request.Builder().url(url).post(corps.toString().toRequestBody(typeJson)).entetes(jeton).build()) { it }
    }

    // ---------------------------------------------------------------- outillage

    private suspend fun rpcListe(jeton: String, fonction: String): ResultatApi<List<String>> {
        val url = adresse("/rest/v1/rpc/$fonction") ?: return adresseInvalide()
        return appel(Request.Builder().url(url).post("{}".toRequestBody(typeJson)).entetes(jeton).build()) { e ->
            (e as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
        }
    }

    private suspend fun jeton(type: String, corps: JsonObject): ResultatApi<SessionServeur> {
        val url = adresse("/auth/v1/token")?.newBuilder()?.addQueryParameter("grant_type", type)?.build() ?: return adresseInvalide()
        val req = Request.Builder().url(url).header("apikey", cleAnon).header("Accept", "application/json")
            .post(corps.toString().toRequestBody(typeJson)).build()
        return appel(req, auth = true) { e ->
            val o = e as? JsonObject ?: return@appel null
            val user = o["user"] as? JsonObject
            SessionServeur(
                acces = o.texte("access_token") ?: return@appel null,
                renouvellement = o.texte("refresh_token") ?: return@appel null,
                utilisateur = user?.texte("id") ?: return@appel null,
            )
        }
    }

    private fun Request.Builder.entetes(jeton: String): Request.Builder = this
        .header("apikey", cleAnon)
        .header("Authorization", "Bearer $jeton")
        .header("Accept", "application/json")
        .header(Routes.ENTETE_VERSION, versionApp)
        .header(ENTETE_PLATEFORME, "android")

    private fun adresse(chemin: String) = (baseUrl.trimEnd('/') + chemin).toHttpUrlOrNull()

    private fun <T> adresseInvalide(): ResultatApi<T> = ResultatApi.Echec(null, "adresse_invalide", "Adresse du serveur invalide dans cette version")

    private suspend fun <T> appel(req: Request, auth: Boolean = false, lire: (JsonElement?) -> T?): ResultatApi<T> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(req).execute().use { rep ->
                    val texte = rep.body?.string().orEmpty()
                    if (!rep.isSuccessful) return@withContext if (auth) erreurAuth(rep.code, texte) else AnalyseReponses.erreur(rep.code, texte)
                    val element = try { json.parseToJsonElement(texte) } catch (e: Exception) { null }
                    val valeur = lire(element)
                    if (valeur == null) ResultatApi.Echec(rep.code, "reponse_illisible", "Reponse du serveur illisible") else ResultatApi.Succes(valeur)
                }
            } catch (e: IOException) {
                ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
            }
        }

    /** GoTrue : `error_code` (v2) ou `error` (ancien format) ; `code` y est le statut HTTP numerique. */
    private fun erreurAuth(http: Int, texte: String): ResultatApi.Echec {
        val o = try { json.parseToJsonElement(texte) as? JsonObject } catch (e: Exception) { null }
        val code = o?.texte("error_code") ?: o?.texte("error")
        val message = o?.texte("msg") ?: o?.texte("error_description") ?: o?.texte("message") ?: "Erreur HTTP $http"
        return ResultatApi.Echec(http, code, message)
    }

    private fun JsonObject.texte(cle: String): String? = (this[cle] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull

    companion object {
        const val ENTETE_PLATEFORME = "X-SIGTB-Plateforme"
    }
}
