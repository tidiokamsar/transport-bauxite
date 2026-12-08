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
        assertEquals(8, StatutHistorique.entries.size)
    }
}

class RegleEnvoiTest {
    private val s = { id: String, auteur: String, t: Long -> SaisieEnFile(id, auteur, t) }

    @Test
    fun `un lot par auteur, chacun avec son propre jeton, jamais melanges`() {
        val attente = listOf(s("a1", Jetons.A, 1), s("b1", Jetons.B, 2), s("a2", Jetons.A, 3), s("b2", Jetons.B, 4))
        val ja = Jetons.de(Jetons.A)
        val jb = Jetons.de(Jetons.B)
        val d = RegleEnvoi.planifier(attente, mapOf(Jetons.A to ja, Jetons.B to jb))
        assertEquals(2, d.size)
        val envois = d.filterIsInstance<DecisionEnvoi.Envoyer>()
        assertEquals(listOf("a1", "a2"), envois.single { it.auteur == Jetons.A }.clientIds)
        assertEquals(ja, envois.single { it.auteur == Jetons.A }.jeton)
        assertEquals(listOf("b1", "b2"), envois.single { it.auteur == Jetons.B }.clientIds)
        assertEquals(jb, envois.single { it.auteur == Jetons.B }.jeton)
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
        assertEquals(listOf(Geste.DECLARER_PROBLEME), Geste.permis(setOf("trips"), emptySet()))
        assertEquals(emptyList<Geste>(), Geste.permis(setOf("hse"), setOf("trips")))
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
