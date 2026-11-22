package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.AccuseLot
import java.io.File

/**
 * Couche reseau isolee : l'application ne parle au serveur qu'a travers cette interface.
 * Les noms de routes et de fonctions sont regroupes dans [Routes].
 * Contrats : docs/SIGTB_API_CONTRACTS.md. Toutes les routes sont authentifiees par le jeton
 * d'appareil (aucun e-mail ni mot de passe de chauffeur, decision du proprietaire du 2026-11-22).
 */
interface ApiTerrain {
    suspend fun echangerInvitation(code: String, inventaire: Inventaire): ResultatApi<Activation>
    suspend fun authentifier(identite: IdentiteAppareil): ResultatApi<EtatAppareil>
    suspend fun renouvelerJeton(identite: IdentiteAppareil): ResultatApi<JetonRenouvele>
    suspend fun configuration(identite: IdentiteAppareil): ResultatApi<ConfigurationAppareil>
    suspend fun diagnostic(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit>
    suspend fun envoyerPositions(identite: IdentiteAppareil, lot: LotPositions): ResultatApi<AccuseLot>

    suspend fun chauffeursAffectes(identite: IdentiteAppareil): ResultatApi<List<ChauffeurAffecte>>
    suspend fun ouvrirService(identite: IdentiteAppareil, driverId: String, code: String): ResultatApi<ServiceChauffeur>
    suspend fun fermerService(identite: IdentiteAppareil): ResultatApi<Unit>

    suspend fun synchroniser(identite: IdentiteAppareil, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>>

    suspend fun enregistrerPiece(identite: IdentiteAppareil, piece: DemandePiece): ResultatApi<PieceEnregistree>
    suspend fun televerserPiece(identite: IdentiteAppareil, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit>
    suspend fun confirmerPiece(identite: IdentiteAppareil, pieceId: String): ResultatApi<Unit>
}

sealed class ResultatApi<out T> {
    data class Succes<T>(val valeur: T) : ResultatApi<T>()
    /** `http` nul : echec reseau (aucune reponse). `code` : code du corps d'erreur (SQLSTATE pour les RPC). */
    data class Echec(val http: Int?, val code: String?, val message: String) : ResultatApi<Nothing>()
}

data class IdentiteAppareil(val appareilId: String, val jeton: String)

data class Inventaire(
    /** ANDROID_ID : stable pour une meme cle de signature, sert d'identifiant materiel (contrats 3.2). */
    val identifiantMateriel: String,
    val modele: String,
    val numeroSerie: String?,
    val versionAndroid: String,
    val versionApp: String,
)

data class Activation(val appareilId: String, val jeton: String, val jetonExpireMs: Long?)

data class EtatAppareil(
    val appareilId: String?,
    val statut: String?,
    val vehicleId: String?,
    val immatriculation: String?,
    val jetonExpireMs: Long?,
)

data class JetonRenouvele(val jeton: String, val jetonExpireMs: Long?)

/** Configuration Edge (lot 5) : frequences, taille de lot, version minimale, et service si fourni. */
data class ConfigurationAppareil(
    val mouvementS: Int?,
    val lentS: Int?,
    val arretS: Int?,
    val immobilisationS: Int?,
    val lotMax: Int?,
    val versionMin: String?,
    val serveurLeMs: Long?,
    val service: ServiceChauffeur?,
)

data class Sante(
    val batteriePct: Int?,
    val versionAndroid: String,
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

data class ChauffeurAffecte(val driverId: String, val nom: String)

/** Objet `service` (contrats 3.7) : etat de service D-151 du camion de la tablette. */
data class ServiceChauffeur(
    val enService: Boolean?,
    val sessionId: String?,
    val driverId: String?,
    val chauffeurNom: String?,
    val posteLibelle: String?,
    val noteInformationSignee: Boolean?,
    val finPrevueMs: Long?,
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
