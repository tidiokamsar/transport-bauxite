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

/** Espace chauffeur (D-215) : mission, voyages suivants, consignes et accuse de lecture, demande d'aide. */
class MissionConsignesTest {

    private fun el(s: String) = AnalyseReponses.json.parseToJsonElement(s)

    private val serviceD215 = """
        {"service":{"en_service":true,"session_id":"s1","collecte_autorisee":true,"driver_id":"d1","chauffeur_nom":"Alpha",
          "vehicle_id":"v1","immatriculation":"RC-1","trip_id":"t1","trip_reference":"VYG-1","trip_etat":"ASSIGNED",
          "etapes_en_attente":[],"derniere_etape_rejetee":null,"serveur_le":"2026-11-24T08:00:00+00:00",
          "mission":{"trip_id":"t1","reference":"VYG-1","etat":"ASSIGNED","date_prevue":"2026-11-24","ordre":1,
                     "poste_libelle":"Jour du 24/11","site_chargement":"Mine","destination":null,"chargeuse":null,
                     "immatriculation":"RC-1","chauffeur_nom":"Alpha","distance_prevue_km":42},
          "voyages_suivants":[{"trip_id":"t2","reference":"VYG-2","etat":"PLANNED","date_prevue":"2026-11-24","ordre":2,
                               "site_chargement":"Mine","destination":"Port"},{"reference":"sans id"}],
          "consignes":[{"id":"c1","categorie":"itineraire","texte":"Piste nord","cible":"voyage","trip_reference":"VYG-1",
                        "emise_le":"2026-11-24T07:00:00+00:00","expire_le":"2026-11-24T19:00:00+00:00","lu_le":null},
                       {"id":"c2","categorie":"securite","texte":"Pluie","cible":"poste","trip_reference":null,
                        "emise_le":"2026-11-24T06:00:00+00:00","expire_le":"2026-11-24T18:00:00+00:00","lu_le":"2026-11-24T06:30:00+00:00"},
                       {"id":"c3","texte":null}]}}
    """

    @Test
    fun `objet service D-215 lu - mission, voyages suivants, consignes`() {
        val s = AnalyseReponses.service(el(serviceD215))!!
        val m = s.mission!!
        assertEquals("VYG-1", m.reference)
        assertEquals("Mine", m.siteChargement)
        assertNull("destination absente : null, jamais inventee", m.destination)
        assertNull(m.chargeuse)
        assertEquals(1, m.ordre)
        assertEquals(42.0, m.distancePrevueKm!!, 0.0)
        assertEquals(listOf("t2"), s.voyagesSuivants.map { it.tripId })
        assertEquals("consigne sans texte ignoree", listOf("c1", "c2"), s.consignes.map { it.id })
        assertNull(s.consignes[0].luLeMs)
        assertEquals(1_795_501_800_000L, s.consignes[1].luLeMs)
    }

    @Test
    fun `objet service d'un serveur anterieur - champs D-215 absents, rien d'invente`() {
        val s = AnalyseReponses.service(el("""{"service":{"en_service":true,"session_id":"s1","collecte_autorisee":true,"trip_id":"t1","trip_etat":"ASSIGNED"}}"""))!!
        assertNull(s.mission)
        assertTrue(s.voyagesSuivants.isEmpty())
        assertTrue(s.consignes.isEmpty())
        assertEquals("ASSIGNED", s.tripEtat)
    }

    @Test
    fun `valeur absente affichee non renseigne`() {
        assertEquals("non renseigne", Mission.texte(null))
        assertEquals("non renseigne", Mission.texte("  "))
        assertEquals("Port", Mission.texte("Port"))
        assertEquals("non renseigne", Mission.distance(null))
        assertEquals("42 km (prevue)", Mission.distance(42.0))
        assertEquals("n° 2 - VYG-2 : Mine vers non renseigne", Mission.resumeSuivant(VoyageSuivant("t2", "VYG-2", ordre = 2, siteChargement = "Mine")))
    }

    @Test
    fun `etat de lecture - serveur, file locale, refus`() {
        val c = ConsigneChauffeur("c1", texte = "Piste nord", emiseLeMs = 2L)
        assertEquals(EtatLecture.NON_LUE, Consignes.etat(c, emptyList()))
        assertEquals(EtatLecture.LUE_EN_ATTENTE, Consignes.etat(c, listOf(AccuseLocal("c1", StatutDeclaration.EN_ATTENTE))))
        assertEquals(EtatLecture.LUE_EN_ATTENTE, Consignes.etat(c, listOf(AccuseLocal("c1", StatutDeclaration.SYNCHRONISEE))))
        assertEquals("accuse refuse : la consigne redevient a lire", EtatLecture.NON_LUE,
            Consignes.etat(c, listOf(AccuseLocal("c1", StatutDeclaration.ERREUR_DEFINITIVE))))
        assertEquals("accuse d'une autre consigne sans effet", EtatLecture.NON_LUE, Consignes.etat(c, listOf(AccuseLocal("c9", StatutDeclaration.EN_ATTENTE))))
        assertEquals(EtatLecture.LUE, Consignes.etat(c.copy(luLeMs = 5L), emptyList()))
    }

    @Test
    fun `non lues d'abord, puis les plus recentes`() {
        val lue = ConsigneChauffeur("a", texte = "A", emiseLeMs = 30L, luLeMs = 31L)
        val ancienne = ConsigneChauffeur("b", texte = "B", emiseLeMs = 10L)
        val recente = ConsigneChauffeur("c", texte = "C", emiseLeMs = 20L)
        val liste = listOf(lue, ancienne, recente)
        assertEquals(listOf("c", "b", "a"), Consignes.ordonner(liste, emptyList()).map { it.id })
        assertEquals(2, Consignes.nonLues(liste, emptyList()))
        assertEquals(1, Consignes.nonLues(liste, listOf(AccuseLocal("b", StatutDeclaration.EN_ATTENTE))))
    }

    @Test
    fun `accuse de lecture - valeurs locales et parametres de la porte`() {
        val v = Consignes.encoderValeurs("c1")
        assertEquals("c1", Consignes.consigneDe(v))
        assertNull(Consignes.consigneDe(null))
        assertNull(Consignes.consigneDe("pas du json"))
        val p = Json.parseToJsonElement(Consignes.parametres("c1", "k1", "2026-11-24T08:00:00Z", "d1")).jsonObject
        assertEquals("c1", p["consigne_id"]!!.jsonPrimitive.content)
        assertEquals("k1", p["client_id"]!!.jsonPrimitive.content)
        assertEquals("d1", p["driver_id"]!!.jsonPrimitive.content)
        assertFalse(Json.parseToJsonElement(Consignes.parametres("c1", "k1", "t", null)).jsonObject.containsKey("driver_id"))
    }

    @Test
    fun `demande d'aide - validation comme le serveur`() {
        assertEquals("Choisir le motif", Assistance.valider(null, null))
        assertTrue(Assistance.valider(MotifAssistance.AUTRE, " ") != null)
        assertNull(Assistance.valider(MotifAssistance.AUTRE, "Camion bloque"))
        assertNull(Assistance.valider(MotifAssistance.CREVAISON, null))
        assertTrue(Assistance.valider(MotifAssistance.PANNE, "x".repeat(2001)) != null)
        assertEquals(MotifAssistance.CREVAISON, Assistance.motifDe(Assistance.encoderValeurs(MotifAssistance.CREVAISON)))
    }

    @Test
    fun `demande d'aide - position seulement avec son heure`() {
        val avec = Json.parseToJsonElement(Assistance.parametres(MotifAssistance.PANNE, "k", "t", " Moteur ",
            ContexteSaisie(7.6, -8.4, "2026-11-24T08:00:00Z", "v1", "d1"))).jsonObject
        assertEquals("panne", avec["motif"]!!.jsonPrimitive.content)
        assertEquals("Moteur", avec["description"]!!.jsonPrimitive.content)
        assertTrue(avec.containsKey("latitude") && avec.containsKey("position_capture_le"))
        val sans = Json.parseToJsonElement(Assistance.parametres(MotifAssistance.PANNE, "k", "t", null,
            ContexteSaisie(7.6, -8.4, null, null, null))).jsonObject
        assertFalse(sans.containsKey("latitude"))
        assertFalse(sans.containsKey("description"))
        assertFalse(sans.containsKey("trip_id"))
    }

    // ------------------------------------------------------------- contrat avec la migration D-215

    private val migration: String by lazy {
        val candidats = listOf("../../supabase/migrations", "../supabase/migrations", "supabase/migrations")
        val dossier = candidats.map { File(it) }.firstOrNull { it.isDirectory } ?: error("Dossier des migrations introuvable")
        dossier.listFiles()!!.first { it.name.endsWith("_mission_consignes_chauffeur.sql") }.readText()
    }

    private fun parametresSignature(fonction: String): Set<String> {
        val debut = migration.indexOf("CREATE OR REPLACE FUNCTION public.$fonction(")
        assertTrue("fonction $fonction absente de la migration", debut >= 0)
        val fin = migration.indexOf("RETURNS", debut)
        return Regex("\\bp_[a-z_]+").findAll(migration.substring(debut, fin)).map { it.value }.toSet()
    }

    @Test
    fun `contrat - fonctions en liste blanche appareil et cles dans la signature`() {
        val bloc = migration.substringAfter("INSERT INTO public.sync_operations_autorisees").substringBefore("ON CONFLICT")
        listOf(Consignes.FONCTION_LECTURE, Assistance.FONCTION).forEach { f ->
            assertTrue("$f absente de la liste blanche appareil", Regex("\\('$f'.*?ARRAY\\['appareil'\\]\\)", RegexOption.DOT_MATCHES_ALL).find(bloc) != null)
        }
        val ctx = ContexteSaisie(7.6, -8.4, "2026-11-24T08:00:00Z", "v-1", "d-1")
        val envois = mapOf(
            Consignes.FONCTION_LECTURE to Consignes.parametres("c1", "k", "t", "d1"),
            Assistance.FONCTION to Assistance.parametres(MotifAssistance.AUTRE, "k", "t", "obs", ctx),
        )
        envois.forEach { (f, json) ->
            val signature = parametresSignature(f)
            Json.parseToJsonElement(json).jsonObject.keys.forEach { k -> assertTrue("$f : p_$k absent de la signature", "p_$k" in signature) }
        }
    }

    @Test
    fun `contrat - motifs et categories identiques au serveur`() {
        val motifs = Regex("assistance_motifs\\(\\)[\\s\\S]*?ARRAY\\[([^\\]]*)\\]").find(migration)!!.groupValues[1]
            .split(",").map { it.trim().trim('\'') }
        assertEquals(motifs, MotifAssistance.entries.map { it.code })
        val categories = Regex("consignes_categories\\(\\)[\\s\\S]*?ARRAY\\[([^\\]]*)\\]").find(migration)!!.groupValues[1]
            .split(",").map { it.trim().trim('\'') }
        categories.forEach { c -> assertFalse("libelle manquant pour $c", Consignes.libelleCategorie(c) == c) }
    }
}
