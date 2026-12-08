package gn.sigtb.terrain.donnees

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.migration.Migration
import androidx.sqlite.db.SupportSQLiteDatabase

/**
 * File locale durable. Aucune migration destructive : `fallbackToDestructiveMigration` est
 * volontairement absent, une evolution du schema exige une migration ecrite (sinon des
 * positions non accusees seraient perdues et les sequences reutilisees). Une mise a jour de
 * l'application par-dessus (meme cle de signature) conserve la base : la migration l'adapte.
 */
@Database(
    entities = [PositionLocale::class, DeclarationLocale::class, PhotoLocale::class, AgentLocal::class, SaisieAgent::class],
    version = 3,
    exportSchema = true,
)
abstract class BaseTerrain : RoomDatabase() {
    abstract fun positions(): PositionDao
    abstract fun declarations(): DeclarationDao
    abstract fun agents(): AgentDao
    abstract fun saisiesAgent(): SaisieAgentDao

    companion object {
        /** Version 1 -> 2 (D-221) : saisies structurees et correction liee, colonnes ajoutees seulement. */
        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                MigrationsBase.SQL_1_2.forEach { db.execSQL(it) }
            }
        }

        /**
         * Version 2 -> 3 (R6, D-283) : agents de la tablette et leurs saisies, tables ajoutees
         * seulement. Les tables du mode camion (positions, declarations, photos) restent telles
         * quelles : leurs lignes sont conservees et affichees comme anciennes saisies de la
         * tablette, jamais rattachees a un agent (elles n'ont pas d'auteur).
         */
        val MIGRATION_2_3 = object : Migration(2, 3) {
            override fun migrate(db: SupportSQLiteDatabase) {
                MigrationsBase.SQL_2_3.forEach { db.execSQL(it) }
            }
        }

        fun ouvrir(context: Context): BaseTerrain =
            Room.databaseBuilder(context.applicationContext, BaseTerrain::class.java, "sigtb_terrain.db")
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                .addMigrations(MIGRATION_1_2, MIGRATION_2_3)
                .build()
    }
}

/** Ordres SQL des migrations, sans Android (verifies sous JVM contre les schemas exportes). */
object MigrationsBase {
    val SQL_1_2 = listOf(
        "ALTER TABLE `declarations` ADD COLUMN `valeurs` TEXT",
        "ALTER TABLE `declarations` ADD COLUMN `corrige_client_id` TEXT",
        "ALTER TABLE `declarations` ADD COLUMN `remplacee_par` TEXT",
        "ALTER TABLE `declarations` ADD COLUMN `code_refus` TEXT",
    )

    /** Tables des agents (R6) : ordres identiques au `createSql` du schema 3 exporte (verifie sous JVM). */
    val SQL_2_3 = listOf(
        "CREATE TABLE IF NOT EXISTS `agents` (`id` TEXT NOT NULL, `email` TEXT NOT NULL, `nom` TEXT, `role` TEXT, `site_id` TEXT, `modules_ecriture` TEXT, `modules_lecture` TEXT, `modules_lus_le` INTEGER, `premiere_connexion_le` INTEGER NOT NULL, `derniere_connexion_le` INTEGER NOT NULL, `essais_code` INTEGER NOT NULL, `reconnexion_requise` INTEGER NOT NULL, PRIMARY KEY(`id`))",
        "CREATE UNIQUE INDEX IF NOT EXISTS `index_agents_email` ON `agents` (`email`)",
        "CREATE TABLE IF NOT EXISTS `saisies_agent` (`client_id` TEXT NOT NULL, `auteur` TEXT NOT NULL, `geste` TEXT NOT NULL, `fonction` TEXT NOT NULL, `resume` TEXT NOT NULL, `args` TEXT NOT NULL, `capture_le` INTEGER NOT NULL, `statut` TEXT NOT NULL, `code` TEXT, `motif` TEXT, `objet_id` TEXT, `tentatives` INTEGER NOT NULL, `transmis_le` INTEGER, `accuse_le` INTEGER, PRIMARY KEY(`client_id`))",
        "CREATE INDEX IF NOT EXISTS `index_saisies_agent_auteur_statut` ON `saisies_agent` (`auteur`, `statut`)",
        "CREATE INDEX IF NOT EXISTS `index_saisies_agent_statut` ON `saisies_agent` (`statut`)",
    )
}
