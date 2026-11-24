package gn.sigtb.terrain.donnees

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * La mise a jour par-dessus conserve la file locale : la migration Room 1 -> 2 doit amener
 * exactement le schema 2 exporte par Room (colonnes ajoutees, nullables, aucune table recreee).
 * Verifie sous JVM contre `schemas/` (le test instrumente MigrationTestHelper exige un appareil).
 */
class MigrationsBaseTest {

    private fun schema(version: Int): JsonObject {
        val f = listOf("schemas", "app/schemas").map { File(it, "gn.sigtb.terrain.donnees.BaseTerrain/$version.json") }.first { it.exists() }
        return Json.parseToJsonElement(f.readText()).jsonObject["database"]!!.jsonObject
    }

    private fun colonnes(db: JsonObject, table: String): Map<String, Boolean> =
        db["entities"]!!.jsonArray.map { it.jsonObject }.first { it["tableName"]!!.jsonPrimitive.content == table }["fields"]!!
            .jsonArray.associate { c -> c.jsonObject["columnName"]!!.jsonPrimitive.content to c.jsonObject["notNull"]!!.jsonPrimitive.boolean }

    @Test
    fun `migration 1 vers 2 - colonnes ajoutees seulement, nullables, celles du schema 2`() {
        val v1 = schema(1)
        val v2 = schema(2)
        assertEquals(2, v2["version"]!!.jsonPrimitive.content.toInt())
        for (table in listOf("positions", "photos")) assertEquals("table $table inchangee", colonnes(v1, table), colonnes(v2, table))
        val avant = colonnes(v1, "declarations")
        val apres = colonnes(v2, "declarations")
        avant.forEach { (c, nonNul) -> assertEquals("colonne $c conservee", nonNul, apres[c]) }
        val ajoutees = apres.keys - avant.keys
        val parMigration = MigrationsBase.SQL_1_2.map { sql ->
            assertTrue("ajout de colonne seulement : $sql", sql.startsWith("ALTER TABLE `declarations` ADD COLUMN"))
            Regex("ADD COLUMN `([a-z_]+)` TEXT$").find(sql)!!.groupValues[1]
        }.toSet()
        assertEquals(ajoutees, parMigration)
        ajoutees.forEach { c -> assertEquals("colonne $c nullable (lignes existantes)", false, apres[c]) }
    }
}
