package gn.sigtb.terrain.coeur

import gn.sigtb.terrain.reseau.AnalyseReponses
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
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

/** Application 0.6.0 : arrets (D-231), releve et defauts (D-232), messages courts et pneu (D-234). */
class ChauffeurArretsReleveTest {

    private fun migration(nom: String): String {
        val candidats = listOf("../../supabase/migrations", "../supabase/migrations", "supabase/migrations")
        val dossier = candidats.map { File(it) }.firstOrNull { it.isDirectory } ?: error("Dossier des migrations introuvable")
        return File(dossier, nom).readText()
    }

    private fun parametresSignature(sql: String, fonction: String): Set<String> {
        val debut = sql.indexOf("CREATE OR REPLACE FUNCTION public.$fonction(")
        assertTrue("fonction $fonction absente de la migration", debut >= 0)
        val fin = sql.indexOf("RETURNS", debut)
        return Regex("\\bp_[a-z_]+").findAll(sql.substring(debut, fin)).map { it.value }.toSet()
    }

    private fun cles(params: String): Set<String> = Json.parseToJsonElement(params).jsonObject.keys

    private val contexte = ContexteSaisie(9.5, -13.6, "2026-11-24T06:19:50Z", "trip-1", "drv-1")

    // ------------------------------------------------------------------ contrat serveur

    @Test
    fun `chaque cle envoyee est un parametre de la signature deployee`() {
        val arrets = migration("20261231120000_temps_arrets.sql")
        val releve = migration("20261231100000_defauts_releve.sql")
        val messages = migration("20261231130000_charge_messages.sql")
        val cas = listOf(
            Triple(arrets, Arrets.FONCTION, Arrets.parametres(Arrets.Valeurs(PhaseArret.DEBUT, "attente_chargement", "Attente"),
                "c1", "2026-11-24T06:20:00Z", "file longue", contexte)),
            Triple(releve, Releve.FONCTION, Releve.parametres(Releve.Valeurs(120400.0, "km", "moitie", listOf("d1")),
                "c2", "2026-11-24T17:55:00Z", "RAS")),
            Triple(messages, MessagesCourts.FONCTION, MessagesCourts.parametres("file_pesee", "c3", "2026-11-24T06:10:00Z", "t", "d")),
            Triple(messages, PneusPosition.FONCTION, PneusPosition.parametres("E2-GE", "c4", "2026-11-24T06:20:00Z", "Crevaison", contexte)),
        )
        cas.forEach { (sql, f, params) ->
            val signature = parametresSignature(sql, f)
            cles(params).forEach { k -> assertTrue("$f : p_$k absent de la signature", "p_$k" in signature) }
        }
    }

    @Test
    fun `fonctions en liste blanche pour l'appareil`() {
        listOf(
            "20261231120000_temps_arrets.sql" to Arrets.FONCTION,
            "20261231100000_defauts_releve.sql" to Releve.FONCTION,
            "20261231130000_charge_messages.sql" to MessagesCourts.FONCTION,
            "20261231130000_charge_messages.sql" to PneusPosition.FONCTION,
        ).forEach { (m, f) ->
            val ligne = Regex("\\('$f'.*?ARRAY\\['appareil'\\]\\)", RegexOption.DOT_MATCHES_ALL).find(migration(m))
            assertNotNull("$f absente de la liste blanche appareil", ligne)
        }
    }

    // ------------------------------------------------------------------ arrets (D-231)

    private val lecture = LectureCodesArret(
        serveurLeMs = 1_000L, recueLeMs = 1_000L,
        codes = listOf(CodeArret("attente_chargement", "Attente au chargement"), CodeArret("pause_repas", "Pause repas")),
    )

    @Test
    fun `etat de l'arret depuis le serveur`() {
        assertNull(Arrets.enCours(null, emptyList()))
        assertNull(Arrets.enCours(lecture, emptyList()))
        val ouvert = lecture.copy(arretOuvert = ArretServeur("e1", "pause_repas", "Pause repas", 500L, "c0"))
        val a = Arrets.enCours(ouvert, emptyList())!!
        assertEquals("pause_repas", a.code)
        assertEquals(500L, a.debutLeMs)
        assertFalse(a.enAttente)
    }

    @Test
    fun `un debut local en attente ouvre l'arret, une fin locale le ferme`() {
        val debut = ArretLocal("c1", PhaseArret.DEBUT, "attente_chargement", "Attente au chargement", 2_000L, StatutDeclaration.EN_ATTENTE)
        val a = Arrets.enCours(lecture, listOf(debut))!!
        assertEquals("attente_chargement", a.code)
        assertTrue(a.enAttente)
        val fin = ArretLocal("c2", PhaseArret.FIN, "attente_chargement", null, 3_000L, StatutDeclaration.EN_ATTENTE)
        assertNull(Arrets.enCours(lecture, listOf(debut, fin)))
        // Fin locale non encore envoyee, alors que le serveur voit encore l'arret ouvert : ferme.
        val ouvert = lecture.copy(recueLeMs = 4_000L, arretOuvert = ArretServeur("e1", "attente_chargement", "Attente", 2_000L, "c1"))
        assertNull(Arrets.enCours(ouvert, listOf(debut.copy(statut = StatutDeclaration.SYNCHRONISEE), fin)))
    }

    @Test
    fun `un arret refuse est ignore, une lecture plus recente fait foi`() {
        val refuse = ArretLocal("c1", PhaseArret.DEBUT, "pause_repas", "Pause repas", 2_000L, StatutDeclaration.A_ARBITRER)
        assertNull(Arrets.enCours(lecture, listOf(refuse)))
        // Debut confirme puis ferme au bureau ou par une autre tablette : la lecture posterieure fait foi.
        val confirme = refuse.copy(statut = StatutDeclaration.SYNCHRONISEE)
        assertNull(Arrets.enCours(lecture.copy(recueLeMs = 5_000L), listOf(confirme)))
        assertNotNull(Arrets.enCours(lecture, listOf(confirme)))
    }

    @Test
    fun `validation du debut et de la fin`() {
        assertNull(Arrets.validerDebut("pause_repas", lecture.codes, null, null))
        assertNotNull(Arrets.validerDebut(null, lecture.codes, null, null))
        assertNotNull(Arrets.validerDebut("inconnu", lecture.codes, null, null))
        assertNotNull(Arrets.validerDebut("pause_repas", lecture.codes, ArretEnCours("x", null, 1L, false), null))
        assertNotNull(Arrets.validerDebut("pause_repas", lecture.codes, null, "x".repeat(2001)))
        assertNotNull(Arrets.validerFin(null))
        assertNull(Arrets.validerFin(ArretEnCours("x", null, 1L, false)))
    }

    @Test
    fun `parametres de l'arret, file locale et duree`() {
        val v = Arrets.decoderValeurs("arret_fin", Arrets.encoderValeurs(PhaseArret.FIN, "pause_repas", "Pause repas"))!!
        assertEquals(PhaseArret.FIN, v.phase)
        assertEquals("pause_repas", v.code)
        assertNull(Arrets.decoderValeurs("panne", null))
        val o = Json.parseToJsonElement(Arrets.parametres(v, "c1", "2026-11-24T06:20:00Z", "  ", ContexteSaisie(1.0, 2.0, null))).jsonObject
        assertEquals("fin", o["phase"]!!.jsonPrimitive.content)
        assertEquals("pause_repas", o["code"]!!.jsonPrimitive.content)
        assertFalse("description vide non envoyee", o.containsKey("description"))
        assertFalse("position sans heure non envoyee", o.containsKey("latitude"))
        assertEquals("5 min", Arrets.duree(0L, 5 * 60_000L))
        assertEquals("1 h 05", Arrets.duree(0L, 65 * 60_000L))
        assertNull(Arrets.duree(null, 1L))
    }

    @Test
    fun `lecture appareil_codes_arret`() {
        val e = Json.parseToJsonElement("""{"serveur_le":"2026-11-24T06:00:00+00:00",
            "codes":[{"code":"pause_repas","libelle":"Pause repas","classe":"pause"}],
            "arret_ouvert":{"evenement_id":"e1","code":"pause_repas","libelle":"Pause repas","debut_le":"2026-11-24T05:50:00+00:00","client_id":"c1"}}""")
        val l = AnalyseReponses.codesArret(e, 42L)!!
        assertEquals(1, l.codes.size)
        assertEquals("pause", l.codes[0].classe)
        assertEquals("c1", l.arretOuvert?.clientId)
        assertNotNull(l.arretOuvert?.debutLeMs)
        assertNull(AnalyseReponses.codesArret(Json.parseToJsonElement("""{"arret_ouvert":null}"""), 1L))
        assertNull(AnalyseReponses.codesArret(Json.parseToJsonElement("""{"codes":[],"arret_ouvert":null}"""), 1L)!!.arretOuvert)
    }

    // ------------------------------------------------------------------ releve et defauts (D-232)

    @Test
    fun `validation de la releve`() {
        assertNull(Releve.valider("120400", "km", "moitie", listOf("d1"), "RAS"))
        assertNull(Releve.valider("1234,5", "heure", null, emptyList(), null))
        assertNotNull(Releve.valider("", "km", null, emptyList(), null))
        assertNotNull(Releve.valider("abc", "km", null, emptyList(), null))
        assertNotNull(Releve.valider("-1", "km", null, emptyList(), null))
        assertNotNull(Releve.valider("100", null, null, emptyList(), null))
        assertNotNull(Releve.valider("100", "litre", null, emptyList(), null))
        assertNotNull(Releve.valider("100", "km", "demi", emptyList(), null))
        assertNotNull(Releve.valider("100", "km", null, (1..101).map { "d$it" }, null))
        assertNotNull(Releve.valider("100", "km", null, emptyList(), "x".repeat(2001)))
    }

    @Test
    fun `niveaux de carburant identiques a la contrainte serveur`() {
        val sql = migration("20261231100000_defauts_releve.sql")
        NiveauCarburant.entries.forEach { assertTrue(it.code, sql.contains("'${it.code}'")) }
        assertEquals(NiveauCarburant.entries.map { it.code }, Releve.niveaux(null).map { it.code })
    }

    @Test
    fun `parametres de la releve, sans valeur absente`() {
        val v = Releve.decoderValeurs(Releve.encoderValeurs(Releve.Valeurs(120400.0, "km", null, listOf("d1", "d1"))))!!
        assertEquals(listOf("d1"), v.defauts)
        val o = Json.parseToJsonElement(Releve.parametres(v, "c1", "2026-11-24T17:55:00Z", null)).jsonObject
        assertEquals(120400.0, o["compteur"]!!.jsonPrimitive.content.toDouble(), 0.0)
        assertEquals("km", o["unite_compteur"]!!.jsonPrimitive.content)
        assertEquals(1, o["defauts_constates"]!!.jsonArray.size)
        assertFalse(o.containsKey("niveau_carburant"))
        assertFalse(o.containsKey("remarque"))
        val sans = Json.parseToJsonElement(Releve.parametres(v.copy(defauts = emptyList()), "c1", "t", " ")).jsonObject
        assertFalse(sans.containsKey("defauts_constates"))
        assertTrue(Releve.resume(Releve.encoderValeurs(v)).contains("120400 km"))
    }

    @Test
    fun `lectures de la derniere releve et des defauts ouverts`() {
        val e = Json.parseToJsonElement("""{"serveur_le":"2026-11-24T18:00:00Z","vehicule":{"id":"v"},
            "derniere_releve":{"id":"r1","capture_le":"2026-11-24T17:55:00Z","chauffeur":{"id":"d","nom":"Bah"},
              "compteur":{"valeur":120400,"unite":"km"},"niveau_carburant":"moitie","declaratif":true,
              "defauts_constates":["d1"],"remarque":null,"incoherences":[]},
            "defauts_ouverts":[{"id":"d1","point_id":"p","libelle":"Freins","bloquant":true,"observation":"Molle","nb_constats":2}]}""")
        val l = AnalyseReponses.lectureReleve(e, 10L)!!
        assertEquals("Bah", l.derniere?.chauffeurNom)
        assertEquals(120400.0, l.derniere?.compteur)
        assertEquals("1/2 (estimation du chauffeur)", Releve.libelleNiveau(l.derniere?.niveauCarburant))
        assertEquals(1, l.defautsOuverts.size)
        assertTrue(l.defautsOuverts[0].bloquant)
        val aucune = AnalyseReponses.lectureReleve(Json.parseToJsonElement("""{"derniere_releve":null,"defauts_ouverts":[]}"""), 1L)!!
        assertNull(aucune.derniere)
        assertNull(AnalyseReponses.lectureReleve(Json.parseToJsonElement("""{"defauts_ouverts":[]}"""), 1L))
    }

    @Test
    fun `defauts ouverts de la source la plus recente`() {
        val d = DefautOuvert("d1", "Freins")
        val controle = LecturePointsControle(serveurLeMs = null, recueLeMs = 5L, defautsOuverts = listOf(d))
        val listes = ListesTerrain(serveurLeMs = null, recueLeMs = 9L, defautsOuverts = emptyList())
        assertEquals(0, Releve.defautsOuverts(controle, listes, null)!!.defauts.size)
        assertEquals(1, Releve.defautsOuverts(controle, listes.copy(recueLeMs = 1L), null)!!.defauts.size)
        assertNull(Releve.defautsOuverts(LecturePointsControle(null, 5L), ListesTerrain(null, 9L), null))
    }

    // ------------------------------------------------------------------ listes, messages et pneus (D-234)

    @Test
    fun `listes terrain avec les champs D-232 et D-234`() {
        val e = Json.parseToJsonElement("""{"serveur_le":"2026-11-24T06:00:00Z","causes_immobilisation":[],
            "defauts_ouverts":[],"derniere_releve":null,"niveaux_carburant":[{"code":"reserve","libelle":"Reserve"}],
            "messages_courts":[{"code":"j_arrive","libelle":"J'arrive"}],
            "positions_pneus":{"configuration":null,"a_verifier":null,"positions":[],"note":"Aucun plan"}}""")
        val l = AnalyseReponses.listes(e, 3L)!!
        assertEquals(listOf(Choix("j_arrive", "J'arrive")), l.messagesCourts)
        assertTrue(l.derniereReleveFournie)
        assertNull(l.derniereReleve)
        assertEquals("Aucun plan", l.positionsPneus?.note)
        assertEquals(1, l.niveauxCarburant.size)
        val ancien = AnalyseReponses.listes(Json.parseToJsonElement("""{"causes_immobilisation":[]}"""), 3L)!!
        assertNull(ancien.messagesCourts)
        assertNull(ancien.positionsPneus)
        assertNull(ancien.defautsOuverts)
        assertFalse(ancien.derniereReleveFournie)
    }

    @Test
    fun `message court et valeurs locales`() {
        val m = MessagesCourts.decoder(MessagesCourts.encoderValeurs(Choix("file_pesee", "File a la pesee")))!!
        assertEquals("file_pesee", m.code)
        val o = Json.parseToJsonElement(MessagesCourts.parametres("file_pesee", "c", "t", null, "d")).jsonObject
        assertEquals(setOf("client_id", "capture_le", "code", "driver_id"), o.keys)
    }

    private val plan = PositionsPneus("CFG-6X4", listOf(
        PositionPneu("E1-G", "Essieu 1 gauche", 1, "gauche", "simple"),
        PositionPneu("E1-D", "Essieu 1 droite", 1, "droite", "simple"),
        PositionPneu("E2-GI", "Essieu 2 gauche interieure", 2, "gauche", "interieure"),
        PositionPneu("E2-GE", "Essieu 2 gauche exterieure", 2, "gauche", "exterieure"),
        PositionPneu("E2-DI", "Essieu 2 droite interieure", 2, "droite", "interieure"),
        PositionPneu("E2-DE", "Essieu 2 droite exterieure", 2, "droite", "exterieure"),
        PositionPneu("SECOURS", "Roue de secours", null, null, null, secours = true),
    ))

    @Test
    fun `position du pneu verifiee contre le plan, libre sans plan`() {
        assertEquals("E2-GE", PneusPosition.normaliser("  e2-ge "))
        assertEquals("AVANT GAUCHE", PneusPosition.normaliser("avant   gauche"))
        assertNull(PneusPosition.normaliser("  "))
        assertNull(PneusPosition.valider(" e2-ge", plan))
        assertNotNull(PneusPosition.valider("E9-X", plan))
        assertNull(PneusPosition.valider("avant gauche", PositionsPneus(positions = emptyList(), note = "Aucun plan")))
        assertNull(PneusPosition.valider("avant gauche", null))
        assertNotNull(PneusPosition.valider("x".repeat(41), null))
        assertNull(PneusPosition.valider(null, plan))
        assertNull(PneusPosition.encoderValeurs(" "))
        assertEquals("E1-G", PneusPosition.positionDe(PneusPosition.encoderValeurs("e1-g")))
    }

    @Test
    fun `schema par essieu, exterieur au bord, secours a part`() {
        val s = PneusPosition.schema(plan)!!
        assertEquals(2, s.size)
        assertEquals(listOf("E2-GE", "E2-GI"), s[1].gauche.map { it.code })
        assertEquals(listOf("E2-DI", "E2-DE"), s[1].droite.map { it.code })
        assertEquals(listOf("SECOURS"), PneusPosition.secours(plan).map { it.code })
        assertNull(PneusPosition.schema(PositionsPneus(positions = listOf(PositionPneu("X", "X")))))
    }

    @Test
    fun `refus du serveur lisibles`() {
        assertTrue(MotifsServeur.lisible("arret_deja_ouvert : arret pause en cours depuis 06:00")!!.startsWith("Un arret est deja en cours"))
        assertTrue(MotifsServeur.lisible("code_inconnu : code d'arret inconnu (x)")!!.contains("Motif d'arret inconnu"))
        assertTrue(MotifsServeur.lisible("ordre_arret : fin anterieure")!!.contains("Fin anterieure"))
        assertTrue(MotifsServeur.lisible("position_inconnue : E9")!!.contains("plan d'essieux"))
        assertEquals("autre motif", MotifsServeur.lisible("autre motif"))
        assertNull(MotifsServeur.lisible(null))
    }

    @Test
    fun `accueil du chauffeur avec arret, messages et releve`() {
        val a = Profil.CHAUFFEUR.actions
        assertTrue(ActionAccueil.ARRET in a && ActionAccueil.MESSAGES in a && ActionAccueil.RELEVE in a)
        assertTrue(a.indexOf(ActionAccueil.ARRET) < a.indexOf(ActionAccueil.TICKET))
        assertFalse(ActionAccueil.ARRET in Profil.PESEUR.actions)
    }

    @Test
    fun `objet de la reponse de la releve pour les photos`() {
        val rep = Json.parseToJsonElement("""[{"client_id":"op","accuse":"accepte","resultat":{"valeur":{"releve_id":"r","evenement_id":"ev"}}}]""")
        assertEquals("ev", AnalyseReponses.operations(rep)!![0].objetId)
        assertTrue((rep.jsonArray[0] as JsonObject).containsKey("resultat"))
    }
}
