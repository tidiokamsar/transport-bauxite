package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.TypeDeclaration
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Reponses aux formes des migrations deployees (dfc929b). */
class AnalyseReponsesTest {

    private fun el(s: String) = AnalyseReponses.json.parseToJsonElement(s)

    @Test
    fun `echange d'invitation et authentification (RETURNS TABLE)`() {
        val a = AnalyseReponses.activation(el("""[{"appareil_id":"a1","jeton":"sigtb_app_x","jeton_expire_le":"2027-02-20T10:00:00+00:00"}]"""))!!
        assertEquals("a1", a.appareilId)
        assertEquals(1_803_117_600_000L, a.jetonExpireMs)
        val e = AnalyseReponses.etatAppareil(el("""[{"appareil_id":"a1","statut":"actif","vehicle_id":"v1","immatriculation":"RC-1","jeton_expire_le":null}]"""))!!
        assertEquals("actif", e.statut)
        assertEquals("RC-1", e.immatriculation)
        assertNull(e.jetonExpireMs)
        assertNull(AnalyseReponses.activation(el("[]")))
    }

    @Test
    fun `accuse de positions avec statut par position`() {
        val a = AnalyseReponses.accuseLot(el("""
            {"lot_client_id":"L1","recu_le":"2026-11-22T10:00:00+00:00","acceptees":1,"deja_recues":1,"refusees":1,
             "rejetees":[{"index":3,"sequence":12,"client_id":"c12","code":"hors_service"}],
             "derniere_sequence_acceptee":11,
             "positions":[{"index":1,"client_id":"c10","sequence":10,"statut":"acceptee","qualite":"fiable","motifs":[]},
                          {"index":2,"client_id":"c11","sequence":11,"statut":"deja_recue"},
                          {"index":3,"client_id":"c12","sequence":12,"statut":"refusee","motif":"hors_service"}]}
        """))!!
        assertEquals("L1", a.lotClientId)
        assertEquals(11L, a.derniereSequenceAcceptee)
        assertEquals(3, a.positions.size)
        assertEquals("refusee", a.positions[2].statut)
        assertEquals("hors_service", a.positions[2].motif)
        assertEquals(12L, a.rejetees.single().sequence)
    }

    @Test
    fun `objet service ouvert, note non signee, absent`() {
        val ouvert = AnalyseReponses.service(el("""
            {"service":{"en_service":true,"session_id":"s1","collecte_autorisee":true,"driver_id":"d1","chauffeur_nom":"Alpha",
             "vehicle_id":"v1","immatriculation":"RC-1","poste_libelle":"Poste A","note_information_signee":true,
             "ouvert_le":"2026-11-22T06:00:00+00:00","fin_prevue_le":"2026-11-22T18:00:00+00:00","trip_id":null,"serveur_le":"2026-11-22T06:00:01+00:00"}}
        """))!!
        assertEquals("s1", ouvert.sessionId)
        assertEquals(true, ouvert.collecteAutorisee)
        assertEquals("Alpha", ouvert.chauffeurNom)
        assertNull(ouvert.tripIdEnCours)
        val note = AnalyseReponses.service(el("""{"service":{"en_service":true,"session_id":null,"collecte_autorisee":false,"driver_id":"d1","note_information_signee":false}}"""))!!
        assertNull(note.sessionId)
        assertEquals(false, note.noteInformationSignee)
        assertNull(AnalyseReponses.service(el("""{"autre":1}""")))
    }

    @Test
    fun `accuses de appareil_synchroniser`() {
        val r = AnalyseReponses.operations(el("""
            [{"rang":1,"client_id":"o1","fonction":"declarer_evenement_terrain","accuse":"accepte","statut":"accepte","code":null,
              "motif":null,"resultat":{"id":"e1","valeur":"e1"},"reessayable":false},
             {"rang":2,"client_id":"o2","accuse":"deja_recu","statut":"deja_recu","statut_origine":"accepte","resultat":{"id":"e2"},"reessayable":false},
             {"rang":3,"client_id":"o3","accuse":"refuse","statut":"refuse","code":"40P01","motif":"Erreur temporaire","reessayable":true}]
        """))!!
        assertEquals("e1", r[0].objetId)
        assertEquals("accepte", r[0].statut)
        assertEquals("accepte", r[1].statutOrigine)
        assertTrue(r[2].reessayable)
        assertEquals("Erreur temporaire", r[2].message)
    }

    @Test
    fun `erreur PostgREST, piece et chauffeurs`() {
        val e = AnalyseReponses.erreur(403, """{"code":"42501","message":"code chauffeur incorrect","details":null,"hint":null}""")
        assertEquals(403, e.http)
        assertEquals("42501", e.code)
        assertEquals("code chauffeur incorrect", e.message)
        assertEquals("Erreur HTTP 502", AnalyseReponses.erreur(502, "<html>").message)
        val p = AnalyseReponses.piece(el("""{"id":"p1","chemin":"evenement_operationnel/e1/p1.jpg","bucket":"pieces","statut":"en_attente","deja_enregistree":false}"""))!!
        assertEquals("evenement_operationnel/e1/p1.jpg", p.chemin)
        val c = AnalyseReponses.chauffeurs(el("""[{"driver_id":"d1","nom":"Alpha"},{"driver_id":"d2","nom":"Bah"}]"""))!!
        assertEquals(listOf("Alpha", "Bah"), c.map { it.nom })
    }

    @Test
    fun `parametres de declaration limites a la signature de chaque fonction`() {
        fun cles(t: TypeDeclaration, lat: Double?) = (AnalyseReponses.json.parseToJsonElement(
            ParametresDeclaration.json(t, "c1", "2026-11-22T10:00:00Z", null, lat, lat, "2026-11-22T09:59:50Z", null, "d1"),
        ) as JsonObject)
        val panne = cles(TypeDeclaration.PANNE, 8.1)
        assertEquals("panne", panne["type"]!!.jsonPrimitive.content)
        assertTrue("position_capture_le" in panne)
        assertFalse("phase" in panne)
        assertFalse("description" in panne) // valeur absente : cle omise
        val pause = cles(TypeDeclaration.PAUSE_FIN, null)
        assertEquals("fin", pause["phase"]!!.jsonPrimitive.content)
        assertFalse("type" in pause)
        assertFalse("latitude" in pause)
        assertFalse("position_capture_le" in pause)
        val arrivee = cles(TypeDeclaration.ARRIVEE, null)
        assertFalse("type" in arrivee || "phase" in arrivee)
        assertEquals(setOf("client_id", "capture_le", "driver_id"), arrivee.keys)
    }
}
