package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.AccuseLot
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.File
import java.io.IOException
import java.time.Instant
import java.util.concurrent.TimeUnit

/**
 * Implementation HTTP des contrats (OkHttp, JSON sans reflexion).
 * `cleAnon` : cle publique anon fournie au build (BuildConfig), jamais de cle service_role.
 */
class ApiTerrainHttp(
    private val baseUrl: String,
    private val cleAnon: String,
    private val versionApp: String,
    private val client: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .writeTimeout(60, TimeUnit.SECONDS)
        .build(),
) : ApiTerrain {

    private val json = Json { ignoreUnknownKeys = true }
    private val typeJson = "application/json; charset=utf-8".toMediaType()

    // ---------------------------------------------------------------- appareil

    override suspend fun activer(code: String, inventaire: Inventaire): ResultatApi<Activation> {
        val corps = buildJsonObject {
            put("code", code)
            put("fabricant", inventaire.fabricant)
            put("modele", inventaire.modele)
            put("numero_serie", inventaire.numeroSerie)
            put("version_os", inventaire.versionOs)
            put("version_app", inventaire.versionApp)
        }
        return appeler(requete(Routes.ACTIVER).post(corps.corps()).build()) { o ->
            val id = o.texte("appareil_id")
            val jeton = o.texte("jeton")
            if (id == null || jeton == null) null else Activation(id, jeton, o.texte("etat") ?: "en_attente")
        }
    }

    override suspend fun configuration(identite: IdentiteAppareil): ResultatApi<ConfigurationAppareil> =
        appeler(requete(Routes.CONFIGURATION, identite).get().build()) { o ->
            val f = o["frequences"] as? JsonObject
            val s = o["service"] as? JsonObject
            ConfigurationAppareil(
                appareilId = o.texte("appareil_id"),
                etat = o.texte("etat"),
                vehicleId = o.texte("vehicle_id"),
                immatriculation = o.texte("immatriculation"),
                mouvementS = f?.entier("mouvement_s"),
                lentS = f?.entier("lent_s"),
                arretS = f?.entier("arret_s"),
                immobilisationS = f?.entier("immobilisation_s"),
                lotMax = o.entier("lot_max"),
                versionMin = o.texte("version_min"),
                serveurLeMs = o.texte("serveur_le")?.let(::instantMs),
                enService = s?.booleen("en_service"),
                posteLibelle = s?.texte("poste_libelle"),
                chauffeurNom = s?.texte("chauffeur_nom"),
                noteInformationSignee = s?.booleen("note_information_signee"),
                finPrevueMs = s?.texte("fin_prevue_le")?.let(::instantMs),
            )
        }

    override suspend fun envoyerSante(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit> {
        val corps = buildJsonObject {
            put("capture_le", sante.captureLe)
            put("batterie_pct", sante.batteriePct)
            put("gps_actif", sante.gpsActif)
            put("reseau", sante.reseau)
            put("file_en_attente", sante.fileEnAttente)
            put("version_app", sante.versionApp)
            put("derniere_erreur", sante.derniereErreur)
        }
        return appelerSansCorps(requete(Routes.SANTE, identite).post(corps.corps()).build())
    }

    override suspend fun envoyerPositions(identite: IdentiteAppareil, lot: LotPositions): ResultatApi<AccuseLot> {
        val corps = buildJsonObject {
            put("lot_client_id", lot.lotClientId)
            // Heure d'envoi du lot (terminal) ; l'heure de reception reste celle du serveur.
            put("envoye_le", lot.envoyeLe)
            put("positions", buildJsonArray {
                lot.positions.forEach { p ->
                    add(buildJsonObject {
                        put("sequence", p.sequence)
                        put("client_id", p.clientId)
                        put("capture_le", p.captureLe)
                        put("latitude", p.latitude)
                        put("longitude", p.longitude)
                        put("precision_m", p.precisionM)
                        put("vitesse_kmh", p.vitesseKmh)
                        put("cap_deg", p.capDeg)
                        put("altitude_m", p.altitudeM)
                        put("source", "tablette")
                        put("fournisseur", p.fournisseur)
                        put("qualite_terminal", buildJsonArray { p.drapeaux.forEach { add(JsonPrimitive(it)) } })
                    })
                }
            })
        }
        return appeler(requete(Routes.POSITIONS, identite).post(corps.corps()).build()) { o ->
            val lotId = o.texte("lot_client_id") ?: return@appeler null
            val rejets = (o["rejetees"] as? JsonArray).orEmpty().mapNotNull { r ->
                val ro = r as? JsonObject ?: return@mapNotNull null
                val seq = ro.long("sequence") ?: return@mapNotNull null
                AccuseLot.Rejet(seq, ro.texte("code") ?: "rejetee")
            }
            AccuseLot(
                lotClientId = lotId,
                acceptees = o.entier("acceptees") ?: 0,
                dejaRecues = o.entier("deja_recues") ?: 0,
                rejetees = rejets,
                derniereSequenceAcceptee = o.long("derniere_sequence_acceptee"),
                recuLe = o.texte("recu_le"),
            )
        }
    }

    // ---------------------------------------------------------------- chauffeur

    override suspend fun connecterChauffeur(identifiant: String, motDePasse: String): ResultatApi<SessionChauffeur> {
        val corps = buildJsonObject { put("email", identifiant); put("password", motDePasse) }
        return appeler(requete(Routes.CONNEXION).post(corps.corps()).build(), ::lireSession)
    }

    override suspend fun rafraichirSession(jetonRafraichissement: String): ResultatApi<SessionChauffeur> {
        val corps = buildJsonObject { put("refresh_token", jetonRafraichissement) }
        return appeler(requete(Routes.RAFRAICHIR).post(corps.corps()).build(), ::lireSession)
    }

    private fun lireSession(o: JsonObject): SessionChauffeur? {
        val acces = o.texte("access_token") ?: return null
        val rafraichir = o.texte("refresh_token") ?: return null
        val user = o["user"] as? JsonObject
        return SessionChauffeur(acces, rafraichir, o.long("expires_in") ?: 3600, user?.texte("id"))
    }

    override suspend fun ouvrirSessionTerrain(jwt: String, appareilId: String): ResultatApi<SessionTerrain> {
        val corps = buildJsonObject { put("p_appareil", appareilId) }
        return appeler(requete(Routes.OUVRIR_SESSION_TERRAIN, jwt = jwt).post(corps.corps()).build()) { o ->
            val aff = o["affectation_en_cours"] as? JsonObject
            SessionTerrain(
                sessionTerrainId = o.texte("session_terrain_id"),
                vehicleId = o.texte("vehicle_id"),
                driverId = o.texte("driver_id"),
                posteId = o.texte("poste_id"),
                tripIdEnCours = aff?.texte("trip_id") ?: aff?.texte("id"),
            )
        }
    }

    override suspend fun synchroniser(jwt: String, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>> {
        val corps = buildJsonObject {
            put("p_operations", buildJsonArray {
                operations.forEach { op ->
                    add(buildJsonObject {
                        put("client_id", op.clientId)
                        put("fonction", op.fonction)
                        put("capture_le", op.captureLe)
                        put("params", json.parseToJsonElement(op.paramsJson))
                    })
                }
            })
        }
        val req = requete(Routes.SYNCHRONISER, jwt = jwt).post(corps.corps()).build()
        return appelerElement(req) { e ->
            (e as? JsonArray)?.mapNotNull { r ->
                val o = r as? JsonObject ?: return@mapNotNull null
                val res = o["resultat"] as? JsonObject
                ReponseOperation(o.texte("client_id"), o.texte("statut"), res?.texte("id"), res?.texte("message"))
            }
        }
    }

    // ---------------------------------------------------------------- pieces (D-083)

    override suspend fun enregistrerPiece(jwt: String, piece: DemandePiece): ResultatApi<PieceEnregistree> {
        val corps = buildJsonObject {
            put("p_objet_type", piece.objetType)
            put("p_objet_id", piece.objetId)
            put("p_nom", piece.nom)
            put("p_type_mime", piece.typeMime)
            put("p_taille", piece.taille)
            put("p_sha256", piece.sha256)
        }
        return appeler(requete(Routes.ENREGISTRER_PIECE, jwt = jwt).post(corps.corps()).build()) { o ->
            val id = o.texte("id") ?: return@appeler null
            val chemin = o.texte("chemin") ?: return@appeler null
            PieceEnregistree(id, chemin, o.texte("bucket") ?: "pieces")
        }
    }

    override suspend fun televerserPiece(jwt: String, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit> {
        val corps: RequestBody = fichier.asRequestBody(typeMime.toMediaType())
        val req = requete("${Routes.STOCKAGE_OBJET}/$cheminServeur", jwt = jwt)
            .header("x-upsert", "false")
            .post(corps)
            .build()
        return appelerSansCorps(req)
    }

    override suspend fun confirmerPiece(jwt: String, pieceId: String): ResultatApi<Unit> {
        val corps = buildJsonObject { put("p_id", pieceId) }
        return appelerSansCorps(requete(Routes.CONFIRMER_PIECE, jwt = jwt).post(corps.corps()).build())
    }

    // ---------------------------------------------------------------- outillage

    private fun requete(chemin: String, identite: IdentiteAppareil? = null, jwt: String? = null): Request.Builder {
        val b = Request.Builder()
            .url(baseUrl.trimEnd('/') + chemin)
            .header("apikey", cleAnon)
            .header(Routes.ENTETE_VERSION, versionApp)
            .header("Accept", "application/json")
        // Passerelle : la cle anon (JWT public) sert de porteur quand aucune session chauffeur n'est requise.
        b.header("Authorization", "Bearer ${jwt ?: cleAnon}")
        if (identite != null) {
            b.header(Routes.ENTETE_APPAREIL, identite.appareilId)
            b.header(Routes.ENTETE_JETON, identite.jeton)
        }
        return b
    }

    private fun JsonObject.corps(): RequestBody = toString().toRequestBody(typeJson)

    private suspend fun <T> appeler(req: Request, lire: (JsonObject) -> T?): ResultatApi<T> =
        appelerElement(req) { e -> (e as? JsonObject)?.let(lire) }

    private suspend fun <T> appelerElement(req: Request, lire: (JsonElement) -> T?): ResultatApi<T> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(req).execute().use { rep ->
                    val texte = rep.body?.string().orEmpty()
                    if (!rep.isSuccessful) return@withContext echec(rep.code, texte)
                    val element = try { json.parseToJsonElement(texte) } catch (e: Exception) { null }
                    val valeur = element?.let(lire)
                    if (valeur == null) ResultatApi.Echec(rep.code, "reponse_illisible", "Reponse du serveur illisible")
                    else ResultatApi.Succes(valeur)
                }
            } catch (e: IOException) {
                ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
            }
        }

    private suspend fun appelerSansCorps(req: Request): ResultatApi<Unit> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(req).execute().use { rep ->
                    val texte = rep.body?.string().orEmpty()
                    if (rep.isSuccessful) ResultatApi.Succes(Unit) else echec(rep.code, texte)
                }
            } catch (e: IOException) {
                ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
            }
        }

    private fun echec(http: Int, texte: String): ResultatApi.Echec {
        val o = try { json.parseToJsonElement(texte) as? JsonObject } catch (e: Exception) { null }
        val code = o?.texte("code") ?: o?.texte("error_code") ?: o?.texte("error")
        val message = o?.texte("message") ?: o?.texte("msg") ?: o?.texte("error_description")
            ?: "Erreur HTTP $http"
        return ResultatApi.Echec(http, code, message)
    }

    private fun JsonObject.texte(cle: String): String? = (this[cle] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
    private fun JsonObject.entier(cle: String): Int? = (this[cle] as? JsonPrimitive)?.intOrNull
    private fun JsonObject.long(cle: String): Long? = (this[cle] as? JsonPrimitive)?.longOrNull
    private fun JsonObject.booleen(cle: String): Boolean? = (this[cle] as? JsonPrimitive)?.booleanOrNull
    @Suppress("unused")
    private fun JsonObject.decimal(cle: String): Double? = (this[cle] as? JsonPrimitive)?.doubleOrNull

    private fun instantMs(iso: String): Long? = try { Instant.parse(iso).toEpochMilli() } catch (e: Exception) { null }

    companion object {
        fun iso(ms: Long): String = Instant.ofEpochMilli(ms).toString()
    }
}
