package gn.sigtb.terrain.coeur

import gn.sigtb.terrain.reseau.AnalyseReponses
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.time.Instant
import java.time.ZoneOffset

/** D-216 (declarations techniques), D-217 (controle avant depart), D-214 (espace agent). */
class ControleDepartEtDeclarationsTest {

    private fun migration(nom: String): String {
        val candidats = listOf("../../supabase/migrations", "../supabase/migrations", "supabase/migrations")
        val dossier = candidats.map { File(it) }.firstOrNull { it.isDirectory } ?: error("Dossier des migrations introuvable")
        return File(dossier, nom).readText()
    }

    // ------------------------------------------------------------------ declarations (D-216)

    @Test
    fun `types techniques avec les codes exacts du catalogue`() {
        val attendus = listOf(
            "panne", "probleme_freinage", "probleme_direction", "probleme_pneumatique", "probleme_electrique",
            "probleme_moteur", "fuite", "anomalie_securite", "accident", "immobilisation_signalee", "anomalie",
            "probleme_chargement", "observation",
        )
        assertEquals(attendus.toSet(), TypeDeclaration.codesLibres().toSet())
        assertEquals("Panne mecanique", TypeDeclaration.PANNE.libelle)
        assertEquals("Autre anomalie", TypeDeclaration.ANOMALIE.libelle)
        assertEquals(TypeDeclaration.PAUSE_DEBUT, TypeDeclaration.depuisCode("pause_debut"))
        assertEquals(TypeDeclaration.ARRIVEE, TypeDeclaration.depuisCode("arrivee"))
    }

    @Test
    fun `chaque code libre est au catalogue declaration_libre de la migration D-216`() {
        val sql = migration("20261230100000_declarations_techniques.sql")
        val bloc = sql.substringAfter("INSERT INTO public.evenements_types").substringBefore("ON CONFLICT")
        TypeDeclaration.codesLibres().forEach { code ->
            val ligne = Regex("\\('$code',[^\\n]*true\\)").find(bloc)
            assertNotNull("$code absent du catalogue declaration_libre", ligne)
        }
    }

    @Test
    fun `description obligatoire pour observation et autre anomalie`() {
        assertNotNull(TypeDeclaration.valider(TypeDeclaration.OBSERVATION, " "))
        assertNotNull(TypeDeclaration.valider(TypeDeclaration.ANOMALIE, null))
        assertNull(TypeDeclaration.valider(TypeDeclaration.ANOMALIE, "Bruit a l'essieu"))
        assertNull(TypeDeclaration.valider(TypeDeclaration.PROBLEME_FREINAGE, null))
        assertNotNull(TypeDeclaration.valider(TypeDeclaration.PANNE, "x".repeat(1001)))
    }

    // ------------------------------------------------------------------ controle avant depart (D-217)

    private val p1 = PointControle("p1", "Freins", "freinage", true, 1)
    private val p2 = PointControle("p2", "Pneus", "pneumatique", false, 2)

    @Test
    fun `chaque point doit avoir une reponse et un non conforme une observation`() {
        val pts = listOf(p1, p2)
        assertNotNull(ControleDepart.valider(emptyList(), emptyMap(), null, null))
        assertNotNull(ControleDepart.valider(pts, mapOf("p1" to ReponsePoint("p1", ResultatPoint.CONFORME)), null, null))
        val nc = mapOf(
            "p1" to ReponsePoint("p1", ResultatPoint.NON_CONFORME, "  "),
            "p2" to ReponsePoint("p2", ResultatPoint.SANS_OBJET),
        )
        assertTrue(ControleDepart.valider(pts, nc, null, null)!!.contains("Observation obligatoire"))
        val ok = nc + ("p1" to ReponsePoint("p1", ResultatPoint.NON_CONFORME, "Pedale molle"))
        assertNull(ControleDepart.valider(pts, ok, "120345", "RAS"))
        assertTrue(ControleDepart.observationObligatoire(ResultatPoint.NON_CONFORME))
        assertFalse(ControleDepart.observationObligatoire(ResultatPoint.CONFORME))
        assertFalse(ControleDepart.observationObligatoire(ResultatPoint.SANS_OBJET))
    }

    @Test
    fun `compteur facultatif, fini, positif ou nul`() {
        val pts = listOf(p1)
        val r = mapOf("p1" to ReponsePoint("p1", ResultatPoint.CONFORME))
        assertNull(ControleDepart.valider(pts, r, "", null))
        assertNull(ControleDepart.valider(pts, r, "1234,5", null))
        assertNotNull(ControleDepart.valider(pts, r, "-3", null))
        assertNotNull(ControleDepart.valider(pts, r, "abc", null))
        assertEquals(1234.5, ControleDepart.compteur("1234,5")!!, 0.0)
        assertNull(ControleDepart.compteur("NaN"))
    }

    @Test
    fun `parametres conformes au contrat 7_3`() {
        val reponses = listOf(
            ReponsePoint("p1", ResultatPoint.NON_CONFORME, " Pedale molle "),
            ReponsePoint("p2", ResultatPoint.CONFORME, null),
        )
        val o = Json.parseToJsonElement(
            ControleDepart.parametres("c-1", "2026-11-24T05:50:00Z", reponses, 120345.0, " "),
        ).jsonObject
        assertEquals(setOf("client_id", "capture_le", "points", "compteur_km"), o.keys)
        val pts = o.getValue("points").jsonArray
        assertEquals("non_conforme", pts[0].jsonObject.getValue("resultat").jsonPrimitive.content)
        assertEquals("Pedale molle", pts[0].jsonObject.getValue("observation").jsonPrimitive.content)
        assertFalse("observation" in pts[1].jsonObject)
        val sansCompteur = Json.parseToJsonElement(ControleDepart.parametres("c", "t", reponses, null, "Note")).jsonObject
        assertEquals(setOf("client_id", "capture_le", "points", "note"), sansCompteur.keys)
    }

    @Test
    fun `cles envoyees presentes dans la signature et fonction en liste blanche appareil`() {
        val sql = migration("20261230110000_controle_depart_par_type.sql")
        val debut = sql.indexOf("CREATE OR REPLACE FUNCTION public.${ControleDepart.FONCTION}(")
        assertTrue(debut >= 0)
        val signature = Regex("\\bp_[a-z_]+").findAll(sql.substring(debut, sql.indexOf("RETURNS", debut))).map { it.value }.toSet()
        val cles = Json.parseToJsonElement(ControleDepart.parametres("c", "t",
            listOf(ReponsePoint("p", ResultatPoint.CONFORME)), 1.0, "n")).jsonObject.keys
        cles.forEach { k -> assertTrue("p_$k absent", "p_$k" in signature) }
        assertTrue(Regex("\\('${ControleDepart.FONCTION}'.*?ARRAY\\['appareil'\\]\\)", RegexOption.DOT_MATCHES_ALL).containsMatchIn(sql))
    }

    @Test
    fun `valeurs locales relues a l'identique`() {
        val reponses = listOf(ReponsePoint("p1", ResultatPoint.SANS_OBJET), ReponsePoint("p2", ResultatPoint.NON_CONFORME, "Usure"))
        val v = ControleDepart.decoderValeurs(ControleDepart.encoderValeurs(reponses, 10.0))!!
        assertEquals(reponses, v.reponses)
        assertEquals(10.0, v.compteurKm!!, 0.0)
        assertNull(ControleDepart.decoderValeurs("{}"))
        assertEquals("2 point(s), 1 non conforme(s) ; compteur 10 km", ControleDepart.resume(ControleDepart.encoderValeurs(reponses, 10.0)))
    }

    private val zone = ZoneOffset.UTC
    private fun ms(iso: String) = Instant.parse(iso).toEpochMilli()

    @Test
    fun `mise en avant quand exige et aucun controle du jour`() {
        val maintenant = ms("2026-11-24T08:00:00Z")
        assertNull(ControleDepart.dernierDuJour(null, null, emptyList(), maintenant, zone))
        assertTrue(ControleDepart.aMettreEnAvant(true, null))
        assertFalse(ControleDepart.aMettreEnAvant(false, null))

        // Controle d'hier : ne compte pas.
        val hier = DernierControle("c0", ms("2026-11-23T18:00:00Z"), "conforme", "bureau")
        assertNull(ControleDepart.dernierDuJour(hier, maintenant, emptyList(), maintenant, zone))

        // Controle du jour conforme au serveur : plus de mise en avant.
        val jour = DernierControle("c1", ms("2026-11-24T06:00:00Z"), "conforme", "tablette")
        val d = ControleDepart.dernierDuJour(jour, maintenant, emptyList(), maintenant, zone)
        assertEquals("conforme", d!!.resultat)
        assertFalse(ControleDepart.aMettreEnAvant(true, d))

        // Dernier non conforme : depart refuse, le bouton reste en avant.
        val nc = ControleDepart.dernierDuJour(jour.copy(resultat = "non_conforme"), maintenant, emptyList(), maintenant, zone)
        assertTrue(ControleDepart.aMettreEnAvant(true, nc))
    }

    @Test
    fun `controle local du jour compte, refuse non`() {
        val maintenant = ms("2026-11-24T08:00:00Z")
        val enFile = ControleDuJour(ms("2026-11-24T07:00:00Z"), null, "tablette", StatutDeclaration.EN_ATTENTE)
        val refuse = ControleDuJour(ms("2026-11-24T07:30:00Z"), null, "tablette", StatutDeclaration.ERREUR_DEFINITIVE)
        val d = ControleDepart.dernierDuJour(null, null, listOf(enFile, refuse), maintenant, zone)
        assertEquals(enFile, d)
        assertFalse(ControleDepart.aMettreEnAvant(true, d))
        assertNull(ControleDepart.dernierDuJour(null, null, listOf(refuse), maintenant, zone))
    }

    @Test
    fun `lecture des points et copie hors ligne`() {
        val texte = """{"serveur_le":"2026-11-24T06:00:00Z","vehicule":{"id":"v","immatriculation":"RC-1","type":"tipper"},
            "controle_depart_exige":true,
            "points":[{"id":"b","libelle":"Pneus","categorie":"pneumatique","bloquant":false,"ordre":2},
                      {"id":"a","libelle":"Freins","categorie":"freinage","bloquant":true,"ordre":1}],
            "dernier_controle_du_jour":{"id":"c","effectue_le":"2026-11-24T05:50:00+00:00","resultat":"reserves","source":"tablette"}}"""
        val l = AnalyseReponses.lecturePointsControle(AnalyseReponses.json.parseToJsonElement(texte), 1000L)!!
        assertTrue(l.exige)
        assertEquals("tipper", l.vehiculeType)
        assertEquals("reserves", l.dernierDuJour!!.resultat)
        assertEquals(listOf("a", "b"), ControleDepart.points(l, null).map { it.id })

        // Copie hors ligne plus recente que la lecture : elle prevaut.
        val listes = ListesTerrain(serveurLeMs = null, recueLeMs = 2000L,
            pointsControleDepart = listOf(PointControle("z", "Feux")), controleDepartExige = false)
        assertEquals(listOf("z"), ControleDepart.points(l, listes).map { it.id })
        assertFalse(ControleDepart.exige(l, listes))
        assertTrue(ControleDepart.exige(l, listes.copy(recueLeMs = 500L)))
        assertTrue(ControleDepart.points(null, null).isEmpty())
    }

    @Test
    fun `listes terrain portent points et exigence, champ absent reste null`() {
        val avec = """{"serveur_le":"2026-11-24T06:00:00Z","vehicule":{"immatriculation":"RC-1","type":"tipper"},
            "causes_immobilisation":[],"points_controle_depart":[{"id":"a","libelle":"Freins"}],"controle_depart_exige":true}"""
        val l = AnalyseReponses.listes(AnalyseReponses.json.parseToJsonElement(avec), 1L)!!
        assertEquals("tipper", l.vehiculeType)
        assertEquals(1, l.pointsControleDepart!!.size)
        assertTrue(l.controleDepartExige)
        val sans = AnalyseReponses.listes(AnalyseReponses.json.parseToJsonElement("""{"causes_immobilisation":[]}"""), 1L)!!
        assertNull(sans.pointsControleDepart)
        assertFalse(sans.controleDepartExige)
    }

    @Test
    fun `objet du controle rendu par la porte cible les photos`() {
        val texte = """[{"client_id":"c","accuse":"accepte","resultat":{"valeur":{"controle_id":"k","evenement_id":"e9","resultat":"conforme","deja_recu":false}}}]"""
        val r = AnalyseReponses.operations(AnalyseReponses.json.parseToJsonElement(texte))!!
        assertEquals("e9", r.single().objetId)
    }

    // ------------------------------------------------------------------ espace agent (D-214)

    @Test
    fun `adresse de l'espace agent derivee du serveur configure`() {
        assertEquals("https://sigtb.infranetgn.com/", EspaceAgent.adresse("https://sigtb.infranetgn.com"))
        assertEquals("https://sigtb.infranetgn.com/", EspaceAgent.adresse("https://sigtb.infranetgn.com/"))
        assertNull(EspaceAgent.adresse(""))
        assertNull(EspaceAgent.adresse("ftp://x"))
        assertNull(EspaceAgent.adresse("https://"))
        assertNull(EspaceAgent.adresse(null))
    }

    @Test
    fun `controle propose au chauffeur seulement, juste apres le service`() {
        assertEquals(ActionAccueil.CONTROLE, Profil.CHAUFFEUR.actions[1])
        assertFalse(ActionAccueil.CONTROLE in Profil.PESEUR.actions)
    }
}
