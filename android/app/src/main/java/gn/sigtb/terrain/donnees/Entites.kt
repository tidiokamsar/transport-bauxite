package gn.sigtb.terrain.donnees

import androidx.room.ColumnInfo
import androidx.room.Entity
import androidx.room.Index
import androidx.room.PrimaryKey

/**
 * Position en file. `sequence` est la cle auto-incrementee (AUTOINCREMENT SQLite) : croissante,
 * jamais reutilisee, elle sert de `sequence` d'idempotence du contrat (section 4).
 * Une ligne n'est supprimee qu'apres l'accuse du serveur ; une ligne rejetee est conservee.
 */
@Entity(
    tableName = "positions",
    indices = [Index("statut", "appareil_id"), Index("lot_client_id")],
)
data class PositionLocale(
    @PrimaryKey(autoGenerate = true) val sequence: Long = 0,
    @ColumnInfo(name = "client_id") val clientId: String,
    @ColumnInfo(name = "appareil_id") val appareilId: String,
    @ColumnInfo(name = "capture_le") val captureLe: Long,
    val latitude: Double,
    val longitude: Double,
    @ColumnInfo(name = "precision_m") val precisionM: Float?,
    @ColumnInfo(name = "vitesse_kmh") val vitesseKmh: Double?,
    @ColumnInfo(name = "cap_deg") val capDeg: Float?,
    @ColumnInfo(name = "altitude_m") val altitudeM: Double?,
    val fournisseur: String,
    /** Drapeaux locaux separes par des virgules (Drapeau.code). */
    val drapeaux: String,
    @ColumnInfo(name = "enregistree_le") val enregistreeLe: Long,
    @ColumnInfo(name = "lot_client_id") val lotClientId: String? = null,
    val statut: String,
    @ColumnInfo(name = "motif_rejet") val motifRejet: String? = null,
)

@Entity(tableName = "declarations", indices = [Index("statut")])
data class DeclarationLocale(
    @PrimaryKey @ColumnInfo(name = "client_id") val clientId: String,
    @ColumnInfo(name = "appareil_id") val appareilId: String,
    val type: String,
    val observation: String?,
    @ColumnInfo(name = "capture_le") val captureLe: Long,
    val latitude: Double?,
    val longitude: Double?,
    @ColumnInfo(name = "position_capture_le") val positionCaptureLe: Long?,
    @ColumnInfo(name = "vehicle_id") val vehicleId: String?,
    @ColumnInfo(name = "trip_id") val tripId: String?,
    /** Chauffeur dont le service etait ouvert sur la tablette a la declaration (contrats 3.7). */
    @ColumnInfo(name = "driver_id") val driverId: String? = null,
    val statut: String,
    val motif: String? = null,
    /** Identifiant de l'objet cree cote serveur (resultat.id), cible des photos. */
    @ColumnInfo(name = "objet_serveur_id") val objetServeurId: String? = null,
    val tentatives: Int = 0,
    @ColumnInfo(name = "derniere_tentative_le") val derniereTentativeLe: Long? = null,
    /** Valeurs saisies (JSON) d'une saisie structuree (TypeSaisie, D-221) ; null pour une declaration simple. */
    val valeurs: String? = null,
    /** Saisie refusee que celle-ci corrige (D-210) ; envoye en `corrige_client_id`. */
    @ColumnInfo(name = "corrige_client_id") val corrigeClientId: String? = null,
    /** Correction qui remplace cette saisie refusee ; l'originale reste conservee. */
    @ColumnInfo(name = "remplacee_par") val remplaceePar: String? = null,
    /** Code de l'accuse du serveur (SQLSTATE ou code de la porte) pour une saisie refusee. */
    @ColumnInfo(name = "code_refus") val codeRefus: String? = null,
)

@Entity(tableName = "photos", indices = [Index("declaration_client_id"), Index("statut")])
data class PhotoLocale(
    @PrimaryKey @ColumnInfo(name = "client_id") val clientId: String,
    @ColumnInfo(name = "declaration_client_id") val declarationClientId: String,
    @ColumnInfo(name = "chemin_fichier") val cheminFichier: String,
    val sha256: String,
    val taille: Long,
    @ColumnInfo(name = "type_mime") val typeMime: String,
    val statut: String,
    @ColumnInfo(name = "piece_id") val pieceId: String? = null,
    @ColumnInfo(name = "chemin_serveur") val cheminServeur: String? = null,
    val motif: String? = null,
)
