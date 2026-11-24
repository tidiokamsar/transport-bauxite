package gn.sigtb.terrain.coeur

import gn.sigtb.terrain.reseau.AnalyseReponses
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Etapes de la rotation declarees par la tablette (D-213) : calcul de l'etape suivante et envoi. */
class EtapesVoyageTest {

    private val trip = "11111111-1111-4111-8111-111111111111"

    @Test
    fun `etape suivante depuis chaque etat du cycle d'execution`() {
        assertEquals(EtapeVoyage.AT_LOADING, EtapesVoyage.suivante("ASSIGNED"))
        assertEquals(EtapeVoyage.LOADING, EtapesVoyage.suivante("AT_LOADING"))
        assertEquals(EtapeVoyage.LOADED, EtapesVoyage.suivante("LOADING"))
        assertEquals(EtapeVoyage.IN_TRANSIT, EtapesVoyage.suivante("LOADED"))
        assertEquals(EtapeVoyage.IN_TRANSIT, EtapesVoyage.suivante("WEIGHED_OUT"))
        assertEquals(EtapeVoyage.AT_DESTINATION, EtapesVoyage.suivante("IN_TRANSIT"))
        assertEquals(EtapeVoyage.UNLOADING, EtapesVoyage.suivante("AT_DESTINATION"))
        assertEquals(EtapeVoyage.DELIVERED, EtapesVoyage.suivante("UNLOADING"))
        assertEquals(EtapeVoyage.DELIVERED, EtapesVoyage.suivante("WEIGHED_IN"))
        listOf(null, "PLANNED", "DRAFT", "DELIVERED", "ACCEPTED", "CLOSED", "CANCELLED", "INTERRUPTED", "DISPUTED", "inconnu").forEach {
            assertNull("aucune etape depuis $it", EtapesVoyage.suivante(it))
        }
    }

    @Test
    fun `libelles de bouton en francais clair`() {
        assertEquals("Je suis arrive au chargement", EtapeVoyage.AT_LOADING.bouton)
        EtapeVoyage.entries.forEach { assertTrue(it.bouton.isNotBlank() && it.bouton.length <= 40) }
    }

    @Test
    fun `chaque etape proposee est une transition du serveur`() {
        // Transitions de transition_voyage_autorisee (20261110120000) restreintes aux etapes declarables.
        val permises = setOf(
            "ASSIGNED" to "AT_LOADING", "AT_LOADING" to "LOADING", "LOADING" to "LOADED", "LOADED" to "IN_TRANSIT",
            "WEIGHED_OUT" to "IN_TRANSIT", "IN_TRANSIT" to "AT_DESTINATION", "AT_DESTINATION" to "UNLOADING",
            "UNLOADING" to "DELIVERED", "WEIGHED_IN" to "DELIVERED",
        )
        listOf("ASSIGNED", "AT_LOADING", "LOADING", "LOADED", "WEIGHED_OUT", "IN_TRANSIT", "AT_DESTINATION", "UNLOADING", "WEIGHED_IN")
            .forEach { e -> assertTrue("$e", (e to EtapesVoyage.suivante(e)!!.code) in permises) }
    }

    @Test
    fun `sans voyage engage, aucune etape`() {
        val s = EtapesVoyage.situation(null, "ASSIGNED", emptyList(), emptyList(), 1_000L)
        assertNull(s.suivante)
        assertTrue(s.enAttente.isEmpty())
    }

    @Test
    fun `etat confirme sans attente, etape suivante de l'etat confirme`() {
        val s = EtapesVoyage.situation(trip, "ASSIGNED", emptyList(), emptyList(), 1_000L)
        assertEquals("ASSIGNED", s.etatEffectif)
        assertEquals(EtapeVoyage.AT_LOADING, s.suivante)
    }

    @Test
    fun `declaration locale non envoyee, en attente, l'etape suivante enchaine hors ligne`() {
        val locale = EtapeLocale("c1", "AT_LOADING", trip, 5_000L, StatutDeclaration.EN_ATTENTE, null, null)
        val s = EtapesVoyage.situation(trip, "ASSIGNED", emptyList(), listOf(locale), serviceRecuMs = 10_000L)
        assertEquals(listOf("AT_LOADING"), s.enAttente)
        assertEquals("AT_LOADING", s.etatEffectif)
        assertEquals(EtapeVoyage.LOADING, s.suivante)
        assertEquals("ASSIGNED", s.etatConfirme)
    }

    @Test
    fun `etapes du serveur et locales fusionnees dans l'ordre, sans doublon`() {
        val serveur = listOf(EtapeEnAttente("ev-1", "AT_LOADING", 1_000L))
        val locales = listOf(
            // Deja connue du serveur (meme evenement) : pas comptee deux fois.
            EtapeLocale("c1", "AT_LOADING", trip, 1_000L, StatutDeclaration.SYNCHRONISEE, "ev-1", 1_500L),
            EtapeLocale("c2", "LOADING", trip, 3_000L, StatutDeclaration.EN_ATTENTE, null, null),
        )
        val s = EtapesVoyage.situation(trip, "ASSIGNED", serveur, locales, serviceRecuMs = 2_000L)
        assertEquals(listOf("AT_LOADING", "LOADING"), s.enAttente)
        assertEquals(EtapeVoyage.LOADED, s.suivante)
    }

    @Test
    fun `declaration envoyee avant la derniere lecture du service, le serveur fait foi`() {
        // Confirmee entre-temps : l'objet service ne la liste plus en attente et porte le nouvel etat.
        val locale = EtapeLocale("c1", "AT_LOADING", trip, 1_000L, StatutDeclaration.SYNCHRONISEE, "ev-1", 1_200L)
        val s = EtapesVoyage.situation(trip, "AT_LOADING", emptyList(), listOf(locale), serviceRecuMs = 5_000L)
        assertTrue(s.enAttente.isEmpty())
        assertEquals(EtapeVoyage.LOADING, s.suivante)
    }

    @Test
    fun `declaration envoyee apres la derniere lecture, encore en attente`() {
        val locale = EtapeLocale("c1", "AT_LOADING", trip, 1_000L, StatutDeclaration.SYNCHRONISEE, "ev-1", 6_000L)
        val s = EtapesVoyage.situation(trip, "ASSIGNED", emptyList(), listOf(locale), serviceRecuMs = 5_000L)
        assertEquals(listOf("AT_LOADING"), s.enAttente)
    }

    @Test
    fun `declaration refusee ou d'un autre voyage ignoree, rejet du bureau affiche`() {
        val locales = listOf(
            EtapeLocale("c1", "AT_LOADING", trip, 9_000L, StatutDeclaration.ERREUR_DEFINITIVE, null, 9_500L),
            EtapeLocale("c2", "AT_LOADING", "autre-voyage", 9_000L, StatutDeclaration.EN_ATTENTE, null, null),
        )
        val rejet = EtapeRejetee("LOADING", "Pas encore charge", 8_000L)
        val s = EtapesVoyage.situation(trip, "AT_LOADING", emptyList(), locales, serviceRecuMs = 5_000L, rejet = rejet)
        assertTrue(s.enAttente.isEmpty())
        assertEquals(EtapeVoyage.LOADING, s.suivante)
        assertEquals("Pas encore charge", s.rejet?.motif)
    }

    @Test
    fun `rejet masque des qu'une nouvelle etape est declaree`() {
        val locale = EtapeLocale("c3", "LOADING", trip, 9_000L, StatutDeclaration.EN_ATTENTE, null, null)
        val s = EtapesVoyage.situation(trip, "AT_LOADING", emptyList(), listOf(locale), 5_000L, EtapeRejetee("LOADING", "x", 8_000L))
        assertNull(s.rejet)
    }

    @Test
    fun `livraison declaree, plus d'etape a la tablette`() {
        val locale = EtapeLocale("c1", "DELIVERED", trip, 9_000L, StatutDeclaration.EN_ATTENTE, null, null)
        assertNull(EtapesVoyage.situation(trip, "UNLOADING", emptyList(), listOf(locale), 5_000L).suivante)
    }

    @Test
    fun `construction de la declaration, etape, heure, position avec son heure, voyage et chauffeur`() {
        val ctx = ContexteSaisie(10.5, -13.7, "2026-11-24T08:00:00Z", trip, "d-1")
        val o = Json.parseToJsonElement(EtapesVoyage.parametres("AT_LOADING", "c-1", "2026-11-24T08:00:05Z", "  ", ctx)).jsonObject
        assertEquals("AT_LOADING", o["etape"]!!.jsonPrimitive.content)
        assertEquals("c-1", o["client_id"]!!.jsonPrimitive.content)
        assertEquals("2026-11-24T08:00:05Z", o["capture_le"]!!.jsonPrimitive.content)
        assertEquals("2026-11-24T08:00:00Z", o["position_capture_le"]!!.jsonPrimitive.content)
        assertEquals(trip, o["trip_id"]!!.jsonPrimitive.content)
        assertFalse("observation vide jamais envoyee", o.containsKey("description"))
        // Position sans son heure : jamais envoyee (jamais estimee).
        val sansHeure = Json.parseToJsonElement(EtapesVoyage.parametres("LOADING", "c-2", "t", null, ContexteSaisie(10.5, -13.7, null, null, null))).jsonObject
        assertFalse(sansHeure.containsKey("latitude"))
        assertFalse(sansHeure.containsKey("trip_id"))
    }

    @Test
    fun `valeurs de la file locale relues`() {
        val v = EtapesVoyage.encoderValeurs(EtapeVoyage.LOADED, "LOADING")
        assertEquals("LOADED", EtapesVoyage.etapeDe(v))
        assertNull(EtapesVoyage.etapeDe("pas du json"))
        assertNull(EtapesVoyage.etapeDe(null))
    }

    @Test
    fun `objet service, voyage, etat, etapes en attente et rejet lus, ancien serveur sans ces champs accepte`() {
        val nouveau = Json.parseToJsonElement(
            """{"service":{"en_service":true,"session_id":"s","collecte_autorisee":true,"trip_id":"$trip","trip_reference":"VYG-1",
               "trip_etat":"AT_LOADING","etapes_en_attente":[{"evenement_id":"ev-2","etape":"LOADING","capture_le":"2026-11-24T08:00:00+00:00"}],
               "derniere_etape_rejetee":{"etape":"LOADED","motif":"Pas encore","rejete_le":"2026-11-24T07:00:00+00:00"}}}""",
        )
        val s = AnalyseReponses.service(nouveau)!!
        assertEquals("AT_LOADING", s.tripEtat)
        assertEquals("VYG-1", s.tripReference)
        assertEquals(listOf("LOADING"), s.etapesEnAttente.map { it.etape })
        assertEquals("ev-2", s.etapesEnAttente.first().evenementId)
        assertEquals("Pas encore", s.derniereEtapeRejetee?.motif)
        val ancien = AnalyseReponses.service(Json.parseToJsonElement("""{"service":{"en_service":true,"session_id":"s","collecte_autorisee":true,"trip_id":"$trip"}}"""))!!
        assertNull(ancien.tripEtat)
        assertTrue(ancien.etapesEnAttente.isEmpty())
        assertNull(ancien.derniereEtapeRejetee)
    }

    @Test
    fun `contrat serveur, liste blanche appareil et cles de la signature`() {
        val candidats = listOf("../../supabase/migrations", "../supabase/migrations", "supabase/migrations")
        val dossier = candidats.map { File(it) }.firstOrNull { it.isDirectory } ?: error("Dossier des migrations introuvable")
        val migration = File(dossier, "20261226090000_etapes_voyage_tablette.sql").readText()
        val debut = migration.indexOf("CREATE OR REPLACE FUNCTION public.${EtapesVoyage.FONCTION}(")
        assertTrue(debut >= 0)
        val signature = Regex("\\bp_[a-z_]+").findAll(migration.substring(debut, migration.indexOf("RETURNS", debut))).map { it.value }.toSet()
        val ctx = ContexteSaisie(10.5, -13.7, "2026-11-24T08:00:00Z", trip, "d-1")
        Json.parseToJsonElement(EtapesVoyage.parametres("AT_LOADING", "c", "t", "obs", ctx)).jsonObject.keys.forEach { k ->
            assertTrue("p_$k absent de la signature", "p_$k" in signature)
        }
        assertTrue(Regex("\\('${EtapesVoyage.FONCTION}'.*?ARRAY\\['appareil'\\]\\)", RegexOption.DOT_MATCHES_ALL)
            .containsMatchIn(migration.substringAfter("INSERT INTO public.sync_operations_autorisees")))
        // Les etapes declarables du serveur sont exactement celles de la tablette.
        val declarables = Regex("ARRAY\\[([^\\]]*)\\]").find(migration.substringAfter("FUNCTION public.etapes_voyage_declarables()"))!!
            .groupValues[1].split(',').map { it.trim().trim('\'') }.toSet()
        assertEquals(EtapeVoyage.entries.map { it.code }.toSet(), declarables)
    }
}
