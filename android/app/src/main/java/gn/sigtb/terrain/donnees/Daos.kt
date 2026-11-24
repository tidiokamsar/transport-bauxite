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
abstract class DeclarationDao {

    @Insert(onConflict = OnConflictStrategy.ABORT)
    abstract suspend fun inserer(d: DeclarationLocale)

    @Insert(onConflict = OnConflictStrategy.ABORT)
    abstract suspend fun insererPhoto(p: PhotoLocale)

    /** Declaration et ses photos ecrites ensemble : aucune photo orpheline apres une coupure. */
    @Transaction
    open suspend fun insererAvecPhotos(d: DeclarationLocale, photos: List<PhotoLocale>) {
        inserer(d)
        photos.forEach { insererPhoto(it) }
    }

    @Query("SELECT * FROM declarations WHERE statut = 'en_attente' ORDER BY capture_le LIMIT :n")
    abstract suspend fun enAttente(n: Int): List<DeclarationLocale>

    @Query("SELECT * FROM declarations WHERE statut = 'pieces_en_attente' ORDER BY capture_le")
    abstract suspend fun piecesEnAttente(): List<DeclarationLocale>

    @Query("SELECT * FROM photos WHERE declaration_client_id = :declaration")
    abstract suspend fun photosDe(declaration: String): List<PhotoLocale>

    @Query("UPDATE declarations SET statut = :statut, motif = :motif, objet_serveur_id = COALESCE(:objet, objet_serveur_id), tentatives = tentatives + 1, derniere_tentative_le = :le WHERE client_id = :clientId")
    abstract suspend fun majStatut(clientId: String, statut: String, motif: String?, objet: String?, le: Long)

    @Query("UPDATE declarations SET tentatives = tentatives + 1, derniere_tentative_le = :le, motif = :motif WHERE client_id = :clientId")
    abstract suspend fun noterTentative(clientId: String, motif: String?, le: Long)

    @Query("UPDATE declarations SET code_refus = :code WHERE client_id = :clientId")
    abstract suspend fun noterCodeRefus(clientId: String, code: String?)

    @Query("UPDATE photos SET statut = :statut, piece_id = COALESCE(:pieceId, piece_id), chemin_serveur = COALESCE(:chemin, chemin_serveur), motif = :motif WHERE client_id = :clientId")
    abstract suspend fun majPhoto(clientId: String, statut: String, pieceId: String?, chemin: String?, motif: String?)

    @Query("SELECT * FROM declarations ORDER BY capture_le DESC LIMIT 60")
    abstract fun recentes(): Flow<List<DeclarationLocale>>

    @Query("SELECT * FROM declarations WHERE client_id = :clientId")
    abstract suspend fun parId(clientId: String): DeclarationLocale?

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('en_attente', 'pieces_en_attente')")
    abstract fun compterEnAttente(): Flow<Int>

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('en_attente', 'pieces_en_attente')")
    abstract suspend fun compterEnAttenteMaintenant(): Int

    @Query("SELECT COUNT(*) FROM declarations WHERE statut IN ('a_arbitrer', 'erreur_definitive')")
    abstract fun compterEnErreur(): Flow<Int>

    @Query("UPDATE declarations SET statut = 'remplacee', remplacee_par = :correction WHERE client_id = :origine AND statut IN ('erreur_definitive', 'a_arbitrer') AND objet_serveur_id IS NULL AND remplacee_par IS NULL")
    abstract suspend fun marquerRemplacee(origine: String, correction: String): Int

    /**
     * Correction (D-210) : la nouvelle saisie et ses photos sont ecrites, puis l'originale passe a
     * « remplacee », dans une seule transaction. Si l'originale n'est plus corrigeable (deja
     * corrigee, acceptee entre-temps), la transaction est annulee : rien n'est ecrit.
     */
    @Transaction
    open suspend fun insererCorrection(correction: DeclarationLocale, photos: List<PhotoLocale>) {
        val origine = requireNotNull(correction.corrigeClientId) { "Correction sans saisie d'origine" }
        inserer(correction)
        photos.forEach { insererPhoto(it) }
        check(marquerRemplacee(origine, correction.clientId) == 1) { "Saisie d'origine non corrigeable" }
    }
}

