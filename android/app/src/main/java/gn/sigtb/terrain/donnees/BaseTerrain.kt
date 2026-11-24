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
    entities = [PositionLocale::class, DeclarationLocale::class, PhotoLocale::class],
    version = 2,
    exportSchema = true,
)
abstract class BaseTerrain : RoomDatabase() {
    abstract fun positions(): PositionDao
    abstract fun declarations(): DeclarationDao

    companion object {
        /** Version 1 -> 2 (D-221) : saisies structurees et correction liee, colonnes ajoutees seulement. */
        val MIGRATION_1_2 = object : Migration(1, 2) {
            override fun migrate(db: SupportSQLiteDatabase) {
                MigrationsBase.SQL_1_2.forEach { db.execSQL(it) }
            }
        }

        fun ouvrir(context: Context): BaseTerrain =
            Room.databaseBuilder(context.applicationContext, BaseTerrain::class.java, "sigtb_terrain.db")
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                .addMigrations(MIGRATION_1_2)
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
}
