package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.EtapeEnAttente
import gn.sigtb.terrain.coeur.EtapeRejetee
import gn.sigtb.terrain.coeur.ConsigneChauffeur
import gn.sigtb.terrain.coeur.MissionVoyage
import gn.sigtb.terrain.coeur.VoyageSuivant

import gn.sigtb.terrain.coeur.AccuseLot
import gn.sigtb.terrain.coeur.ListesTerrain
import java.io.File

/**
 * Couche reseau isolee : l'application ne parle au serveur qu'a travers cette interface.
 * Les noms de fonctions sont regroupes dans [Routes], l'analyse des reponses dans
 * [AnalyseReponses]. Contrats : docs/SIGTB_API_CONTRACTS.md. Toutes les routes sont
 * authentifiees par le jeton d'appareil (aucune session de chauffeur, D-157).
 */
interface ApiTerrain {
    suspend fun echangerInvitation(code: String, inventaire: Inventaire): ResultatApi<Activation>
    suspend fun authentifier(identite: IdentiteAppareil): ResultatApi<EtatAppareil>
    suspend fun renouvelerJeton(identite: IdentiteAppareil): ResultatApi<JetonRenouvele>
    suspend fun diagnostic(identite: IdentiteAppareil, sante: Sante): ResultatApi<Unit>
    suspend fun parametresGps(identite: IdentiteAppareil): ResultatApi<ParametresGps>
    suspend fun envoyerPositions(identite: IdentiteAppareil, lot: LotPositions): ResultatApi<AccuseLot>

    suspend fun chauffeursAffectes(identite: IdentiteAppareil): ResultatApi<List<ChauffeurAffecte>>
    suspend fun ouvrirService(identite: IdentiteAppareil, driverId: String, code: String): ResultatApi<ServiceChauffeur>
    suspend fun fermerService(identite: IdentiteAppareil): ResultatApi<ServiceChauffeur>
    suspend fun etatService(identite: IdentiteAppareil): ResultatApi<ServiceChauffeur>

    suspend fun synchroniser(identite: IdentiteAppareil, operations: List<OperationTerrain>): ResultatApi<List<ReponseOperation>>

    suspend fun enregistrerPiece(identite: IdentiteAppareil, piece: DemandePiece): ResultatApi<PieceEnregistree>
    suspend fun televerserPiece(identite: IdentiteAppareil, cheminServeur: String, fichier: File, typeMime: String): ResultatApi<Unit>
    suspend fun confirmerPiece(identite: IdentiteAppareil, pieceId: String): ResultatApi<Unit>

    /** Listes de choix des saisies structurees (`appareil_listes_terrain`, D-221). */
    suspend fun listesTerrain(identite: IdentiteAppareil): ResultatApi<ListesTerrain>

    /** Points du controle avant depart et dernier controle du jour (`appareil_points_controle_depart`, D-217). */
    suspend fun pointsControleDepart(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LecturePointsControle>

    /** Codes d'arret declarables et arret en cours du camion (`appareil_codes_arret`, D-231). */
    suspend fun codesArret(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LectureCodesArret>

    /** Derniere releve de passation et defauts ouverts du camion (`appareil_derniere_releve`, D-232). */
    suspend fun derniereReleve(identite: IdentiteAppareil): ResultatApi<gn.sigtb.terrain.coeur.LectureReleve>

    /** Fiche de la version publiee (`/telechargements/sigtb-terrain.json`, D-207) : texte brut, sans jeton. */
    suspend fun ficheMiseAJour(): ResultatApi<String>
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

/** Sous-ensemble de `gps_parametres()` utile a la tablette ; null = non fourni. */
data class ParametresGps(val arretKmh: Double?, val precisionImpreciseM: Float?, val serveurLeMs: Long?)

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

/** Objet `service` (gps_objet_service, D-157) : etat de service de la tablette. */
data class ServiceChauffeur(
    val enService: Boolean?,
    /** Session de service ouverte sur la tablette ; null = aucun service ouvert. */
    val sessionId: String?,
    val collecteAutorisee: Boolean?,
    val driverId: String?,
    val chauffeurNom: String?,
    val vehicleId: String?,
    val immatriculation: String?,
    val posteLibelle: String?,
    val noteInformationSignee: Boolean?,
    val finPrevueMs: Long?,
    val tripIdEnCours: String?,
    val serveurLeMs: Long?,
    // D-213 : voyage engage et etapes declarees (absents d'un serveur anterieur : valeurs nulles).
    val tripReference: String? = null,
    val tripEtat: String? = null,
    val etapesEnAttente: List<EtapeEnAttente> = emptyList(),
    val derniereEtapeRejetee: EtapeRejetee? = null,
    // D-215 : mission detaillee, voyages suivants du poste, consignes du dispatch (absents d'un
    // serveur anterieur : valeurs nulles ou listes vides).
    val mission: MissionVoyage? = null,
    val voyagesSuivants: List<VoyageSuivant> = emptyList(),
    val consignes: List<ConsigneChauffeur> = emptyList(),
)

/**
 * Operation de la porte `appareil_synchroniser` ; `params` deja serialises en JSON.
 * `corrigeClientId` : saisie refusee que cette operation corrige (D-210), sinon null.
 */
data class OperationTerrain(
    val clientId: String,
    val fonction: String,
    val captureLe: String,
    val paramsJson: String,
    val corrigeClientId: String? = null,
)

data class ReponseOperation(
    val clientId: String?,
    val statut: String?,
    val statutOrigine: String?,
    val reessayable: Boolean,
    val objetId: String?,
    val message: String?,
    /** Code de l'accuse (SQLSTATE, operation_interdite, correction_invalide...). */
    val code: String? = null,
)

data class DemandePiece(
    val evenementId: String,
    val nom: String,
    val typeMime: String,
    val taille: Long,
    val sha256: String,
)

data class PieceEnregistree(val id: String, val chemin: String, val bucket: String, val statut: String?)
