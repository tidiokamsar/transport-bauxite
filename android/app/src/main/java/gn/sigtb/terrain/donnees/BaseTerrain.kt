package gn.sigtb.terrain.donnees

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase

/**
 * File locale durable. Aucune migration destructive : `fallbackToDestructiveMigration` est
 * volontairement absent, une evolution du schema exige une migration ecrite (sinon des
 * positions non accusees seraient perdues et les sequences reutilisees).
 */
@Database(
    entities = [PositionLocale::class, DeclarationLocale::class, PhotoLocale::class],
    version = 1,
    exportSchema = true,
)
abstract class BaseTerrain : RoomDatabase() {
    abstract fun positions(): PositionDao
    abstract fun declarations(): DeclarationDao

    companion object {
        fun ouvrir(context: Context): BaseTerrain =
            Room.databaseBuilder(context.applicationContext, BaseTerrain::class.java, "sigtb_terrain.db")
                .setJournalMode(JournalMode.WRITE_AHEAD_LOGGING)
                .build()
    }
}
