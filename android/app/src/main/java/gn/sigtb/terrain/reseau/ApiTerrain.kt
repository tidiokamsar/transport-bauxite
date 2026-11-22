package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.AccuseLot
import java.io.File

/**
 * Couche reseau isolee : l'application ne parle au serveur qu'a travers cette interface.
 * Les noms de routes et de fonctions sont regroupes dans [Routes] ; quand les lots 2 et 5
 * du serveur fixeront leurs noms definitifs, seuls [Routes] et [ApiTerrainHttp] changent.
 * Contrats : docs/SIGTB_API_CONTRACTS.md.
 */
interface ApiTerrain {
    suspend fun activer(code: String, inventaire: Inventaire): ResultatApi<Activation>
    suspend fun configuration(identite: IdentiteAppareil): ResultatApi<ConfigurationAppareil>
    suspend fun envoyerSante(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit>
    suspend fun envoyerPositions(identite: IdentiteAppareil, lot: LotPositions): ResultatApi<AccuseLot>

    suspend fun connecterChauffeur(identifiant: String, motDePasse: String): ResultatApi<SessionChauffeur>
    suspend fun rafraichirSession(jetonRafraichissement: String): ResultatApi<SessionChauffeur>
    suspend fun ouvrirSessionTerrain(jwt: String, appareilId: String): ResultatApi<SessionTerrain>
    suspend fun synchroniser(jwt: String, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>>

    suspend fun enregistrerPiece(jwt: String, piece: DemandePiece): ResultatApi<PieceEnregistree>
    suspend fun televerserPiece(jwt: String, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit>
    suspend fun confirmerPiece(jwt: String, pieceId: String): ResultatApi<Unit>
}

sealed class ResultatApi<out T> {
    data class Succes<T>(val valeur: T) : ResultatApi<T>()
    /** `http` nul : echec reseau (aucune reponse). `code` : code du corps d'erreur (contrats, section 12). */
    data class Echec(val http: Int?, val code: String?, val message: String) : ResultatApi<Nothing>()
}

data class IdentiteAppareil(val appareilId: String, val jeton: String)

data class Inventaire(
    val fabricant: String,
    val modele: String,
    val numeroSerie: String?,
    val versionOs: String,
    val versionApp: String,
)

data class Activation(val appareilId: String, val jeton: String, val etat: String)

data class ConfigurationAppareil(
    val appareilId: String?,
    val etat: String?,
    val vehicleId: String?,
    val immatriculation: String?,
    val mouvementS: Int?,
    val lentS: Int?,
    val arretS: Int?,
    val immobilisationS: Int?,
    val lotMax: Int?,
    val versionMin: String?,
    val serveurLeMs: Long?,
    // Proposition D-153 (contrats 3.4, a confirmer par le lot 2) : etat de service D-151.
    val enService: Boolean?,
    val posteLibelle: String?,
    val chauffeurNom: String?,
    val noteInformationSignee: Boolean?,
    val finPrevueMs: Long?,
)

data class Sante(
    val captureLe: String,
    val batteriePct: Int?,
    val gpsActif: Boolean,
    val reseau: String,
    val fileEnAttente: Int,
    val versionApp: String,
    val derniereErreur: String?,
)

data class PositionEnvoyee(
    val sequence: Long,
    val clientId: String,
    val captureLe: String,
    val latitude: Double,
    val longitude: Double,
    val precisionM: Float?,
    val vitesseKmh: Double?,
    val capDeg: Float?,
    val altitudeM: Double?,
    val fournisseur: String,
    val drapeaux: List<String>,
)

data class LotPositions(val lotClientId: String, val envoyeLe: String, val positions: List<PositionEnvoyee>)

data class SessionChauffeur(
    val jetonAcces: String,
    val jetonRafraichissement: String,
    val expireDansS: Long,
    val utilisateurId: String?,
)

data class SessionTerrain(
    val sessionTerrainId: String?,
    val vehicleId: String?,
    val driverId: String?,
    val posteId: String?,
    val tripIdEnCours: String?,
)

/** Operation de la porte `synchroniser_saisies_mobile` ; `params` deja serialises en JSON. */
data class OperationTerrain(
    val clientId: String,
    val fonction: String,
    val captureLe: String,
    val paramsJson: String,
)

data class ReponseOperation(val clientId: String?, val statut: String?, val objetId: String?, val message: String?)

data class DemandePiece(
    val objetType: String,
    val objetId: String,
    val nom: String,
    val typeMime: String,
    val taille: Long,
    val sha256: String,
)

data class PieceEnregistree(val id: String, val chemin: String, val bucket: String)
