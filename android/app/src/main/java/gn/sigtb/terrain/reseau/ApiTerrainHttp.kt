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
 * Les RPC `RETURNS TABLE` repondent par un tableau JSON : seule la premiere ligne est lue.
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

    // ---------------------------------------------------------------- appareil (lot 2)

    override suspend fun echangerInvitation(code: String, inventaire: Inventaire): ResultatApi<Activation> {
        val corps = buildJsonObject {
            put("p_code", code)
            put("p_identifiant_materiel", inventaire.identifiantMateriel)
            put("p_modele", inventaire.modele)
            put("p_numero_serie", inventaire.numeroSerie)
            put("p_version_android", inventaire.versionAndroid)
            put("p_version_application", inventaire.versionApp)
        }
        return appelerLigne(requete(Routes.ECHANGER_INVITATION).post(corps.corps()).build()) { o ->
            val id = o.texte("appareil_id")
            val jeton = o.texte("jeton")
            if (id == null || jeton == null) null else Activation(id, jeton, o.texte("jeton_expire_le")?.let(::instantMs))
        }
    }

    override suspend fun authentifier(identite: IdentiteAppareil): ResultatApi<EtatAppareil> {
        val corps = buildJsonObject { put("p_jeton", identite.jeton) }
        return appelerLigne(requete(Routes.AUTHENTIFIER, identite).post(corps.corps()).build()) { o ->
            EtatAppareil(
                appareilId = o.texte("appareil_id"),
                statut = o.texte("statut"),
                vehicleId = o.texte("vehicle_id"),
                immatriculation = o.texte("immatriculation"),
                jetonExpireMs = o.texte("jeton_expire_le")?.let(::instantMs),
            )
        }
    }

    override suspend fun renouvelerJeton(identite: IdentiteAppareil): ResultatApi<JetonRenouvele> {
        val corps = buildJsonObject { put("p_jeton", identite.jeton) }
        return appelerLigne(requete(Routes.RENOUVELER_JETON, identite).post(corps.corps()).build()) { o ->
            o.texte("jeton")?.let { JetonRenouvele(it, o.texte("jeton_expire_le")?.let(::instantMs)) }
        }
    }

    override suspend fun configuration(identite: IdentiteAppareil): ResultatApi<ConfigurationAppareil> =
        appelerLigne(requete(Routes.CONFIGURATION, identite).get().build()) { o ->
            val f = o["frequences"] as? JsonObject
            ConfigurationAppareil(
                mouvementS = f?.entier("mouvement_s"),
                lentS = f?.entier("lent_s"),
                arretS = f?.entier("arret_s"),
                immobilisationS = f?.entier("immobilisation_s"),
                lotMax = o.entier("lot_max"),
                versionMin = o.texte("version_min"),
                serveurLeMs = o.texte("serveur_le")?.let(::instantMs),
                service = (o["service"] as? JsonObject)?.let(::lireService),
            )
        }

    override suspend fun diagnostic(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit> {
        val corps = buildJsonObject {
            put("p_jeton", identite.jeton)
            put("p_niveau_batterie", sante.batteriePct)
            put("p_version_application", sante.versionApp)
            put("p_version_android", sante.versionAndroid)
            put("p_erreur", sante.derniereErreur)
        }
        return appelerSansCorps(requete(Routes.DIAGNOSTIC, identite).post(corps.corps()).build())
    }

    // ---------------------------------------------------------------- positions (lot 5)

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
        return appelerLigne(requete(Routes.POSITIONS, identite).post(corps.corps()).build()) { o ->
            val lotId = o.texte("lot_client_id") ?: return@appelerLigne null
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

    // ---------------------------------------------------------------- service du chauffeur (lot 5)

    override suspend fun chauffeursAffectes(identite: IdentiteAppareil): ResultatApi<List<ChauffeurAffecte>> {
        val req = requete(Routes.CHAUFFEURS_AFFECTES, identite).post(buildJsonObject { }.corps()).build()
        return appelerElement(req) { e ->
            (e as? JsonArray)?.mapNotNull { r ->
                val o = r as? JsonObject ?: return@mapNotNull null
                val id = o.texte("driver_id") ?: return@mapNotNull null
                ChauffeurAffecte(id, o.texte("nom") ?: id)
            }
        }
    }

    override suspend fun ouvrirService(identite: IdentiteAppareil, driverId: String, code: String): ResultatApi<ServiceChauffeur> {
        val corps = buildJsonObject { put("p_driver_id", driverId); put("p_code", code) }
        return appelerLigne(requete(Routes.OUVRIR_SERVICE, identite).post(corps.corps()).build()) { o ->
            lireService((o["service"] as? JsonObject) ?: o)
        }
    }

    override suspend fun fermerService(identite: IdentiteAppareil): ResultatApi<Unit> =
        appelerSansCorps(requete(Routes.FERMER_SERVICE, identite).post(buildJsonObject { }.corps()).build())

    private fun lireService(s: JsonObject): ServiceChauffeur = ServiceChauffeur(
        enService = s.booleen("en_service"),
        sessionId = s.texte("session_id"),
        driverId = s.texte("driver_id"),
        chauffeurNom = s.texte("chauffeur_nom"),
        posteLibelle = s.texte("poste_libelle"),
        noteInformationSignee = s.booleen("note_information_signee"),
        finPrevueMs = s.texte("fin_prevue_le")?.let(::instantMs),
        tripIdEnCours = s.texte("trip_id"),
    )

    // ---------------------------------------------------------------- synchronisation (lot 4)

    override suspend fun synchroniser(identite: IdentiteAppareil, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>> {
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
        val req = requete(Routes.SYNCHRONISER, identite).post(corps.corps()).build()
        return appelerElement(req) { e ->
            (e as? JsonArray)?.mapNotNull { r ->
                val o = r as? JsonObject ?: return@mapNotNull null
                val res = o["resultat"] as? JsonObject
                ReponseOperation(o.texte("client_id"), o.texte("statut"), res?.texte("id"), res?.texte("message"))
            }
        }
    }

    // ---------------------------------------------------------------- pieces (D-083, lot 8)

    override suspend fun enregistrerPiece(identite: IdentiteAppareil, piece: DemandePiece): ResultatApi<PieceEnregistree> {
        val corps = buildJsonObject {
            put("p_objet_type", piece.objetType)
            put("p_objet_id", piece.objetId)
            put("p_nom", piece.nom)
            put("p_type_mime", piece.typeMime)
            put("p_taille", piece.taille)
            put("p_sha256", piece.sha256)
        }
        return appelerLigne(requete(Routes.ENREGISTRER_PIECE, identite).post(corps.corps()).build()) { o ->
            val id = o.texte("id") ?: return@appelerLigne null
            val chemin = o.texte("chemin") ?: return@appelerLigne null
            PieceEnregistree(id, chemin, o.texte("bucket") ?: "pieces")
        }
    }

    override suspend fun televerserPiece(identite: IdentiteAppareil, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit> {
        val corps: RequestBody = fichier.asRequestBody(typeMime.toMediaType())
        val req = requete("${Routes.STOCKAGE_OBJET}/$cheminServeur", identite)
            .header("x-upsert", "false")
            .post(corps)
            .build()
        return appelerSansCorps(req)
    }

    override suspend fun confirmerPiece(identite: IdentiteAppareil, pieceId: String): ResultatApi<Unit> {
        val corps = buildJsonObject { put("p_id", pieceId) }
        return appelerSansCorps(requete(Routes.CONFIRMER_PIECE, identite).post(corps.corps()).build())
    }

    // ---------------------------------------------------------------- outillage

    private fun requete(chemin: String, identite: IdentiteAppareil? = null): Request.Builder {
        val b = Request.Builder()
            .url(baseUrl.trimEnd('/') + chemin)
            .header("apikey", cleAnon)
            // La cle anon (JWT public) sert de porteur : aucune session utilisateur sur la tablette.
            .header("Authorization", "Bearer $cleAnon")
            .header(Routes.ENTETE_VERSION, versionApp)
            .header("Accept", "application/json")
        if (identite != null) {
            b.header(Routes.ENTETE_APPAREIL, identite.appareilId)
            b.header(Routes.ENTETE_JETON, identite.jeton)
        }
        return b
    }

    private fun JsonObject.corps(): RequestBody = toString().toRequestBody(typeJson)

    /** Premiere ligne d'un tableau JSON (RPC RETURNS TABLE), ou l'objet lui-meme. */
    private suspend fun <T> appelerLigne(req: Request, lire: (JsonObject) -> T?): ResultatApi<T> =
        appelerElement(req) { e ->
            val o = when (e) {
                is JsonArray -> e.firstOrNull() as? JsonObject
                is JsonObject -> e
                else -> null
            }
            o?.let(lire)
        }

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

    private fun instantMs(iso: String): Long? = try {
        Instant.parse(iso).toEpochMilli()
    } catch (e: Exception) {
        // PostgREST renvoie timestamptz avec decalage (+00:00) : repli sur OffsetDateTime.
        try { java.time.OffsetDateTime.parse(iso).toInstant().toEpochMilli() } catch (e2: Exception) { null }
    }

    companion object {
        fun iso(ms: Long): String = Instant.ofEpochMilli(ms).toString()
    }
}
