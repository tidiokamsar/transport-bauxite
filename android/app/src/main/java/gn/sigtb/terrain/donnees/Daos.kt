package gn.sigtb.terrain.donnees

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Transaction
import kotlinx.coroutines.flow.Flow
import java.util.UUID

@Dao
abstract class PositionDao {

    @Insert(onConflict = OnConflictStrategy.ABORT)
    abstract suspend fun inserer(p: PositionLocale): Long

    @Query("SELECT * FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil AND lot_client_id = :lot ORDER BY sequence")
    abstract suspend fun lignesDuLot(appareil: String, lot: String): List<PositionLocale>

    @Query("SELECT lot_client_id FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil AND lot_client_id IS NOT NULL ORDER BY sequence LIMIT 1")
    abstract suspend fun lotEnCours(appareil: String): String?

    @Query("SELECT sequence FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil AND lot_client_id IS NULL ORDER BY sequence LIMIT :n")
    abstract suspend fun prochainesSequences(appareil: String, n: Int): List<Long>

    @Query("UPDATE positions SET lot_client_id = :lot WHERE sequence IN (:sequences)")
    abstract suspend fun affecterLot(sequences: List<Long>, lot: String)

    @Query("DELETE FROM positions WHERE sequence IN (:sequences) AND statut = 'en_attente'")
    abstract suspend fun supprimer(sequences: List<Long>)

    @Query("UPDATE positions SET statut = 'rejetee', motif_rejet = :code, lot_client_id = NULL WHERE sequence = :sequence")
    abstract suspend fun rejeter(sequence: Long, code: String)

    @Query("UPDATE positions SET lot_client_id = NULL WHERE sequence IN (:sequences)")
    abstract suspend fun remettre(sequences: List<Long>)

    @Query("UPDATE positions SET lot_client_id = NULL WHERE lot_client_id = :lot")
    abstract suspend fun dissoudreLot(lot: String)

    /**
     * Lot a envoyer : le lot deja constitue s'il existe (renvoye a l'identique, meme
     * lot_client_id), sinon un nouveau lot des `taille` plus anciennes positions en attente.
     */
    @Transaction
    open suspend fun lotAEnvoyer(appareil: String, taille: Int): Pair<String, List<PositionLocale>>? {
        val existant = lotEnCours(appareil)
        if (existant != null) {
            val lignes = lignesDuLot(appareil, existant)
            if (lignes.size <= taille) return existant to lignes
            // Lot devenu trop grand (413) : dissous puis reconstitue a la nouvelle taille.
            dissoudreLot(existant)
        }
        val sequences = prochainesSequences(appareil, taille)
        if (sequences.isEmpty()) return null
        val lot = UUID.randomUUID().toString()
        affecterLot(sequences, lot)
        return lot to lignesDuLot(appareil, lot)
    }

    @Transaction
    open suspend fun appliquerAccuse(aSupprimer: List<Long>, aRejeter: Map<Long, String>, aRemettre: List<Long>) {
        aSupprimer.chunked(500).forEach { supprimer(it) }
        aRejeter.forEach { (s, code) -> rejeter(s, code) }
        aRemettre.chunked(500).forEach { remettre(it) }
    }

    @Query("UPDATE positions SET statut = 'rejetee', motif_rejet = :code, lot_client_id = NULL WHERE lot_client_id = :lot")
    abstract suspend fun rejeterLot(lot: String, code: String)

    @Query("SELECT COUNT(*) FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil")
    abstract fun compterEnAttente(appareil: String): Flow<Int>

    @Query("SELECT COUNT(*) FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil")
    abstract suspend fun compterEnAttenteMaintenant(appareil: String): Int

    @Query("SELECT COUNT(*) FROM positions WHERE statut = 'rejetee'")
    abstract fun compterRejetees(): Flow<Int>

    /** Positions d'un appareil precedent (revoque puis reenregistre) : non transmissibles. */
    @Query("SELECT COUNT(*) FROM positions WHERE statut = 'en_attente' AND appareil_id != :appareil")
    abstract fun compterAncienAppareil(appareil: String): Flow<Int>

    @Query("SELECT MIN(capture_le) FROM positions WHERE statut = 'en_attente' AND appareil_id = :appareil")
    abstract fun plusAncienneEnAttente(appareil: String): Flow<Long?>

    @Query("SELECT * FROM positions ORDER BY sequence DESC LIMIT 1")
    abstract suspend fun derniere(): PositionLocale?
}

@Dao
interface DeclarationDao {

    @Insert(onConflict = OnConflictStrategy.ABORT)
    suspend fun inserer(d: DeclarationLocale)

    @Insert(onConflict = OnConflictStrategy.ABORT)
    suspend fun insererPhoto(p: PhotoLocale)

    @Query("SELECT * FROM declarations WHERE statut = 'en_attente' ORDER BY capture_le LIMIT :n")
    suspend fun enAttente(n: Int): List<DeclarationLocale>

    @Query("SELECT * FROM declarations WHERE statut = 'pieces_en_attente' ORDER BY capture_le")
    suspend fun piecesEnAttente(): List<DeclarationLocale>

    @Query("SELECT * FROM photos WHERE declaration_client_id = :declaration")
    suspend fun photosDe(declaration: String): List<PhotoLocale>

    @Query("UPDATE declarations SET statut = :statut, motif = :motif, objet_serveur_id = COALESCE(:objet, objet_serveur_id), tentatives = tentatives + 1, derniere_tentative_le = :le WHERE client_id = :clientId")
    suspend fun majStatut(clientId: String, statut: String, motif: String?, objet: String?, le: Long)

    @Query("UPDATE declarations SET tentatives = tentatives + 1, derniere_tentative_le = :le, motif = :motif WHERE client_id = :clientId")
    suspend fun noterTentative(clientId: String, motif: String?, le: Long)

    @Query("UPDATE photos SET statut = :statut, piece_id = COALESCE(:pieceId, piece_id), chemin_serveur = COALESCE(:chemin, chemin_serveur), motif = :motif WHERE client_id = :clientId")
    suspend fun majPhoto(clientId: String, statut: String, pieceId: String?, chemin: String?, motif: String?)

    @Query("SELECT * FROM declarations ORDER BY capture_le DESC LIMIT 30")
    fun recentes(): Flow<List<DeclarationLocale>>

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('en_attente', 'pieces_en_attente')")
    fun compterEnAttente(): Flow<Int>

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('en_attente', 'pieces_en_attente')")
    suspend fun compterEnAttenteMaintenant(): Int

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('a_arbitrer', 'erreur_definitive')")
    fun compterEnErreur(): Flow<Int>
}
