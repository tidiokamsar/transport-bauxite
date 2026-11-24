package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.AccuseLot
import gn.sigtb.terrain.coeur.Choix
import gn.sigtb.terrain.coeur.ConsigneChauffeur
import gn.sigtb.terrain.coeur.DernierControle
import gn.sigtb.terrain.coeur.LecturePointsControle
import gn.sigtb.terrain.coeur.PointControle
import gn.sigtb.terrain.coeur.MissionVoyage
import gn.sigtb.terrain.coeur.VoyageSuivant
import gn.sigtb.terrain.coeur.EtapeEnAttente
import gn.sigtb.terrain.coeur.EtapeRejetee
import gn.sigtb.terrain.coeur.ListesTerrain
import gn.sigtb.terrain.coeur.VoyageChoix
import gn.sigtb.terrain.coeur.ArretServeur
import gn.sigtb.terrain.coeur.CodeArret
import gn.sigtb.terrain.coeur.DefautOuvert
import gn.sigtb.terrain.coeur.LectureCodesArret
import gn.sigtb.terrain.coeur.LectureReleve
import gn.sigtb.terrain.coeur.PositionPneu
import gn.sigtb.terrain.coeur.PositionsPneus
import gn.sigtb.terrain.coeur.ReleveServeur
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import java.time.Instant
import java.time.OffsetDateTime

/**
 * Analyse des reponses JSON du serveur, sans dependance Android ni reseau (testee sur JVM).
 * Formes constatees dans les migrations deployees (dfc929b).
 */
object AnalyseReponses {

    val json = Json { ignoreUnknownKeys = true }

    /** Premiere ligne d'une RPC `RETURNS TABLE` (tableau JSON), ou l'objet lui-meme. */
    fun ligne(e: JsonElement?): JsonObject? = when (e) {
        is JsonArray -> e.firstOrNull() as? JsonObject
        is JsonObject -> e
        else -> null
    }

    fun activation(e: JsonElement?): Activation? {
        val o = ligne(e) ?: return null
        val id = o.texte("appareil_id") ?: return null
        val jeton = o.texte("jeton") ?: return null
        return Activation(id, jeton, o.instant("jeton_expire_le"))
    }

    fun etatAppareil(e: JsonElement?): EtatAppareil? {
        val o = ligne(e) ?: return null
        return EtatAppareil(o.texte("appareil_id"), o.texte("statut"), o.texte("vehicle_id"),
            o.texte("immatriculation"), o.instant("jeton_expire_le"))
    }

    fun jetonRenouvele(e: JsonElement?): JetonRenouvele? {
        val o = ligne(e) ?: return null
        return o.texte("jeton")?.let { JetonRenouvele(it, o.instant("jeton_expire_le")) }
    }

    fun parametresGps(e: JsonElement?): ParametresGps? {
        val o = e as? JsonObject ?: return null
        return ParametresGps(o.decimal("arret_kmh"), o.decimal("precision_imprecise_m")?.toFloat(), o.instant("serveur_le"))
    }

    /** Accuse de `appareil_envoyer_positions` (gps_recevoir). */
    fun accuseLot(e: JsonElement?): AccuseLot? {
        val o = e as? JsonObject ?: return null
        if (o["positions"] !is JsonArray && o["derniere_sequence_acceptee"] == null && o["acceptees"] == null) return null
        val rejets = (o["rejetees"] as? JsonArray).orEmpty().mapNotNull { r ->
            val ro = r as? JsonObject ?: return@mapNotNull null
            val seq = ro.long("sequence") ?: return@mapNotNull null
            AccuseLot.Rejet(seq, ro.texte("code") ?: "refusee")
        }
        val positions = (o["positions"] as? JsonArray).orEmpty().mapNotNull { p ->
            val po = p as? JsonObject ?: return@mapNotNull null
            val statut = po.texte("statut") ?: return@mapNotNull null
            AccuseLot.AccusePosition(po.long("sequence"), po.texte("client_id"), statut, po.texte("motif"))
        }
        return AccuseLot(
            lotClientId = o.texte("lot_client_id"),
            acceptees = o.entier("acceptees") ?: 0,
            dejaRecues = o.entier("deja_recues") ?: 0,
            rejetees = rejets,
            derniereSequenceAcceptee = o.long("derniere_sequence_acceptee"),
            recuLe = o.texte("recu_le"),
            positions = positions,
        )
    }

    fun chauffeurs(e: JsonElement?): List<ChauffeurAffecte>? = (e as? JsonArray)?.mapNotNull { r ->
        val o = r as? JsonObject ?: return@mapNotNull null
        val id = o.texte("driver_id") ?: return@mapNotNull null
        ChauffeurAffecte(id, o.texte("nom") ?: id)
    }

    /** `{ "service": {...} }` (ouvrir, fermer, etat) ou l'objet service seul. */
    fun service(e: JsonElement?): ServiceChauffeur? {
        val racine = e as? JsonObject ?: return null
        val s = (racine["service"] as? JsonObject) ?: racine
        if (s["en_service"] == null && s["collecte_autorisee"] == null) return null
        return ServiceChauffeur(
            enService = s.booleen("en_service"),
            sessionId = s.texte("session_id"),
            collecteAutorisee = s.booleen("collecte_autorisee"),
            driverId = s.texte("driver_id"),
            chauffeurNom = s.texte("chauffeur_nom"),
            vehicleId = s.texte("vehicle_id"),
            immatriculation = s.texte("immatriculation"),
            posteLibelle = s.texte("poste_libelle"),
            noteInformationSignee = s.booleen("note_information_signee"),
            finPrevueMs = s.instant("fin_prevue_le"),
            tripIdEnCours = s.texte("trip_id"),
            serveurLeMs = s.instant("serveur_le"),
            tripReference = s.texte("trip_reference"),
            tripEtat = s.texte("trip_etat"),
            etapesEnAttente = (s["etapes_en_attente"] as? JsonArray).orEmpty().mapNotNull { x ->
                val xo = x as? JsonObject ?: return@mapNotNull null
                val etape = xo.texte("etape") ?: return@mapNotNull null
                EtapeEnAttente(xo.texte("evenement_id"), etape, xo.instant("capture_le"))
            },
            derniereEtapeRejetee = (s["derniere_etape_rejetee"] as? JsonObject)?.let { r ->
                EtapeRejetee(r.texte("etape"), r.texte("motif"), r.instant("rejete_le"))
            },
            mission = (s["mission"] as? JsonObject)?.let(::mission),
            voyagesSuivants = (s["voyages_suivants"] as? JsonArray).orEmpty().mapNotNull { v ->
                val vo = v as? JsonObject ?: return@mapNotNull null
                val id = vo.texte("trip_id") ?: return@mapNotNull null
                VoyageSuivant(id, vo.texte("reference"), vo.texte("etat"), vo.texte("date_prevue"), vo.entier("ordre"),
                    vo.texte("site_chargement"), vo.texte("destination"))
            },
            consignes = (s["consignes"] as? JsonArray).orEmpty().mapNotNull { c ->
                val co = c as? JsonObject ?: return@mapNotNull null
                val id = co.texte("id") ?: return@mapNotNull null
                val texte = co.texte("texte") ?: return@mapNotNull null
                ConsigneChauffeur(id, co.texte("categorie"), texte, co.texte("cible"), co.texte("trip_reference"),
                    co.instant("emise_le"), co.instant("expire_le"), co.instant("lu_le"))
            },
        )
    }

    /** Mission du voyage engage (D-215) : valeurs du serveur telles quelles, null si absentes. */
    fun mission(o: JsonObject): MissionVoyage = MissionVoyage(
        tripId = o.texte("trip_id"),
        reference = o.texte("reference"),
        etat = o.texte("etat"),
        datePrevue = o.texte("date_prevue"),
        ordre = o.entier("ordre"),
        posteLibelle = o.texte("poste_libelle"),
        siteChargement = o.texte("site_chargement"),
        destination = o.texte("destination"),
        chargeuse = o.texte("chargeuse"),
        immatriculation = o.texte("immatriculation"),
        chauffeurNom = o.texte("chauffeur_nom"),
        distancePrevueKm = o.decimal("distance_prevue_km"),
    )

    /** Accuses de `appareil_synchroniser` (sync_traiter_lot). */
    fun operations(e: JsonElement?): List<ReponseOperation>? = (e as? JsonArray)?.mapNotNull { r ->
        val o = r as? JsonObject ?: return@mapNotNull null
        val res = o["resultat"] as? JsonObject
        ReponseOperation(
            clientId = o.texte("client_id"),
            statut = o.texte("accuse") ?: o.texte("statut"),
            statutOrigine = o.texte("statut_origine"),
            reessayable = o.booleen("reessayable") ?: false,
            // Fonction rendant un objet (controle avant depart, D-217) : `resultat.valeur.evenement_id`,
            // cible des photos (appareil_enregistrer_piece).
            objetId = res?.texte("id") ?: (res?.get("valeur") as? JsonObject)?.texte("evenement_id"),
            message = o.texte("motif") ?: res?.texte("message"),
            code = o.texte("code"),
        )
    }

    /** Listes de `appareil_listes_terrain` (D-221) ; `recueLeMs` : heure locale de reception. */
    fun listes(e: JsonElement?, recueLeMs: Long): ListesTerrain? {
        val o = e as? JsonObject ?: return null
        if (o["causes_immobilisation"] !is JsonArray) return null
        fun choix(cle: String): List<Choix> = (o[cle] as? JsonArray).orEmpty().mapNotNull { c ->
            val co = c as? JsonObject ?: return@mapNotNull null
            val code = co.texte("code") ?: return@mapNotNull null
            Choix(code, co.texte("libelle") ?: code)
        }
        val voyages = (o["voyages"] as? JsonArray).orEmpty().mapNotNull { v ->
            val vo = v as? JsonObject ?: return@mapNotNull null
            val id = vo.texte("id") ?: return@mapNotNull null
            VoyageChoix(id, vo.texte("reference") ?: id, vo.texte("etat"), vo.texte("date_prevue"))
        }
        return ListesTerrain(
            serveurLeMs = o.instant("serveur_le"),
            recueLeMs = recueLeMs,
            immatriculation = (o["vehicule"] as? JsonObject)?.texte("immatriculation"),
            causesImmobilisation = choix("causes_immobilisation"),
            unitesCompteur = choix("unites_compteur"),
            momentsReleve = choix("moments_releve"),
            unitesPoids = choix("unites_poids"),
            voyages = voyages,
            vehiculeType = (o["vehicule"] as? JsonObject)?.texte("type"),
            // Champ absent (serveur anterieur a D-217) : null, jamais une liste vide inventee.
            pointsControleDepart = (o["points_controle_depart"] as? JsonArray)?.let(::pointsControle),
            controleDepartExige = o.booleen("controle_depart_exige") ?: false,
            // D-232, D-234 : champs absents d'un serveur anterieur -> null, jamais inventes.
            defautsOuverts = (o["defauts_ouverts"] as? JsonArray)?.let(::defauts),
            derniereReleve = (o["derniere_releve"] as? JsonObject)?.let(::releve),
            derniereReleveFournie = o.containsKey("derniere_releve"),
            niveauxCarburant = choix("niveaux_carburant"),
            messagesCourts = (o["messages_courts"] as? JsonArray)?.let { choix("messages_courts") },
            positionsPneus = (o["positions_pneus"] as? JsonObject)?.let(::positionsPneus),
        )
    }

    /** Defauts ouverts du camion (`terrain_defauts_ouverts`, D-232). */
    fun defauts(a: JsonArray): List<DefautOuvert> = a.mapNotNull { e ->
        val d = e as? JsonObject ?: return@mapNotNull null
        val id = d.texte("id") ?: return@mapNotNull null
        DefautOuvert(id, d.texte("libelle") ?: "Defaut", d.booleen("bloquant") ?: false, d.texte("observation"),
            d.instant("constate_le"), d.texte("derniere_observation"), d.instant("dernier_constat_le"), d.entier("nb_constats"))
    }

    /** Releve de passation (`terrain_derniere_releve`, D-232). */
    fun releve(o: JsonObject): ReleveServeur {
        val c = o["compteur"] as? JsonObject
        return ReleveServeur(
            id = o.texte("id"),
            captureLeMs = o.instant("capture_le"),
            chauffeurNom = (o["chauffeur"] as? JsonObject)?.texte("nom"),
            compteur = c?.decimal("valeur"),
            uniteCompteur = c?.texte("unite"),
            niveauCarburant = o.texte("niveau_carburant"),
            defautsConstates = (o["defauts_constates"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull },
            remarque = o.texte("remarque"),
            incoherences = (o["incoherences"] as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull },
        )
    }

    /** Lecture `appareil_derniere_releve` (D-232). */
    fun lectureReleve(e: JsonElement?, recueLeMs: Long): LectureReleve? {
        val o = e as? JsonObject ?: return null
        if (!o.containsKey("derniere_releve")) return null
        return LectureReleve(
            serveurLeMs = o.instant("serveur_le"),
            recueLeMs = recueLeMs,
            derniere = (o["derniere_releve"] as? JsonObject)?.let(::releve),
            defautsOuverts = (o["defauts_ouverts"] as? JsonArray)?.let(::defauts).orEmpty(),
        )
    }

    /** Plan d'essieux du camion (`terrain_positions_pneus`, D-234). */
    fun positionsPneus(o: JsonObject): PositionsPneus = PositionsPneus(
        configuration = o.texte("configuration"),
        positions = (o["positions"] as? JsonArray).orEmpty().mapNotNull { e ->
            val p = e as? JsonObject ?: return@mapNotNull null
            val code = p.texte("code") ?: return@mapNotNull null
            PositionPneu(code, p.texte("libelle") ?: code, p.entier("essieu"), p.texte("cote"), p.texte("rang"), p.booleen("secours") ?: false)
        },
        note = o.texte("note"),
    )

    /** Lecture `appareil_codes_arret` (D-231) : codes declarables et arret en cours du camion. */
    fun codesArret(e: JsonElement?, recueLeMs: Long): LectureCodesArret? {
        val o = e as? JsonObject ?: return null
        val codes = o["codes"] as? JsonArray ?: return null
        return LectureCodesArret(
            serveurLeMs = o.instant("serveur_le"),
            recueLeMs = recueLeMs,
            codes = codes.mapNotNull { c ->
                val co = c as? JsonObject ?: return@mapNotNull null
                val code = co.texte("code") ?: return@mapNotNull null
                CodeArret(code, co.texte("libelle") ?: code, co.texte("classe"))
            },
            arretOuvert = (o["arret_ouvert"] as? JsonObject)?.let { a ->
                ArretServeur(a.texte("evenement_id"), a.texte("code"), a.texte("libelle"), a.instant("debut_le"), a.texte("client_id"))
            },
        )
    }

    /** Points de controle avant depart (`terrain_points_controle_depart`, D-217). */
    fun pointsControle(a: JsonArray): List<PointControle> = a.mapNotNull { e ->
        val p = e as? JsonObject ?: return@mapNotNull null
        val id = p.texte("id") ?: return@mapNotNull null
        PointControle(id, p.texte("libelle") ?: id, p.texte("categorie"), p.booleen("bloquant") ?: false, p.entier("ordre"))
    }

    /** Lecture `appareil_points_controle_depart` (D-217, contrat 7.3). */
    fun lecturePointsControle(e: JsonElement?, recueLeMs: Long): LecturePointsControle? {
        val o = e as? JsonObject ?: return null
        val points = o["points"] as? JsonArray ?: return null
        val dernier = (o["dernier_controle_du_jour"] as? JsonObject)?.let { d ->
            DernierControle(d.texte("id"), d.instant("effectue_le"), d.texte("resultat"), d.texte("source"))
        }
        return LecturePointsControle(
            serveurLeMs = o.instant("serveur_le"),
            recueLeMs = recueLeMs,
            vehiculeType = (o["vehicule"] as? JsonObject)?.texte("type"),
            exige = o.booleen("controle_depart_exige") ?: false,
            points = pointsControle(points),
            dernierDuJour = dernier,
            defautsOuverts = (o["defauts_ouverts"] as? JsonArray)?.let(::defauts),
        )
    }

    fun piece(e: JsonElement?): PieceEnregistree? {
        val o = ligne(e) ?: return null
        val id = o.texte("id") ?: return null
        val chemin = o.texte("chemin") ?: return null
        return PieceEnregistree(id, chemin, o.texte("bucket") ?: "pieces", o.texte("statut"))
    }

    /** Corps d'erreur PostgREST (`code`, `message`), GoTrue ou stockage (`statusCode`, `error`). */
    fun erreur(http: Int, texte: String): ResultatApi.Echec {
        val o = try { json.parseToJsonElement(texte) as? JsonObject } catch (e: Exception) { null }
        val code = o?.texte("code") ?: o?.texte("error_code") ?: o?.texte("error")
        val message = o?.texte("message") ?: o?.texte("msg") ?: o?.texte("error_description") ?: "Erreur HTTP $http"
        return ResultatApi.Echec(http, code, message)
    }

    fun instantMs(iso: String): Long? = try {
        Instant.parse(iso).toEpochMilli()
    } catch (e: Exception) {
        // PostgREST renvoie timestamptz avec decalage (+00:00).
        try { OffsetDateTime.parse(iso).toInstant().toEpochMilli() } catch (e2: Exception) { null }
    }

    private fun JsonObject.texte(cle: String): String? = (this[cle] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
    private fun JsonObject.entier(cle: String): Int? = (this[cle] as? JsonPrimitive)?.intOrNull
    private fun JsonObject.long(cle: String): Long? = (this[cle] as? JsonPrimitive)?.longOrNull
    private fun JsonObject.decimal(cle: String): Double? = (this[cle] as? JsonPrimitive)?.doubleOrNull
    private fun JsonObject.booleen(cle: String): Boolean? = (this[cle] as? JsonPrimitive)?.booleanOrNull
    private fun JsonObject.instant(cle: String): Long? = texte(cle)?.let(::instantMs)
}
