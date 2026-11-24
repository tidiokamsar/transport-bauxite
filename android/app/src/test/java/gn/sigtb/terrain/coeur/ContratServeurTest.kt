package gn.sigtb.terrain.coeur

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/**
 * Contrat entre la tablette et la migration D-221 (relue depuis le depot) : chaque fonction des
 * saisies est en liste blanche pour l'appareil seulement, et chaque cle envoyee est un parametre
 * `p_<cle>` de sa signature (la porte refuse une cle inconnue, 42P02).
 */
class ContratServeurTest {

    private val migration: String by lazy {
        val candidats = listOf("../../supabase/migrations", "../supabase/migrations", "supabase/migrations")
        val dossier = candidats.map { File(it) }.firstOrNull { it.isDirectory } ?: error("Dossier des migrations introuvable")
        File(dossier, "20261222090000_android_terrain.sql").readText()
    }

    private fun parametresSignature(fonction: String): Set<String> {
        val debut = migration.indexOf("CREATE OR REPLACE FUNCTION public.$fonction(")
        assertTrue("fonction $fonction absente de la migration", debut >= 0)
        val fin = migration.indexOf("RETURNS", debut)
        return Regex("\\bp_[a-z_]+").findAll(migration.substring(debut, fin)).map { it.value }.toSet()
    }

    @Test
    fun `fonctions en liste blanche, emetteur appareil seulement`() {
        val bloc = migration.substringAfter("INSERT INTO public.sync_operations_autorisees").substringBefore("ON CONFLICT")
        TypeSaisie.entries.map { it.fonction }.distinct().forEach { f ->
            val ligne = Regex("\\('$f'.*?ARRAY\\['appareil'\\]\\)", RegexOption.DOT_MATCHES_ALL).find(bloc)
            assertTrue("$f absente de la liste blanche appareil", ligne != null)
        }
    }

    @Test
    fun `chaque cle envoyee est un parametre de la signature`() {
        val complets = mapOf(
            TypeSaisie.TICKET_PESEE to mapOf("numero_ticket" to "T", "unite_poids" to "t", "poids_net" to "1", "poids_brut" to "3", "tare" to "2", "trip_id" to "v"),
            TypeSaisie.RELEVE_COMPTEUR to mapOf("unite" to "km", "valeur" to "1", "moment" to "autre"),
            TypeSaisie.CARBURANT to mapOf("litres" to "1", "numero_bon" to "B", "compteur" to "1", "unite_compteur" to "km"),
            TypeSaisie.IMMOBILISATION_DEBUT to mapOf("cause" to "panne"),
            TypeSaisie.IMMOBILISATION_FIN to emptyMap(),
        )
        val ctx = ContexteSaisie(7.6, -8.4, "2026-11-24T08:00:00Z", "v-1", "d-1")
        complets.forEach { (type, champs) ->
            val envoyees = Json.parseToJsonElement(SaisiesTerrain.parametres(type, champs, "c", "2026-11-24T08:00:00Z", "obs", ctx)).jsonObject.keys
            val signature = parametresSignature(type.fonction)
            envoyees.forEach { k -> assertTrue("${type.fonction} : p_$k absent de la signature", "p_$k" in signature) }
        }
    }
}
