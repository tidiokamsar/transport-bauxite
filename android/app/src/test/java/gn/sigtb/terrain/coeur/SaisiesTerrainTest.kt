package gn.sigtb.terrain.coeur

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** D-221 : formulaires de la tablette (memes regles que les fonctions serveur, parametres envoyes). */
class SaisiesTerrainTest {

    private fun params(type: TypeSaisie, champs: Map<String, String>, obs: String? = null, ctx: ContexteSaisie = ContexteSaisie()): JsonObject =
        Json.parseToJsonElement(SaisiesTerrain.parametres(type, champs, "c-1", "2026-11-24T08:00:00Z", obs, ctx)).jsonObject

    // ---------------------------------------------------------------- nombres

    @Test
    fun `nombre accepte la virgule et les espaces, jamais de zero invente`() {
        assertEquals("38.5", SaisiesTerrain.nombre("38,5")!!.toPlainString())
        assertEquals("120500", SaisiesTerrain.nombre("120 500")!!.toPlainString())
        assertNull(SaisiesTerrain.nombre(""))
        assertNull(SaisiesTerrain.nombre("abc"))
        assertNull(SaisiesTerrain.nombre("-3"))
        assertNull(SaisiesTerrain.nombre("1,2,3"))
    }

    // ---------------------------------------------------------------- ticket de pesee

    @Test
    fun `ticket valide avec net seul ou brut et tare coherents`() {
        assertTrue(SaisiesTerrain.valider(TypeSaisie.TICKET_PESEE, mapOf("numero_ticket" to "CBG-1", "unite_poids" to "t", "poids_net" to "38,5")).isEmpty())
        assertTrue(SaisiesTerrain.valider(TypeSaisie.TICKET_PESEE,
            mapOf("numero_ticket" to "CBG-1", "unite_poids" to "t", "poids_net" to "38,5", "poids_brut" to "52,5", "tare" to "14")).isEmpty())
    }

    @Test
    fun `ticket refuse comme le serveur`() {
        val v = { m: Map<String, String> -> SaisiesTerrain.valider(TypeSaisie.TICKET_PESEE, m) }
        assertTrue(v(mapOf("unite_poids" to "t", "poids_net" to "30")).containsKey(Champs.NUMERO_TICKET))
        assertTrue(v(mapOf("numero_ticket" to "T", "poids_net" to "30")).containsKey(Champs.UNITE_POIDS))
        assertTrue(v(mapOf("numero_ticket" to "T", "unite_poids" to "t")).containsKey(""))
        assertTrue(v(mapOf("numero_ticket" to "T", "unite_poids" to "t", "poids_net" to "0")).containsKey(Champs.POIDS_NET))
        assertTrue(v(mapOf("numero_ticket" to "T", "unite_poids" to "t", "poids_brut" to "50")).containsKey(Champs.TARE))
        assertTrue(v(mapOf("numero_ticket" to "T", "unite_poids" to "t", "poids_brut" to "14", "tare" to "52")).containsKey(Champs.TARE))
        val ecart = v(mapOf("numero_ticket" to "T", "unite_poids" to "t", "poids_net" to "40", "poids_brut" to "52,5", "tare" to "14"))
        assertTrue(ecart[Champs.POIDS_NET]!!.contains("38.5"))
        assertTrue(v(mapOf("numero_ticket" to "x".repeat(51), "unite_poids" to "t", "poids_net" to "1")).containsKey(Champs.NUMERO_TICKET))
    }

    @Test
    fun `parametres du ticket - valeurs saisies seulement, nombres JSON, voyage choisi`() {
        val p = params(TypeSaisie.TICKET_PESEE,
            mapOf("numero_ticket" to " CBG-1 ", "unite_poids" to "t", "poids_net" to "38,5", "trip_id" to "v-9"),
            obs = "pont 2", ctx = ContexteSaisie(tripId = "v-service", driverId = "d-1"))
        assertEquals(setOf("client_id", "capture_le", "numero_ticket", "unite_poids", "poids_net", "description", "trip_id", "driver_id"), p.keys)
        assertEquals("CBG-1", p["numero_ticket"]!!.jsonPrimitive.content)
        assertFalse(p["poids_net"]!!.jsonPrimitive.isString)
        assertEquals("38.5", p["poids_net"]!!.jsonPrimitive.content)
        assertEquals("v-9", p["trip_id"]!!.jsonPrimitive.content)
    }

    @Test
    fun `voyage du ticket - service par defaut, sans voyage sur demande`() {
        val ctx = ContexteSaisie(tripId = "v-service")
        assertEquals("v-service", SaisiesTerrain.voyage(TypeSaisie.TICKET_PESEE, emptyMap(), ctx))
        assertNull(SaisiesTerrain.voyage(TypeSaisie.TICKET_PESEE, mapOf("trip_id" to SaisiesTerrain.SANS_VOYAGE), ctx))
        assertNull(SaisiesTerrain.voyage(TypeSaisie.IMMOBILISATION_DEBUT, emptyMap(), ctx))
        assertEquals("v-service", SaisiesTerrain.voyage(TypeSaisie.CARBURANT, emptyMap(), ctx))
    }

    // ---------------------------------------------------------------- releve de compteur

    @Test
    fun `releve - unite, moment et valeur requis, zero admis`() {
        assertTrue(SaisiesTerrain.valider(TypeSaisie.RELEVE_COMPTEUR, mapOf("unite" to "km", "moment" to "prise_de_poste", "valeur" to "0")).isEmpty())
        val e = SaisiesTerrain.valider(TypeSaisie.RELEVE_COMPTEUR, mapOf("unite" to "mile", "valeur" to "x"))
        assertEquals(setOf(Champs.UNITE, Champs.MOMENT, Champs.VALEUR), e.keys)
        val p = params(TypeSaisie.RELEVE_COMPTEUR, mapOf("unite" to "heure", "moment" to "fin_de_poste", "valeur" to "3 012,5"))
        assertEquals(setOf("client_id", "capture_le", "unite", "valeur", "moment"), p.keys)
        assertEquals("3012.5", p["valeur"]!!.jsonPrimitive.content)
    }

    // ---------------------------------------------------------------- carburant

    @Test
    fun `carburant - litres positifs, compteur et unite ensemble`() {
        assertTrue(SaisiesTerrain.valider(TypeSaisie.CARBURANT, mapOf("litres" to "250,5")).isEmpty())
        assertTrue(SaisiesTerrain.valider(TypeSaisie.CARBURANT, mapOf("litres" to "0")).containsKey(Champs.LITRES))
        assertTrue(SaisiesTerrain.valider(TypeSaisie.CARBURANT, mapOf("litres" to "10", "compteur" to "1200")).containsKey(Champs.UNITE_COMPTEUR))
        assertTrue(SaisiesTerrain.valider(TypeSaisie.CARBURANT, mapOf("litres" to "10", "unite_compteur" to "km")).containsKey(Champs.COMPTEUR))
        val p = params(TypeSaisie.CARBURANT, mapOf("litres" to "250,5", "numero_bon" to "BON-7", "compteur" to "1200", "unite_compteur" to "km"))
        assertEquals(setOf("client_id", "capture_le", "litres", "numero_bon", "compteur", "unite_compteur"), p.keys)
        // Unite laissee sans compteur : jamais envoyee.
        val sansCompteur = params(TypeSaisie.CARBURANT, mapOf("litres" to "10", "unite_compteur" to "km"))
        assertFalse(sansCompteur.containsKey("unite_compteur"))
    }

    // ---------------------------------------------------------------- immobilisation

    @Test
    fun `immobilisation - cause requise au debut, phase fixee par le type, jamais de voyage`() {
        assertTrue(SaisiesTerrain.valider(TypeSaisie.IMMOBILISATION_DEBUT, emptyMap()).containsKey(Champs.CAUSE))
        assertTrue(SaisiesTerrain.valider(TypeSaisie.IMMOBILISATION_FIN, emptyMap()).isEmpty())
        val debut = params(TypeSaisie.IMMOBILISATION_DEBUT, mapOf("cause" to "pneumatique"), ctx = ContexteSaisie(tripId = "v-1"))
        assertEquals("debut", debut["phase"]!!.jsonPrimitive.content)
        assertEquals("pneumatique", debut["cause"]!!.jsonPrimitive.content)
        assertFalse(debut.containsKey("trip_id"))
        val fin = params(TypeSaisie.IMMOBILISATION_FIN, mapOf("cause" to "panne"))
        assertEquals(setOf("client_id", "capture_le", "phase"), fin.keys)
        assertEquals("appareil_declarer_immobilisation", TypeSaisie.IMMOBILISATION_FIN.fonction)
    }

    // ---------------------------------------------------------------- position et file

    @Test
    fun `position envoyee seulement avec son heure de capture`() {
        val sansHeure = params(TypeSaisie.CARBURANT, mapOf("litres" to "5"), ctx = ContexteSaisie(latitude = 7.6, longitude = -8.4))
        assertFalse(sansHeure.containsKey("latitude"))
        val avec = params(TypeSaisie.CARBURANT, mapOf("litres" to "5"),
            ctx = ContexteSaisie(latitude = 7.6, longitude = -8.4, positionCaptureLe = "2026-11-24T07:59:00Z"))
        assertEquals("2026-11-24T07:59:00Z", avec["position_capture_le"]!!.jsonPrimitive.content)
    }

    @Test
    fun `valeurs de la file relues a l'identique pour la correction`() {
        val champs = mapOf("numero_ticket" to "CBG-1", "unite_poids" to "kg", "poids_net" to "39 000", "tare" to " ")
        val relu = SaisiesTerrain.decoderChamps(SaisiesTerrain.encoderChamps(champs))
        assertEquals(mapOf("numero_ticket" to "CBG-1", "unite_poids" to "kg", "poids_net" to "39 000"), relu)
        assertTrue(SaisiesTerrain.decoderChamps("illisible").isEmpty())
        assertEquals("Ticket CBG-1, net 39 000 kg", SaisiesTerrain.resume(TypeSaisie.TICKET_PESEE, relu))
    }

    @Test
    fun `fonctions serveur de la liste blanche D-221`() {
        assertEquals(
            setOf("appareil_declarer_ticket_pesee", "appareil_declarer_releve_compteur", "appareil_declarer_reception_carburant", "appareil_declarer_immobilisation"),
            TypeSaisie.entries.map { it.fonction }.toSet(),
        )
    }
}
