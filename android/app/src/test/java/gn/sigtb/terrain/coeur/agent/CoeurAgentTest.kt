package gn.sigtb.terrain.coeur.agent

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.util.Base64

/** Fabrique de jetons de test (signature factice : l'application ne la verifie pas, le serveur si). */
object Jetons {
    const val A = "00000000-0000-4000-d283-000000000001"
    const val B = "00000000-0000-4000-d283-000000000002"
    fun de(sujet: String, expireS: Long = 4_102_444_800L, marque: String = "x"): String {
        val e = Base64.getUrlEncoder().withoutPadding()
        val entete = e.encodeToString("""{"alg":"HS256","typ":"JWT"}""".toByteArray())
        val corps = e.encodeToString("""{"sub":"$sujet","exp":$expireS,"role":"authenticated","m":"$marque"}""".toByteArray())
        return "$entete.$corps.signature"
    }
}

class JetonAccesTest {
    @Test
    fun `sujet et echeance lus, jeton mal forme refuse`() {
        val r = JetonAcces.lire(Jetons.de(Jetons.A.uppercase(), 1_000))
        assertEquals(Jetons.A, r?.sujet)
        assertEquals(1_000L, r?.expireS)
        assertNull(JetonAcces.lire("abc"))
        assertNull(JetonAcces.lire(null))
        assertNull(JetonAcces.lire("a.e30.b")) // {} : sans sujet
        assertNull(JetonAcces.lire(Jetons.de("pas-un-uuid")))
    }

    @Test
    fun `estDe compare le sujet a l'auteur`() {
        assertTrue(JetonAcces.estDe(Jetons.de(Jetons.A), Jetons.A))
        assertFalse(JetonAcces.estDe(Jetons.de(Jetons.B), Jetons.A))
        assertFalse(JetonAcces.estDe(null, Jetons.A))
    }

    @Test
    fun `renouvellement une minute avant l'echeance`() {
        val r = Revendications(Jetons.A, 1_000)
        assertFalse(JetonAcces.aRenouveler(r, 900_000))
        assertTrue(JetonAcces.aRenouveler(r, 940_000))
        assertTrue(JetonAcces.aRenouveler(Revendications(Jetons.A, null), 0))
    }
}

class CodeDeverrouillageTest {
    @Test
    fun `codes refuses et acceptes`() {
        assertNotNull(CodeDeverrouillage.valider("12345"))
        assertNotNull(CodeDeverrouillage.valider("12a456"))
        assertNotNull(CodeDeverrouillage.valider("111111"))
        assertNotNull(CodeDeverrouillage.valider("123456"))
        assertNotNull(CodeDeverrouillage.valider("987654"))
        assertNotNull(CodeDeverrouillage.valider("1234567890123"))
        assertNotNull(CodeDeverrouillage.valider("284917", "284918"))
        assertNull(CodeDeverrouillage.valider("284917", "284917"))
        assertNull(CodeDeverrouillage.valider("284917"))
    }

    @Test
    fun `empreinte verifiee, jamais le code en clair`() {
        val sel = ByteArray(16) { it.toByte() }
        val enc = CodeDeverrouillage.encoder(CodeDeverrouillage.empreinte("284917", sel, 10_000))
        assertFalse(enc.contains("284917"))
        assertTrue(CodeDeverrouillage.verifier("284917", enc))
        assertFalse(CodeDeverrouillage.verifier("284918", enc))
        assertFalse(CodeDeverrouillage.verifier("", enc))
        assertFalse(CodeDeverrouillage.verifier("284917", "autre"))
        // Meme code, autre sel : empreintes differentes (un agent ne peut pas reconnaitre le code d'un autre).
        val autre = CodeDeverrouillage.encoder(CodeDeverrouillage.empreinte("284917", ByteArray(16) { 7 }, 10_000))
        assertTrue(enc != autre)
    }
}

/** Accuses reels de la porte, captures le 2026-12-08 sur la base de rejeu (migration R6 appliquee). */
class AccusesAgentTest {
    private fun lire(s: String) = AccusesAgent.lire(Json.parseToJsonElement(s))!!.single()

    @Test
    fun `accepte et deja recu valent recu, avec l'objet cree`() {
        val a = lire("""[{"code": null, "rang": 1, "motif": null, "accuse": "accepte", "statut": "accepte", "fonction": "declarer_evenement_compte", "resultat": {"id": "a55abb44-2758-4b55-ad71-02179dba9f5f", "valeur": "a55abb44-2758-4b55-ad71-02179dba9f5f"}, "client_id": "fx-1", "reessayable": false, "regle_conflit": "arbitrage", "corrige_client_id": null}]""")
        assertEquals(IssueEnvoi.RECU, a.issue)
        assertEquals("a55abb44-2758-4b55-ad71-02179dba9f5f", a.objetId)
        assertEquals("fx-1", a.clientId)
        val d = lire("""[{"rang": 1, "motif": null, "accuse": "deja_recu", "statut": "deja_recu", "recu_le": "2026-12-08T14:36:29.363771+00:00", "fonction": "declarer_evenement_compte", "resultat": {"id": "a55abb44-2758-4b55-ad71-02179dba9f5f", "valeur": "a55abb44-2758-4b55-ad71-02179dba9f5f"}, "client_id": "fx-1", "reessayable": false, "statut_origine": "accepte", "corrige_client_id": null}]""")
        assertEquals(IssueEnvoi.RECU, d.issue)
        assertEquals("a55abb44-2758-4b55-ad71-02179dba9f5f", d.objetId)
    }

    @Test
    fun `a arbitrer, refus metier a corriger, operation interdite rejetee`() {
        val q = lire("""[{"code": "22023", "rang": 1, "motif": "Conflit a arbitrer par une personne : corps_invalide : type de declaration inconnu (inconnu)", "accuse": "a_arbitrer", "statut": "a_arbitrer", "fonction": "declarer_evenement_compte", "resultat": {"code": "22023", "message": "corps_invalide : type de declaration inconnu (inconnu)"}, "client_id": "fx-2", "reessayable": false, "regle_conflit": "arbitrage", "corrige_client_id": null}]""")
        assertEquals(IssueEnvoi.A_QUALIFIER, q.issue)
        assertNull(q.objetId)
        val c = lire("""[{"code": "22023", "rang": 1, "motif": "Source du pointage : bureau ou tablette", "accuse": "refuse", "statut": "refuse", "fonction": "pointer_base_vie", "resultat": {"code": "22023", "message": "Source du pointage : bureau ou tablette"}, "client_id": "fx-4", "reessayable": false, "regle_conflit": "arbitrage", "corrige_client_id": null}]""")
        assertEquals(IssueEnvoi.A_CORRIGER, c.issue)
        assertEquals("Source du pointage : bureau ou tablette", c.motif)
        val r = lire("""[{"code": "operation_interdite", "rang": 1, "motif": "Operation hors liste blanche de synchronisation : supprimer_tout", "accuse": "refuse", "statut": "refuse", "fonction": "supprimer_tout", "resultat": null, "client_id": "fx-3", "reessayable": false, "regle_conflit": null, "corrige_client_id": null}]""")
        assertEquals(IssueEnvoi.REJETE, r.issue)
        assertEquals(IssueEnvoi.REJETE, lire("""[{"client_id":"x","accuse":"refuse","code":"client_id_conflit"}]""").issue)
        assertEquals(IssueEnvoi.A_RENVOYER, lire("""[{"client_id":"x","accuse":"refuse","code":"40001","reessayable":true}]""").issue)
    }

    @Test
    fun `reponse qui n'est pas un tableau d'objets refusee`() {
        assertNull(AccusesAgent.lire(Json.parseToJsonElement("""{"a":1}""")))
        assertNull(AccusesAgent.lire(Json.parseToJsonElement("""[1]""")))
    }

    @Test
    fun `statuts en file`() {
        assertEquals(listOf("en_attente", "transmis"), StatutHistorique.EN_FILE)
        assertEquals(9, StatutHistorique.entries.size)
        assertEquals(false, StatutHistorique.ILLISIBLE.enFile)
    }
}

class RegleEnvoiTest {
    private val s = { id: String, auteur: String, t: Long -> SaisieEnFile(id, auteur, t) }

    @Test
    fun `lots successifs dans l'ordre global de capture, un seul auteur et son jeton par lot`() {
        val attente = listOf(s("b2", Jetons.B, 4), s("a1", Jetons.A, 1), s("a2", Jetons.A, 2), s("b1", Jetons.B, 3), s("a3", Jetons.A, 5))
        val ja = Jetons.de(Jetons.A)
        val jb = Jetons.de(Jetons.B)
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.A to ja, Jetons.B to jb))
        assertEquals(
            listOf(
                DecisionEnvoi.Envoyer(Jetons.A, ja, listOf("a1", "a2")),
                DecisionEnvoi.Envoyer(Jetons.B, jb, listOf("b1", "b2")),
                DecisionEnvoi.Envoyer(Jetons.A, ja, listOf("a3")),
            ),
            d,
        )
    }

    @Test
    fun `deux saisies d'une meme chaine ne partent jamais dans le meme lot`() {
        val ja = Jetons.de(Jetons.A)
        val attente = listOf(
            SaisieEnFile("sortie", Jetons.A, 1, "base_vie:X"), SaisieEnFile("autre", Jetons.A, 2, null),
            SaisieEnFile("retour", Jetons.A, 3, "base_vie:X"),
        )
        assertEquals(
            listOf(DecisionEnvoi.Envoyer(Jetons.A, ja, listOf("sortie", "autre")), DecisionEnvoi.Envoyer(Jetons.A, ja, listOf("retour"))),
            RegleEnvoi.planifier(attente, mapOf(Jetons.A to ja)),
        )
    }

    @Test
    fun `chaine deja bloquee par une page precedente - la saisie de la chaine attend, le reste part`() {
        val jb = Jetons.de(Jetons.B)
        val attente = listOf(SaisieEnFile("b-fin", Jetons.B, 5, "arret:X"), SaisieEnFile("b-autre", Jetons.B, 6, "arret:Y"))
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.B to jb), dejaBloquees = setOf("arret:X"))
        assertEquals(
            listOf(DecisionEnvoi.Envoyer(Jetons.B, jb, listOf("b-autre")), DecisionEnvoi.Retenues(Jetons.B, listOf("b-fin"))),
            d,
        )
    }

    @Test
    fun `chaine d'un engin - la suite attend une saisie anterieure non envoyee, le reste part`() {
        // A (sans jeton) pointe la sortie du camion X, puis B pointe le retour du meme camion.
        val attente = listOf(
            SaisieEnFile("a-sortie", Jetons.A, 1, "base_vie:X"),
            SaisieEnFile("b-retour", Jetons.B, 2, "base_vie:X"),
            SaisieEnFile("b-arret", Jetons.B, 3, "arret:X"),
            SaisieEnFile("b-probleme", Jetons.B, 4, null),
        )
        val jb = Jetons.de(Jetons.B)
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.A to null, Jetons.B to jb))
        assertEquals(DecisionEnvoi.Envoyer(Jetons.B, jb, listOf("b-arret", "b-probleme")), d.filterIsInstance<DecisionEnvoi.Envoyer>().single())
        assertEquals(DecisionEnvoi.ReconnexionRequise(Jetons.A, 1), d.filterIsInstance<DecisionEnvoi.ReconnexionRequise>().single())
        assertEquals(DecisionEnvoi.Retenues(Jetons.B, listOf("b-retour")), d.filterIsInstance<DecisionEnvoi.Retenues>().single())
    }

    @Test
    fun `jeton absent ou d'un autre compte - reconnexion requise, rien n'est envoye`() {
        val attente = listOf(s("a1", Jetons.A, 1), s("b1", Jetons.B, 2))
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.A to Jetons.de(Jetons.B), Jetons.B to null))
        assertEquals(setOf(Jetons.A, Jetons.B), d.filterIsInstance<DecisionEnvoi.ReconnexionRequise>().map { it.auteur }.toSet())
        assertTrue(d.none { it is DecisionEnvoi.Envoyer })
    }

    @Test
    fun `lots decoupes dans l'ordre de capture`() {
        val attente = (1..5).map { s("a$it", Jetons.A, (10 - it).toLong()) }
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.A to Jetons.de(Jetons.A)), taille = 2).map { (it as DecisionEnvoi.Envoyer).clientIds }
        assertEquals(listOf(listOf("a5", "a4"), listOf("a3", "a2"), listOf("a1")), d)
    }
}

class ScanSigtbTest {
    private val id = "0a1b2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d"

    /** Vecteurs produits par `contenuQr` et `analyserCode` de la PWA (vitest, 2026-12-08). */
    @Test
    fun `etiquettes SIGTB lues par leur chemin seulement`() {
        assertEquals(CodeLu.Fiche(ObjetScanne.ENGIN, id), ScanSigtb.analyser("https://exemple.invalid/flotte/engins/$id"))
        assertEquals(CodeLu.Fiche(ObjetScanne.PNEU, id), ScanSigtb.analyser("https://exemple.invalid/flotte/pneus/$id"))
        assertEquals(CodeLu.Fiche(ObjetScanne.ARTICLE, id), ScanSigtb.analyser("https://exemple.invalid/achats/stocks/article-$id"))
        assertTrue(ScanSigtb.analyser("https://exemple.invalid/vehicles/etiquettes/imprimer") is CodeLu.Refuse)
        assertTrue(ScanSigtb.analyser("https://autre.invalid/vehicles/$id?x=1") is CodeLu.Refuse)
        assertEquals(CodeLu.CodePneu("PN-000123"), ScanSigtb.analyser("pn-000123"))
        assertEquals(CodeLu.Texte("ABC 123"), ScanSigtb.analyser(" ABC 123 "))
        assertEquals(CodeLu.Vide, ScanSigtb.analyser("  "))
    }
}

class GestesTest {
    @Test
    fun `gestes affiches selon les droits lus, jamais sans droits lus ni sans formulaire`() {
        assertEquals(emptyList<Geste>(), Geste.permis(null, null))
        assertEquals(listOf(Geste.BASE_VIE, Geste.DEMANDE_ATELIER), Geste.permis(setOf("trips"), setOf("vehicles")))
        assertEquals(
            listOf(Geste.DECLARER_PROBLEME, Geste.ARRET, Geste.BASE_VIE, Geste.DEMANDE_ATELIER),
            Geste.permis(setOf("trips"), setOf("trips", "vehicles")),
        )
        // Probleme et arret : la lecture de l'exploitation suffit (has_module_view('trips') cote serveur)...
        assertEquals(listOf(Geste.DECLARER_PROBLEME, Geste.ARRET, Geste.DEMANDE_ATELIER), Geste.permis(emptySet(), setOf("trips", "vehicles")))
        // ... mais sans lecture des engins la liste des camions est vide : aucun geste (jamais d'action sans effet).
        assertEquals(emptyList<Geste>(), Geste.permis(setOf("trips"), setOf("trips")))
        assertEquals(listOf(Geste.BASE_VIE, Geste.DEMANDE_ATELIER), Geste.permis(setOf("planning"), setOf("vehicles")))
        assertEquals(listOf(Geste.DEMANDE_ATELIER), Geste.permis(emptySet(), setOf("vehicles")))
        assertEquals(emptyList<Geste>(), Geste.permis(setOf("hse"), setOf("finance")))
        assertTrue(Geste.entries.filter { it.disponible }.all { it.ecriture.isNotEmpty() || it.lecture.isNotEmpty() })
    }

    @Test
    fun `declaration d'un probleme - controles et arguments de la PWA`() {
        val maintenant = 1_765_200_000_000L
        val ok = DeclarationProbleme.Saisie("panne", "00000000-0000-4000-d283-0000000000b1", maintenant, "  Fuite  ")
        assertTrue(DeclarationProbleme.erreurs(ok, maintenant).isEmpty())
        val args = DeclarationProbleme.arguments(ok, "00000000-0000-4000-8000-000000000001")
        assertEquals("panne", args["p_type"]!!.jsonPrimitive.content)
        assertEquals("Fuite", args["p_description"]!!.jsonPrimitive.content)
        assertEquals("00000000-0000-4000-8000-000000000001", args["p_client_id"]!!.jsonPrimitive.content)
        assertEquals(setOf("p_client_id", "p_type", "p_vehicle_id", "p_capture_le", "p_description"), args.keys)
        val e = DeclarationProbleme.erreurs(DeclarationProbleme.Saisie("observation", null, maintenant + 3 * 60_000, " "), maintenant)
        assertEquals(setOf("vehicle_id", "survenu_le", "description"), e.keys)
        assertEquals(setOf("type"), DeclarationProbleme.erreurs(ok.copy(type = "inconnu"), maintenant).keys)
    }

    @Test
    fun `types identiques a ceux de la PWA`() {
        val f = listOf("../../src", "../src", "src").map { File(it, "components/Evenements/declarations.ts") }.firstOrNull { it.exists() }
        assertNotNull("declarations.ts de la PWA introuvable depuis ${File(".").absolutePath}", f)
        f!!
        val bloc = f.readText().substringAfter("TYPES_DECLARABLES").substringBefore("];")
        val codes = Regex("code: '([a-z_]+)'").findAll(bloc).map { it.groupValues[1] }.toList()
        assertEquals(codes, DeclarationProbleme.TYPES.map { it.code })
        val requis = Regex("'([a-z_]+)'").findAll(f.readText().substringAfter("DESCRIPTION_REQUISE").substringBefore(";")).map { it.groupValues[1] }.toSet()
        assertEquals(requis, DeclarationProbleme.DESCRIPTION_REQUISE)
    }

    @Test
    fun `jeton de test bien forme`() {
        val p = Json.parseToJsonElement(String(Base64.getUrlDecoder().decode(Jetons.de(Jetons.A).split('.')[1]))).jsonObject
        assertEquals(Jetons.A, p["sub"]!!.jsonPrimitive.content)
    }
}

class GestesAtelierBaseVieTest {
    private val maintenant = 1_765_200_000_000L
    private val v = "00000000-0000-4000-d283-0000000000b1"

    private fun pwa(chemin: String): String {
        val f = listOf("../../src", "../src", "src").map { File(it, chemin) }.firstOrNull { it.exists() }
        assertNotNull("$chemin introuvable", f)
        return f!!.readText()
    }

    @Test
    fun `demande a l'atelier - listes, controles et arguments de la PWA`() {
        val ts = pwa("components/Maintenance/demandesAtelier.ts")
        val cat = Regex("""\['([a-z_]+)', '""").findAll(ts.substringAfter("CATEGORIES_DEMANDE").substringBefore("];")).map { it.groupValues[1] }.toList()
        val grav = Regex("""\['([a-z_]+)', '""").findAll(ts.substringAfter("GRAVITES_DEMANDE").substringBefore("];")).map { it.groupValues[1] }.toList()
        assertEquals(cat, DemandeAtelier.CATEGORIES.map { it.first })
        assertEquals(grav, DemandeAtelier.GRAVITES.map { it.first })
        val ok = DemandeAtelier.Saisie(v, "moteur", "moyenne", " Bruit moteur ", maintenant, true)
        assertTrue(DemandeAtelier.erreurs(ok, maintenant).isEmpty())
        val a = DemandeAtelier.arguments(ok, "id-1")
        assertEquals("Bruit moteur", a["p_description"]!!.jsonPrimitive.content)
        assertEquals("true", a["p_immobilisant"]!!.jsonPrimitive.content)
        assertEquals(setOf("p_client_id", "p_vehicle_id", "p_categorie", "p_gravite", "p_description", "p_constate_le", "p_immobilisant"), a.keys)
        assertEquals(setOf("description"), DemandeAtelier.erreurs(ok.copy(description = "abc"), maintenant).keys)
        assertEquals(setOf("constate_le"), DemandeAtelier.erreurs(ok.copy(constateLeMs = maintenant + 6 * 60_000), maintenant).keys)
    }

    @Test
    fun `base vie - pointage de la tablette, type ferme, heure non future`() {
        val ok = PointageBaseVie.Saisie(v, "sortie", maintenant, "")
        assertTrue(PointageBaseVie.erreurs(ok, maintenant).isEmpty())
        val a = PointageBaseVie.arguments(ok)
        assertEquals("tablette", a["p_source"]!!.jsonPrimitive.content)
        assertEquals(setOf("p_vehicle", "p_type", "p_survenu_le", "p_appareil_le", "p_source"), a.keys)
        assertEquals(setOf("type"), PointageBaseVie.erreurs(ok.copy(type = "aller"), maintenant).keys)
        assertEquals(setOf("vehicle_id", "survenu_le"), PointageBaseVie.erreurs(ok.copy(vehicleId = null, survenuLeMs = maintenant + 10 * 60_000), maintenant).keys)
    }
}

class DeclarationArretTest {
    private val maintenant = 1_800_000_000_000L
    private val codes = setOf("RO-PAU", "IN-PAN")
    private val debut = DeclarationArret.Saisie("00000000-0000-4000-8000-0000000000aa", "debut", "RO-PAU", maintenant, " Pause repas ")

    @Test
    fun `un debut exige un code connu et envoie le code`() {
        val args = DeclarationArret.arguments(debut, "00000000-0000-4000-8000-000000000010", codes)
        assertEquals(setOf("p_client_id", "p_vehicle_id", "p_capture_le", "p_phase", "p_code", "p_description"), args.keys)
        assertEquals("debut", args["p_phase"]!!.jsonPrimitive.content)
        assertEquals("RO-PAU", args["p_code"]!!.jsonPrimitive.content)
        assertEquals("Pause repas", args["p_description"]!!.jsonPrimitive.content)
        assertEquals(setOf("code"), DeclarationArret.erreurs(debut.copy(code = null), maintenant, codes).keys)
        assertEquals(setOf("code"), DeclarationArret.erreurs(debut.copy(code = "XX-INC"), maintenant, codes).keys)
        // Codes jamais lus : aucun debut possible.
        assertEquals(setOf("code"), DeclarationArret.erreurs(debut, maintenant, emptySet()).keys)
    }

    @Test
    fun `une fin n envoie aucun code, le serveur reprend celui de l arret en cours`() {
        val fin = debut.copy(phase = "fin", code = "IN-PAN", description = null)
        assertTrue(DeclarationArret.erreurs(fin, maintenant, emptySet()).isEmpty())
        val args = DeclarationArret.arguments(fin, "00000000-0000-4000-8000-000000000011", emptySet())
        assertEquals(setOf("p_client_id", "p_vehicle_id", "p_capture_le", "p_phase"), args.keys)
        assertEquals("fin", args["p_phase"]!!.jsonPrimitive.content)
    }

    @Test
    fun `camion, phase, heure et observation controles comme le serveur`() {
        val vide = DeclarationArret.Saisie(null, null, null, null, null)
        assertEquals(setOf("vehicle_id", "phase", "survenu_le"), DeclarationArret.erreurs(vide, maintenant, codes).keys)
        assertEquals(setOf("survenu_le"), DeclarationArret.erreurs(debut.copy(survenuLeMs = maintenant + 3 * 60_000L), maintenant, codes).keys)
        assertTrue(DeclarationArret.erreurs(debut.copy(survenuLeMs = maintenant + 60_000L), maintenant, codes).isEmpty())
        assertEquals(setOf("description"), DeclarationArret.erreurs(debut.copy(description = "x".repeat(2001)), maintenant, codes).keys)
        assertEquals(setOf("phase"), DeclarationArret.erreurs(debut.copy(phase = "pause"), maintenant, codes).keys)
    }

    @Test
    fun `resume lisible`() {
        assertEquals("Debut d'arret : Pause - TEST-1", DeclarationArret.resume(debut, "Pause", "TEST-1"))
        assertEquals("Fin d'arret - TEST-1", DeclarationArret.resume(debut.copy(phase = "fin"), null, "TEST-1"))
    }
}

class ArretDeuxAgentsTest {
    /**
     * A ouvre un arret, B le ferme, tous deux hors connexion. Si le lot de B part le premier,
     * la porte refuse la fin (accuse reel du conteneur de rejeu, 2026-12-08) : la saisie de B
     * passe « a corriger », jamais « rejetee » definitivement.
     */
    @Test
    fun `fin de B avant le debut de A - a corriger, pas rejetee`() {
        val reel = """[{"code": "P0001", "rang": 1, "motif": "aucun_arret_ouvert : aucun arret en cours pour ce camion", "accuse": "refuse", "statut": "refuse", "fonction": "declarer_arret_compte", "resultat": {"code": "P0001", "message": "aucun_arret_ouvert : aucun arret en cours pour ce camion"}, "client_id": "00000000-0000-4000-8000-00000000a004", "reessayable": false, "regle_conflit": "arbitrage", "corrige_client_id": null}]"""
        val a = AccusesAgent.lire(Json.parseToJsonElement(reel))!!.single()
        assertEquals(IssueEnvoi.A_CORRIGER, a.issue)
        assertEquals("00000000-0000-4000-8000-00000000a004", a.clientId)
    }

class AccusesDejaRecuTest {
    /** Accuse deja_recu d'un refus : le code d'origine n'est que dans resultat (sync_traiter_lot). */
    @Test
    fun `deja_recu d'un refus definitif - rejete, pas a corriger`() {
        val brut = """[{"accuse": "deja_recu", "statut": "deja_recu", "statut_origine": "refuse", "client_id": "c9", "motif": null, "reessayable": false, "resultat": {"code": "operation_interdite", "message": "Operation hors liste blanche"}}]"""
        val a = AccusesAgent.lire(Json.parseToJsonElement(brut))!!.single()
        assertEquals(IssueEnvoi.REJETE, a.issue)
        assertEquals("operation_interdite", a.code)
        assertEquals("Operation hors liste blanche", a.motif)
    }
}
}
