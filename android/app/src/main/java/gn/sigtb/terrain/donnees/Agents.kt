package gn.sigtb.terrain.donnees

import androidx.room.ColumnInfo
import androidx.room.Dao
import androidx.room.Entity
import androidx.room.Index
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

/**
 * Agent deja connecte en ligne sur cette tablette (R6, D-283). Aucun secret ici : jetons et
 * empreinte du code de deverrouillage sont dans le coffre (Keystore). Le role, le site et les
 * modules sont une copie datee de ce que le serveur a renvoye, pour l'affichage seulement.
 */
@Entity(tableName = "agents", indices = [Index(value = ["email"], unique = true)])
data class AgentLocal(
    @PrimaryKey val id: String,
    val email: String,
    val nom: String?,
    val role: String?,
    @ColumnInfo(name = "site_id") val siteId: String?,
    /** Modules en ecriture (mes_modules_ecriture), separes par des virgules ; null : jamais lus. */
    @ColumnInfo(name = "modules_ecriture") val modulesEcriture: String?,
    /** Modules en lecture (mes_modules_lecture), separes par des virgules ; null : jamais lus. */
    @ColumnInfo(name = "modules_lecture") val modulesLecture: String?,
    @ColumnInfo(name = "modules_lus_le") val modulesLusLe: Long?,
    @ColumnInfo(name = "premiere_connexion_le") val premiereConnexionLe: Long,
    @ColumnInfo(name = "derniere_connexion_le") val derniereConnexionLe: Long,
    @ColumnInfo(name = "essais_code") val essaisCode: Int = 0,
    /** Code trop de fois faux, ou jeton de renouvellement refuse : connexion en ligne exigee. */
    @ColumnInfo(name = "reconnexion_requise") val reconnexionRequise: Boolean = false,
)

/**
 * Saisie d'un agent, en file puis en historique. `auteur` est fixe a la creation et ne change
 * jamais : la saisie ne part qu'avec un jeton de cet auteur (RegleEnvoi). `client_id` et les
 * arguments (dont l'identifiant interne de l'objet) sont fixes a la creation : un renvoi est
 * reconnu par le serveur (idempotence par auteur et client_id).
 */
@Entity(tableName = "saisies_agent", indices = [Index("auteur", "statut"), Index("statut")])
data class SaisieAgent(
    @PrimaryKey @ColumnInfo(name = "client_id") val clientId: String,
    val auteur: String,
    val geste: String,
    val fonction: String,
    /** Libelle court pour l'historique (type, engin). */
    val resume: String,
    /** Arguments JSON de la fonction serveur. */
    val args: String,
    @ColumnInfo(name = "capture_le") val captureLe: Long,
    /** StatutHistorique.code */
    val statut: String,
    val code: String? = null,
    val motif: String? = null,
    @ColumnInfo(name = "objet_id") val objetId: String? = null,
    val tentatives: Int = 0,
    @ColumnInfo(name = "transmis_le") val transmisLe: Long? = null,
    @ColumnInfo(name = "accuse_le") val accuseLe: Long? = null,
)

@Dao
interface AgentDao {
    @Query("SELECT * FROM agents ORDER BY derniere_connexion_le DESC")
    fun observer(): Flow<List<AgentLocal>>

    @Query("SELECT * FROM agents ORDER BY derniere_connexion_le DESC")
    suspend fun tous(): List<AgentLocal>

    @Query("SELECT * FROM agents WHERE id = :id")
    suspend fun parId(id: String): AgentLocal?

    @Query("SELECT * FROM agents WHERE email = :email")
    suspend fun parEmail(email: String): AgentLocal?

    @Upsert
    suspend fun enregistrer(agent: AgentLocal)

    @Query("UPDATE agents SET essais_code = :essais, reconnexion_requise = :reconnexion WHERE id = :id")
    suspend fun majEssais(id: String, essais: Int, reconnexion: Boolean)

    @Query("UPDATE agents SET reconnexion_requise = 1 WHERE id = :id")
    suspend fun exigerReconnexion(id: String)
}

@Dao
interface SaisieAgentDao {
    @Insert(onConflict = OnConflictStrategy.ABORT)
    suspend fun inserer(s: SaisieAgent)

    @Query("SELECT * FROM saisies_agent WHERE auteur = :auteur ORDER BY capture_le DESC LIMIT :max")
    fun observerDe(auteur: String, max: Int = 200): Flow<List<SaisieAgent>>

    /**
     * File d'envoi lue par pages dans l'ordre global de capture : `max` saisies apres le curseur
     * (heure de capture, puis client_id). Une page ne relit jamais la precedente : une tete de file
     * qui ne peut pas partir (reconnexion, saisie illisible) n'affame pas la suite.
     */
    @Query("SELECT * FROM saisies_agent WHERE statut IN ('en_attente', 'transmis') AND (capture_le > :apresLe OR (capture_le = :apresLe AND client_id > :apresId)) ORDER BY capture_le, client_id LIMIT :max")
    suspend fun enFile(apresLe: Long = Long.MIN_VALUE, apresId: String = "", max: Int = 500): List<SaisieAgent>

    @Query("SELECT * FROM saisies_agent WHERE client_id IN (:ids)")
    suspend fun parIds(ids: List<String>): List<SaisieAgent>

    @Query("SELECT count(*) FROM saisies_agent WHERE auteur = :auteur AND statut IN ('en_attente', 'transmis')")
    fun compterEnFile(auteur: String): Flow<Int>

    @Query("UPDATE saisies_agent SET statut = 'transmis', transmis_le = :le, tentatives = tentatives + 1 WHERE client_id IN (:ids) AND statut IN ('en_attente', 'transmis')")
    suspend fun marquerTransmis(ids: List<String>, le: Long)

    @Query("UPDATE saisies_agent SET statut = :statut, code = :code, motif = :motif, objet_id = coalesce(:objetId, objet_id), accuse_le = :le WHERE client_id = :clientId AND statut IN ('en_attente', 'transmis')")
    suspend fun appliquerAccuse(clientId: String, statut: String, code: String?, motif: String?, objetId: String?, le: Long)

    @Query("UPDATE saisies_agent SET statut = 'en_attente', motif = :motif WHERE client_id IN (:ids) AND statut = 'transmis'")
    suspend fun remettreEnAttente(ids: List<String>, motif: String?)

    /** Saisies definitivement illisibles : sorties de la file, gardees telles quelles (jamais supprimees). */
    @Query("UPDATE saisies_agent SET statut = 'illisible' WHERE client_id IN (:ids) AND statut IN ('en_attente', 'transmis')")
    suspend fun marquerIllisibles(ids: List<String>)
}
