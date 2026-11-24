package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.AccuseLot
import gn.sigtb.terrain.coeur.ListesTerrain
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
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
 * Implementation HTTP des contrats (OkHttp). Toutes les fonctions sont des RPC PostgREST ;
 * l'analyse des reponses est dans [AnalyseReponses].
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

    private val json = AnalyseReponses.json
    private val typeJson = "application/json; charset=utf-8".toMediaType()

    // ---------------------------------------------------------------- appareil (D-152)

    override suspend fun echangerInvitation(code: String, inventaire: Inventaire): ResultatApi<Activation> {
        val corps = buildJsonObject {
            put("p_code", code)
            put("p_identifiant_materiel", inventaire.identifiantMateriel)
            put("p_modele", inventaire.modele)
            put("p_numero_serie", inventaire.numeroSerie)
            put("p_version_android", inventaire.versionAndroid)
            put("p_version_application", inventaire.versionApp)
        }
        return rpc(Routes.ECHANGER_INVITATION, corps, null, AnalyseReponses::activation)
    }

    override suspend fun authentifier(identite: IdentiteAppareil): ResultatApi<EtatAppareil> =
        rpc(Routes.AUTHENTIFIER, buildJsonObject { put("p_jeton", identite.jeton) }, identite, AnalyseReponses::etatAppareil)

    override suspend fun renouvelerJeton(identite: IdentiteAppareil): ResultatApi<JetonRenouvele> =
        rpc(Routes.RENOUVELER_JETON, buildJsonObject { put("p_jeton", identite.jeton) }, identite, AnalyseReponses::jetonRenouvele)

    override suspend fun diagnostic(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit> {
        val corps = buildJsonObject {
            put("p_jeton", identite.jeton)
            put("p_niveau_batterie", sante.batteriePct)
            put("p_version_application", sante.versionApp)
            put("p_version_android", sante.versionAndroid)
            put("p_erreur", sante.derniereErreur)
        }
        return sansCorps(post(Routes.DIAGNOSTIC, corps, identite))
    }

    override suspend fun parametresGps(identite: IdentiteAppareil): ResultatApi<ParametresGps> =
        rpc(Routes.GPS_PARAMETRES, buildJsonObject { }, identite, AnalyseReponses::parametresGps)

    // ---------------------------------------------------------------- positions (D-157)

    override suspend fun envoyerPositions(identite: IdentiteAppareil, lot: LotPositions): ResultatApi<AccuseLot> {
        val corps = buildJsonObject {
            put("p_positions", buildJsonObject {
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
                            put("fournisseur", p.fournisseur)
                            put("qualite_terminal", buildJsonArray { p.drapeaux.forEach { add(JsonPrimitive(it)) } })
                        })
                    }
                })
            })
        }
        return rpc(Routes.ENVOYER_POSITIONS, corps, identite, AnalyseReponses::accuseLot)
    }

    // ---------------------------------------------------------------- service du chauffeur (D-157)

    override suspend fun chauffeursAffectes(identite: IdentiteAppareil): ResultatApi<List<ChauffeurAffecte>> =
        rpc(Routes.CHAUFFEURS_AFFECTES, buildJsonObject { }, identite, AnalyseReponses::chauffeurs)

    override suspend fun ouvrirService(identite: IdentiteAppareil, driverId: String, code: String): ResultatApi<ServiceChauffeur> =
        rpc(Routes.OUVRIR_SERVICE, buildJsonObject { put("p_driver_id", driverId); put("p_code", code) }, identite, AnalyseReponses::service)

    override suspend fun fermerService(identite: IdentiteAppareil): ResultatApi<ServiceChauffeur> =
        rpc(Routes.FERMER_SERVICE, buildJsonObject { }, identite, AnalyseReponses::service)

    override suspend fun etatService(identite: IdentiteAppareil): ResultatApi<ServiceChauffeur> =
        rpc(Routes.ETAT_SERVICE, buildJsonObject { }, identite, AnalyseReponses::service)

    // ---------------------------------------------------------------- synchronisation (D-159)

    override suspend fun synchroniser(identite: IdentiteAppareil, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>> {
        val corps = buildJsonObject {
            put("p_operations", buildJsonArray {
                operations.forEach { op ->
                    add(buildJsonObject {
                        put("client_id", op.clientId)
                        put("fonction", op.fonction)
                        put("capture_le", op.captureLe)
                        op.corrigeClientId?.let { put("corrige_client_id", it) }
                        put("params", json.parseToJsonElement(op.paramsJson))
                    })
                }
            })
        }
        return rpc(Routes.SYNCHRONISER, corps, identite, AnalyseReponses::operations)
    }

    // ---------------------------------------------------------------- pieces (D-159)

    override suspend fun enregistrerPiece(identite: IdentiteAppareil, piece: DemandePiece): ResultatApi<PieceEnregistree> {
        val corps = buildJsonObject {
            put("p_evenement_id", piece.evenementId)
            put("p_nom", piece.nom)
            put("p_type_mime", piece.typeMime)
            put("p_taille", piece.taille)
            put("p_sha256", piece.sha256)
        }
        return rpc(Routes.ENREGISTRER_PIECE, corps, identite, AnalyseReponses::piece)
    }

    /**
     * Depot dans le bucket prive `pieces`. La politique de stockage reconnait l'appareil par
     * l'en-tete X-SIGTB-Jeton (piece_stockage_depot_permis) ; que le service de stockage
     * transmette cet en-tete a la base reste a verifier sur la pile reelle (spec section 7).
     */
    override suspend fun televerserPiece(identite: IdentiteAppareil, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit> {
        val corps: RequestBody = fichier.asRequestBody(typeMime.toMediaType())
        val req = requete("${Routes.STOCKAGE_OBJET}/$cheminServeur", identite)
            .header("x-upsert", "false")
            .post(corps)
            .build()
        return sansCorps(req)
    }

    override suspend fun confirmerPiece(identite: IdentiteAppareil, pieceId: String): ResultatApi<Unit> =
        sansCorps(post(Routes.CONFIRMER_PIECE, buildJsonObject { put("p_id", pieceId) }, identite))

    // ---------------------------------------------------------------- listes et mise a jour (D-221)

    override suspend fun listesTerrain(identite: IdentiteAppareil): ResultatApi<ListesTerrain> {
        val recue = System.currentTimeMillis()
        return rpc(Routes.LISTES_TERRAIN, buildJsonObject { }, identite) { AnalyseReponses.listes(it, recue) }
    }

    override suspend fun pointsControleDepart(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LecturePointsControle> {
        val recue = System.currentTimeMillis()
        return rpc(Routes.POINTS_CONTROLE_DEPART, buildJsonObject { }, identite) { AnalyseReponses.lecturePointsControle(it, recue) }
    }

    override suspend fun codesArret(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LectureCodesArret> {
        val recue = System.currentTimeMillis()
        return rpc(Routes.CODES_ARRET, buildJsonObject { }, identite) { AnalyseReponses.codesArret(it, recue) }
    }

    override suspend fun derniereReleve(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LectureReleve> {
        val recue = System.currentTimeMillis()
        return rpc(Routes.DERNIERE_RELEVE, buildJsonObject { }, identite) { AnalyseReponses.lectureReleve(it, recue) }
    }

    /** Fiche publique servie par Caddy (D-207) : ni cle ni jeton envoyes, cache refuse. */
    override suspend fun ficheMiseAJour(): ResultatApi<String> = withContext(Dispatchers.IO) {
        val req = Request.Builder()
            .url(baseUrl.trimEnd('/') + MiseAJourIntegree.ADRESSE_FICHE)
            .header("Accept", "application/json")
            .header("Cache-Control", "no-cache")
            .get()
            .build()
        try {
            client.newCall(req).execute().use { rep ->
                val texte = rep.body?.string().orEmpty()
                if (rep.isSuccessful) ResultatApi.Succes(texte) else ResultatApi.Echec(rep.code, "fiche_absente", "Fiche de version non lue (HTTP ${rep.code})")
            }
        } catch (e: IOException) {
            ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
        }
    }

    // ---------------------------------------------------------------- outillage

    private fun requete(chemin: String, identite: IdentiteAppareil?): Request.Builder {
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

    private fun post(chemin: String, corps: JsonObject, identite: IdentiteAppareil?): Request =
        requete(chemin, identite).post(corps.toString().toRequestBody(typeJson)).build()

    private suspend fun <T> rpc(chemin: String, corps: JsonObject, identite: IdentiteAppareil?, lire: (JsonElement?) -> T?): ResultatApi<T> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(post(chemin, corps, identite)).execute().use { rep ->
                    val texte = rep.body?.string().orEmpty()
                    if (!rep.isSuccessful) return@withContext AnalyseReponses.erreur(rep.code, texte)
                    val element = try { json.parseToJsonElement(texte) } catch (e: Exception) { null }
                    val valeur = lire(element)
                    if (valeur == null) ResultatApi.Echec(rep.code, "reponse_illisible", "Reponse du serveur illisible")
                    else ResultatApi.Succes(valeur)
                }
            } catch (e: IOException) {
                ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
            }
        }

    private suspend fun sansCorps(req: Request): ResultatApi<Unit> =
        withContext(Dispatchers.IO) {
            try {
                client.newCall(req).execute().use { rep ->
                    val texte = rep.body?.string().orEmpty()
                    if (rep.isSuccessful) ResultatApi.Succes(Unit) else AnalyseReponses.erreur(rep.code, texte)
                }
            } catch (e: IOException) {
                ResultatApi.Echec(null, "reseau", "Reseau indisponible : ${e.message ?: e.javaClass.simpleName}")
            }
        }

    companion object {
        fun iso(ms: Long): String = Instant.ofEpochMilli(ms).toString()
    }
}
