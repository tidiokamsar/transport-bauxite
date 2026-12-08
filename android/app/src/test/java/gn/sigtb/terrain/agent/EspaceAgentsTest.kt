package gn.sigtb.terrain.agent

import gn.sigtb.terrain.coeur.agent.ChiffreSaisies
import gn.sigtb.terrain.coeur.agent.Geste
import gn.sigtb.terrain.coeur.agent.JetonAcces
import gn.sigtb.terrain.coeur.agent.Jetons
import gn.sigtb.terrain.coeur.agent.StatutHistorique
import gn.sigtb.terrain.donnees.AgentDao
import gn.sigtb.terrain.donnees.AgentLocal
import gn.sigtb.terrain.donnees.SaisieAgent
import gn.sigtb.terrain.donnees.SaisieAgentDao
import gn.sigtb.terrain.reseau.ApiAgent
import gn.sigtb.terrain.reseau.CodeArret
import gn.sigtb.terrain.reseau.EnginAgent
import gn.sigtb.terrain.reseau.ProfilAgent
import gn.sigtb.terrain.reseau.ResultatApi
import gn.sigtb.terrain.reseau.SessionServeur
import gn.sigtb.terrain.securite.Coffre
import gn.sigtb.terrain.securite.CoffreAgents
import gn.sigtb.terrain.securite.EtatEntree
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.SecureRandom

private class AgentsMemoire : AgentDao {
    val m = linkedMapOf<String, AgentLocal>()
    override fun observer(): Flow<List<AgentLocal>> = flowOf(m.values.toList())
    override suspend fun tous() = m.values.toList()
    override suspend fun parId(id: String) = m[id]
    override suspend fun parEmail(email: String) = m.values.firstOrNull { it.email == email }
    override suspend fun enregistrer(agent: AgentLocal) { m[agent.id] = agent }
    override suspend fun majEssais(id: String, essais: Int, reconnexion: Boolean) {
        m[id]?.let { m[id] = it.copy(essaisCode = essais, reconnexionRequise = reconnexion) }
    }
    override suspend fun exigerReconnexion(id: String) { m[id]?.let { m[id] = it.copy(reconnexionRequise = true) } }
}

private class SaisiesMemoire : SaisieAgentDao {
    val m = linkedMapOf<String, SaisieAgent>()
    private val enFile = setOf("en_attente", "transmis")
    override suspend fun inserer(s: SaisieAgent) { check(s.clientId !in m); m[s.clientId] = s }
    override fun observerDe(auteur: String, max: Int): Flow<List<SaisieAgent>> = flowOf(m.values.filter { it.auteur == auteur })
    override suspend fun enFile(apresLe: Long, apresId: String, max: Int) = m.values
        .filter { it.statut in enFile && (it.captureLe > apresLe || (it.captureLe == apresLe && it.clientId > apresId)) }.sortedWith(compareBy({ it.captureLe }, { it.clientId })).take(max)
    override suspend fun parIds(ids: List<String>) = ids.mapNotNull { m[it] }
    override fun compterEnFile(auteur: String): Flow<Int> = flowOf(m.values.count { it.auteur == auteur && it.statut in enFile })
    override suspend fun marquerTransmis(ids: List<String>, le: Long) {
        ids.forEach { id -> m[id]?.takeIf { it.statut in enFile }?.let { m[id] = it.copy(statut = "transmis", transmisLe = le, tentatives = it.tentatives + 1) } }
    }
    override suspend fun appliquerAccuse(clientId: String, statut: String, code: String?, motif: String?, objetId: String?, le: Long) {
        m[clientId]?.takeIf { it.statut in enFile }?.let { m[clientId] = it.copy(statut = statut, code = code, motif = motif, objetId = objetId ?: it.objetId, accuseLe = le) }
    }
    override suspend fun remettreEnAttente(ids: List<String>, motif: String?) {
        ids.forEach { id -> m[id]?.takeIf { it.statut == "transmis" }?.let { m[id] = it.copy(statut = "en_attente", motif = motif) } }
    }
    override suspend fun marquerIllisibles(ids: List<String>) {
        ids.forEach { id -> m[id]?.takeIf { it.statut in enFile }?.let { m[id] = it.copy(statut = "illisible") } }
    }
}

private class CoffreMemoire : Coffre {
    val m = mutableMapOf<String, String>()
    /** Entrees presentes mais momentanement illisibles (Keystore indisponible) ; une reecriture les rend lisibles. */
    val indisponibles = mutableSetOf<String>()
    override fun lire(nom: String) = if (nom in indisponibles) null else m[nom]
    var echecs = 0
    override fun ecrire(nom: String, valeur: String?): Boolean {
        if (echecs > 0) { echecs--; return false }
        indisponibles -= nom
        if (valeur == null) m.remove(nom) else m[nom] = valeur
        return true
    }
    override fun etat(nom: String) = when {
        nom !in m -> EtatEntree.ABSENTE
        nom in indisponibles -> EtatEntree.INDISPONIBLE
        else -> EtatEntree.LISIBLE
    }
}

private class CacheMemoire : CacheReferentiels {
    val m = mutableMapOf<String, Pair<List<EnginAgent>, Long>>()
    override fun lire(agent: String) = m[agent]
    override fun ecrire(agent: String, engins: List<EnginAgent>, luLe: Long) { m[agent] = engins to luLe }
    val c = mutableMapOf<String, Pair<List<CodeArret>, Long>>()
    override fun lireCodes(agent: String) = c[agent]
    override fun ecrireCodes(agent: String, codes: List<CodeArret>, luLe: Long) { c[agent] = codes to luLe }
}

/**
 * Faux serveur : verifie l'invariant d'auteur comme la porte (le sujet du jeton est l'auteur de
 * chaque operation recue) et la rotation des jetons de renouvellement (un jeton deja utilise est
 * refuse, comme GoTrue).
 */
private class ServeurFactice : ApiAgent {
    val comptes = mapOf("a@kogon.test" to Jetons.A, "b@kogon.test" to Jetons.B)
    val motDePasse = "secret-de-test"
    /** Jeton de renouvellement valide par compte ; tout autre est refuse. */
    val renouvellementValide = mutableMapOf<String, String>()
    var generation = 0
    val recus = mutableListOf<Pair<String, String>>() // (sujet du jeton, client_id)
    val refuserRenouvellement = mutableSetOf<String>()
    var accesExpireS = 4_102_444_800L
    var reponse401Restantes = 0
    var horsLigne = false
    /** Route d'authentification mal configuree : 404 sans code d'authentification. */
    var renouvellement404 = false
    /** Toujours 401 sur la porte, meme apres renouvellement (passerelle mal reglee). */
    var porte401 = false

    private fun session(sujet: String): SessionServeur {
        generation++
        val r = "renouv-$sujet-$generation"
        renouvellementValide[sujet] = r
        return SessionServeur(Jetons.de(sujet, accesExpireS, "g$generation"), r, sujet)
    }

    override suspend fun connecter(email: String, motDePasse: String): ResultatApi<SessionServeur> {
        if (horsLigne) return ResultatApi.Echec(null, "reseau", "hors ligne")
        val sujet = comptes[email] ?: return ResultatApi.Echec(400, "invalid_credentials", "Invalid login credentials")
        if (motDePasse != this.motDePasse) return ResultatApi.Echec(400, "invalid_credentials", "Invalid login credentials")
        return ResultatApi.Succes(session(sujet))
    }

    override suspend fun renouveler(renouvellement: String): ResultatApi<SessionServeur> {
        if (horsLigne) return ResultatApi.Echec(null, "reseau", "hors ligne")
        if (renouvellement404) return ResultatApi.Echec(404, null, "Not Found")
        val sujet = renouvellementValide.entries.firstOrNull { it.value == renouvellement }?.key
            ?: return ResultatApi.Echec(400, "refresh_token_already_used", "Invalid Refresh Token")
        if (sujet in refuserRenouvellement) return ResultatApi.Echec(400, "session_not_found", "Session not found")
        return ResultatApi.Succes(session(sujet))
    }

    override suspend fun profil(jeton: String, id: String) =
        ResultatApi.Succes(ProfilAgent(id, "Agent $id", "operations_manager", "site-1", true))

    override suspend fun modulesEcriture(jeton: String) = ResultatApi.Succes(listOf("trips"))
    override suspend fun modulesLecture(jeton: String) = ResultatApi.Succes(listOf("trips", "vehicles"))
    override suspend fun engins(jeton: String) = ResultatApi.Succes(listOf(EnginAgent("v1", "TEST-1", null, "active")))
    override suspend fun codesArret(jeton: String) = ResultatApi.Succes(listOf(CodeArret("RO-PAU", "Pause", null)))

    override suspend fun synchroniser(jeton: String, operations: JsonArray): ResultatApi<JsonElement> {
        if (horsLigne) return ResultatApi.Echec(null, "reseau", "hors ligne")
        if (porte401) return ResultatApi.Echec(401, null, "Unauthorized")
        if (reponse401Restantes > 0) { reponse401Restantes--; return ResultatApi.Echec(401, "PGRST301", "JWT expired") }
        val sujet = JetonAcces.lire(jeton)!!.sujet
        return ResultatApi.Succes(buildJsonArray {
            operations.forEach { op ->
                val id = op.jsonObject["client_id"]!!.jsonPrimitive.content
                recus += sujet to id
                add(buildJsonObject {
                    put("client_id", id); put("accuse", "accepte"); put("statut", "accepte")
                    put("resultat", buildJsonObject { put("id", "objet-$id") })
                })
            }
        })
    }
}

class EspaceAgentsTest {
    private val agents = AgentsMemoire()
    private val saisies = SaisiesMemoire()
    private val coffre = CoffreMemoire()
    private val serveur = ServeurFactice()
    private var maintenant = 1_765_200_000_000L
    private var compteur = 0
    private val espace = EspaceAgents(
        agents, saisies, CoffreAgents(coffre), serveur, CacheMemoire(),
        horloge = { maintenant }, alea = SecureRandom(), iterations = 10_000, nouvelId = { "c${++compteur}" },
    )
    private val args = buildJsonObject { put("p_type", "panne") }

    private fun connecterDeux() = runBlocking {
        assertTrue(espace.connecter("a@kogon.test", serveur.motDePasse, "284917", "284917") is ResultatAgent.Ok)
        assertTrue(espace.connecter("B@Kogon.test ", serveur.motDePasse, "593820", "593820") is ResultatAgent.Ok)
    }

    @Test
    fun `deux agents, saisies entremelees - chacune part sous son auteur, jamais sous l'autre`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)
        espace.enregistrer(Jetons.B, Geste.DECLARER_PROBLEME, "B1", args, 2)
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A2", args, 3)
        val bilan = espace.envoyer()
        assertEquals(3, bilan.recues)
        assertEquals(setOf(Jetons.A to "c1", Jetons.B to "c2", Jetons.A to "c3"), serveur.recus.toSet())
        assertTrue(saisies.m.values.all { it.statut == StatutHistorique.RECU.code && it.objetId == "objet-${it.clientId}" })
        // Aucun secret en clair hors du coffre : le mot de passe n'est garde nulle part.
        assertFalse(coffre.m.values.any { it.contains(serveur.motDePasse) })
        assertFalse(coffre.m.values.any { it.contains("284917") })
    }

    @Test
    fun `session de A refusee - ses saisies restent, celles de B partent`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)
        espace.enregistrer(Jetons.B, Geste.DECLARER_PROBLEME, "B1", args, 2)
        // Jeton d'acces de A expire, renouvellement refuse par le serveur.
        coffre.ecrire("agent:${Jetons.A}:acces", Jetons.de(Jetons.A, 1))
        serveur.refuserRenouvellement += Jetons.A
        val bilan = espace.envoyer()
        assertEquals(setOf(Jetons.A), bilan.reconnexions)
        assertEquals(listOf(Jetons.B to "c2"), serveur.recus)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m["c1"]!!.statut)
        assertTrue(agents.m[Jetons.A]!!.reconnexionRequise)
        // Reconnexion en ligne de A : ses saisies partent alors sous son compte.
        serveur.refuserRenouvellement.clear()
        assertTrue(espace.connecter("a@kogon.test", serveur.motDePasse, null, null) is ResultatAgent.Ok)
        espace.envoyer()
        assertEquals(Jetons.A to "c1", serveur.recus.last())
    }

    @Test
    fun `hors ligne - rien n'est perdu, rien n'est exige`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)
        coffre.ecrire("agent:${Jetons.A}:acces", Jetons.de(Jetons.A, 1))
        serveur.horsLigne = true
        val bilan = espace.envoyer()
        assertTrue(bilan.aReessayer)
        assertTrue(bilan.reconnexions.isEmpty())
        assertFalse(agents.m[Jetons.A]!!.reconnexionRequise)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m["c1"]!!.statut)
    }

    @Test
    fun `refus 401 - un renouvellement, le nouveau jeton de renouvellement garde avant usage`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)
        serveur.reponse401Restantes = 1
        espace.envoyer()
        assertEquals(listOf(Jetons.A to "c1"), serveur.recus)
        assertEquals(serveur.renouvellementValide[Jetons.A], coffre.m["agent:${Jetons.A}:renouvellement"])
        // Le jeton de renouvellement precedent n'est jamais reutilise : un nouvel envoi apres expiration reussit.
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A2", args, 2)
        coffre.ecrire("agent:${Jetons.A}:acces", Jetons.de(Jetons.A, 1))
        espace.envoyer()
        assertEquals(Jetons.A to "c2", serveur.recus.last())
        assertFalse(agents.m[Jetons.A]!!.reconnexionRequise)
    }

    @Test
    fun `code de deverrouillage - propre a chaque agent, bloque apres cinq erreurs`() = runBlocking {
        connecterDeux()
        assertTrue(espace.deverrouiller(Jetons.A, "284917") is ResultatAgent.Ok)
        assertTrue(espace.deverrouiller(Jetons.A, "593820") is ResultatAgent.Erreur) // code de B
        repeat(4) { espace.deverrouiller(Jetons.A, "000001") }
        assertTrue(agents.m[Jetons.A]!!.reconnexionRequise)
        assertTrue(espace.deverrouiller(Jetons.A, "284917") is ResultatAgent.Erreur)
        assertTrue(espace.deverrouiller(Jetons.B, "593820") is ResultatAgent.Ok)
        // Code oublie : reconnexion en ligne avec un nouveau code.
        assertTrue(espace.connecter("a@kogon.test", serveur.motDePasse, "730461", "730461") is ResultatAgent.Ok)
        assertTrue(espace.deverrouiller(Jetons.A, "730461") is ResultatAgent.Ok)
    }

    @Test
    fun `connexion - code exige pour un nouvel agent, mot de passe faux refuse, droits lus`() = runBlocking {
        assertTrue(espace.connecter("a@kogon.test", serveur.motDePasse, null, null) is ResultatAgent.Erreur)
        assertTrue(espace.connecter("a@kogon.test", "faux", "284917", "284917") is ResultatAgent.Erreur)
        assertTrue(agents.m.isEmpty())
        val ok = espace.connecter("a@kogon.test", serveur.motDePasse, "284917", "284917") as ResultatAgent.Ok
        assertEquals("trips", ok.agent.modulesEcriture)
        assertEquals("trips,vehicles", ok.agent.modulesLecture)
        assertEquals(maintenant, ok.agent.modulesLusLe)
    }

    @Test
    fun `operation envoyee au format de la porte`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1_765_200_000_000L)
        val vu = mutableListOf<JsonObject>()
        val espion = object : ApiAgent by serveur {
            override suspend fun synchroniser(jeton: String, operations: JsonArray): ResultatApi<JsonElement> {
                operations.forEach { vu += it.jsonObject }
                return serveur.synchroniser(jeton, operations)
            }
        }
        EspaceAgents(agents, saisies, CoffreAgents(coffre), espion, CacheMemoire(), horloge = { maintenant }).envoyer()
        val op = vu.single()
        assertEquals("c1", op["client_id"]!!.jsonPrimitive.content)
        assertEquals("declarer_evenement_compte", op["fonction"]!!.jsonPrimitive.content)
        assertEquals("2025-12-08T13:20:00Z", op["capture_le"]!!.jsonPrimitive.content)
        assertEquals(Json.parseToJsonElement("""{"p_type":"panne"}"""), op["args"])
    }

    private fun refusant(motif: String) = object : ApiAgent by serveur {
        override suspend fun synchroniser(jeton: String, operations: JsonArray): ResultatApi<JsonElement> =
            ResultatApi.Succes(buildJsonArray {
                operations.forEach { op ->
                    add(buildJsonObject {
                        put("client_id", op.jsonObject["client_id"]!!.jsonPrimitive.content)
                        put("accuse", "refuse"); put("statut", "refuse"); put("code", "P0001"); put("motif", motif)
                    })
                }
            })
    }

    @Test
    fun `saisies chiffrees au repos - arguments, resume et motif jamais en clair`() = runBlocking {
        connecterDeux()
        val secret = buildJsonObject { put("p_description", "Fuite huile moteur cote gauche") }
        val id = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "Fuite - TEST-1", secret, 1)!!
        val ligne = saisies.m[id]!!
        assertTrue(ligne.args.startsWith("c1:") && ligne.resume.startsWith("c1:"))
        assertFalse(ligne.args.contains("Fuite") || ligne.resume.contains("Fuite"))
        assertEquals("Fuite - TEST-1", espace.pourAffichage(ligne).resume)
        val motif = "aucun_arret_ouvert : aucun arret en cours pour ce camion"
        EspaceAgents(agents, saisies, CoffreAgents(coffre), refusant(motif), CacheMemoire(), horloge = { maintenant }).envoyer()
        val refusee = saisies.m[id]!!
        assertEquals(StatutHistorique.A_CORRIGER.code, refusee.statut)
        assertFalse(refusee.motif!!.contains("aucun_arret"))
        assertEquals(motif, espace.pourAffichage(refusee).motif)
    }

    @Test
    fun `cle propre a chaque agent - la cle de B ne lit pas une saisie de A`() = runBlocking {
        connecterDeux()
        val id = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)!!
        val ligne = saisies.m[id]!!
        val coffreAgents = CoffreAgents(coffre)
        val cleA = coffreAgents.cleActive(Jetons.A)!!
        val cleB = coffreAgents.cleActive(Jetons.B)!!
        assertNotEquals(cleA.kid, cleB.kid)
        assertEquals(cleA.kid, ChiffreSaisies.kid(ligne.args))
        assertNull(ChiffreSaisies.dechiffrer(cleB, Jetons.B, id, "args", ligne.args))
        // Meme cle, autre auteur, autre ligne ou autre champ : refuse.
        assertNull(ChiffreSaisies.dechiffrer(cleA, Jetons.B, id, "args", ligne.args))
        assertNull(ChiffreSaisies.dechiffrer(cleA, Jetons.A, "autre", "args", ligne.args))
        assertNull(ChiffreSaisies.dechiffrer(cleA, Jetons.A, id, "resume", ligne.args))
        assertNotNull(ChiffreSaisies.dechiffrer(cleA, Jetons.A, id, "args", ligne.args))
    }

    @Test
    fun `saisie de A reattribuee a B - definitivement illisible, gardee, sortie de la file, jamais envoyee`() = runBlocking {
        connecterDeux()
        val id = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)!!
        val alteree = saisies.m[id]!!.copy(auteur = Jetons.B)
        saisies.m[id] = alteree
        val bilan = espace.envoyer()
        assertEquals(1, bilan.perdues)
        assertEquals(0, bilan.illisibles)
        assertTrue(serveur.recus.isEmpty())
        assertEquals(alteree.copy(statut = StatutHistorique.ILLISIBLE.code), saisies.m[id])
        assertTrue(espace.pourAffichage(alteree).resume.startsWith("Saisie illisible"))
        // Hors de la file : un nouvel envoi ne la relit pas et ne la recompte pas.
        assertEquals(0, espace.envoyer().perdues)
    }

    @Test
    fun `cle illisible - saisies gardees, nouvelle cle sous un autre nom, anciennes relues ensuite`() = runBlocking {
        connecterDeux()
        val ancienne = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)!!
        val avant = saisies.m[ancienne]!!
        val kid1 = ChiffreSaisies.kid(avant.args)!!
        // Keystore momentanement illisible pour les cles de A (le coffre rend null, entree presente).
        val cachees = coffre.m.filterKeys { it.startsWith("agent:${Jetons.A}:cle") }
        assertEquals(2, cachees.size)
        coffre.indisponibles += cachees.keys
        val espace2 = EspaceAgents(agents, saisies, CoffreAgents(coffre), serveur, CacheMemoire(), horloge = { maintenant }, iterations = 10_000)
        assertNull(espace2.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A2", args, 2))
        assertEquals(1, espace2.envoyer().illisibles)
        assertEquals(avant, saisies.m[ancienne])
        // Reconnexion en ligne : nouvelle cle, sous un autre nom ; l'ancienne n'est jamais ecrasee.
        assertTrue(espace2.connecter("a@kogon.test", serveur.motDePasse, null, null) is ResultatAgent.Ok)
        val kid2 = CoffreAgents(coffre).cleActive(Jetons.A)!!.kid
        assertNotEquals(kid1, kid2)
        val nouvelle = espace2.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A2", args, 2)!!
        espace2.envoyer()
        assertEquals(listOf(Jetons.A to nouvelle), serveur.recus)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m[ancienne]!!.statut)
        // L'ancienne cle redevient lisible : la saisie gardee part avec le jeton de A.
        coffre.indisponibles -= "agent:${Jetons.A}:cle:$kid1"
        EspaceAgents(agents, saisies, CoffreAgents(coffre), serveur, CacheMemoire(), horloge = { maintenant }).envoyer()
        assertEquals(listOf(Jetons.A to nouvelle, Jetons.A to ancienne), serveur.recus)
    }

    @Test
    fun `ordre de capture entre agents - la sortie de B part avant le retour de A`() = runBlocking {
        connecterDeux()
        // B (identifiant trie apres A) pointe la sortie, puis A pointe le retour du meme camion.
        val sortie = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "sortie") }
        val retour = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "retour") }
        val b = espace.enregistrer(Jetons.B, Geste.BASE_VIE, "sortie", sortie, 1)!!
        val a = espace.enregistrer(Jetons.A, Geste.BASE_VIE, "retour", retour, 2)!!
        espace.envoyer()
        assertEquals(listOf(Jetons.B to b, Jetons.A to a), serveur.recus)
    }

    @Test
    fun `retour de A retenu tant que la sortie de B attend sa reconnexion`() = runBlocking {
        connecterDeux()
        val sortie = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "sortie") }
        val retour = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "retour") }
        val b = espace.enregistrer(Jetons.B, Geste.BASE_VIE, "sortie", sortie, 1)!!
        val a = espace.enregistrer(Jetons.A, Geste.BASE_VIE, "retour", retour, 2)!!
        val autre = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "probleme", args, 3)!!
        coffre.ecrire("agent:${Jetons.B}:acces", Jetons.de(Jetons.B, 1))
        serveur.refuserRenouvellement += Jetons.B
        espace.envoyer()
        assertEquals(listOf(Jetons.A to autre), serveur.recus)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m[a]!!.statut)
        serveur.refuserRenouvellement.clear()
        assertTrue(espace.connecter("b@kogon.test", serveur.motDePasse, null, null) is ResultatAgent.Ok)
        espace.envoyer()
        assertEquals(listOf(Jetons.A to autre, Jetons.B to b, Jetons.A to a), serveur.recus)
    }

    @Test
    fun `erreur hors authentification - session gardee, envoi reporte`() = runBlocking {
        connecterDeux()
        espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A1", args, 1)
        coffre.ecrire("agent:${Jetons.A}:acces", Jetons.de(Jetons.A, 1))
        serveur.renouvellement404 = true
        val bilan = espace.envoyer()
        assertTrue(bilan.aReessayer)
        assertTrue(bilan.reconnexions.isEmpty())
        assertNotNull(coffre.m["agent:${Jetons.A}:renouvellement"])
        assertFalse(agents.m[Jetons.A]!!.reconnexionRequise)
        // Porte toujours en 401 (passerelle) : ni session effacee ni reconnexion exigee.
        serveur.renouvellement404 = false
        serveur.porte401 = true
        val b2 = espace.envoyer()
        assertTrue(b2.aReessayer)
        assertFalse(agents.m[Jetons.A]!!.reconnexionRequise)
        assertNotNull(coffre.m["agent:${Jetons.A}:renouvellement"])
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m["c1"]!!.statut)
    }

    /** Meme magasin, pages de lecture reduites pour exercer la pagination de la file. */
    private fun espacePagine(taille: Int) = EspaceAgents(
        agents, saisies, CoffreAgents(coffre), serveur, CacheMemoire(),
        horloge = { maintenant }, iterations = 10_000, nouvelId = { "c${++compteur}" }, lectureFile = taille,
    )

    private fun refuserSession(agent: String) {
        coffre.ecrire("agent:$agent:acces", Jetons.de(agent, 1))
        serveur.refuserRenouvellement += agent
    }

    @Test
    fun `tete de file sans session - la suite de la file part quand meme`() = runBlocking {
        connecterDeux()
        val e = espacePagine(2)
        val a = (1L..3L).map { e.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A$it", args, it)!! }
        val b = e.enregistrer(Jetons.B, Geste.DECLARER_PROBLEME, "B4", args, 4)!!
        refuserSession(Jetons.A)
        val bilan = e.envoyer()
        assertEquals(listOf(Jetons.B to b), serveur.recus)
        assertEquals(setOf(Jetons.A), bilan.reconnexions)
        assertTrue(a.all { saisies.m[it]!!.statut == StatutHistorique.EN_ATTENTE.code })
    }

    @Test
    fun `chaine retenue d'une page a l'autre - le retour attend la sortie non partie`() = runBlocking {
        connecterDeux()
        val e = espacePagine(2)
        val sortie = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "sortie") }
        val retour = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "retour") }
        val b = e.enregistrer(Jetons.B, Geste.BASE_VIE, "sortie", sortie, 1)!!
        val p2 = e.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "p2", args, 2)!!
        val a = e.enregistrer(Jetons.A, Geste.BASE_VIE, "retour", retour, 3)!!
        val p4 = e.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "p4", args, 4)!!
        refuserSession(Jetons.B)
        e.envoyer()
        // Le retour (page 2) n'est jamais envoye avant la sortie (page 1) restee en file.
        assertEquals(listOf(Jetons.A to p2, Jetons.A to p4), serveur.recus)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m[a]!!.statut)
        serveur.refuserRenouvellement.clear()
        assertTrue(e.connecter("b@kogon.test", serveur.motDePasse, null, null) is ResultatAgent.Ok)
        e.envoyer()
        assertEquals(listOf(Jetons.A to p2, Jetons.A to p4, Jetons.B to b, Jetons.A to a), serveur.recus)
    }

    @Test
    fun `base vie momentanement illisible - les suivantes du meme geste attendent, les autres partent`() = runBlocking {
        connecterDeux()
        val sortie = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "sortie") }
        val autreEngin = buildJsonObject { put("p_vehicle", "v2"); put("p_type", "sortie") }
        val illisible = espace.enregistrer(Jetons.B, Geste.BASE_VIE, "sortie", sortie, 1)!!
        val suivante = espace.enregistrer(Jetons.A, Geste.BASE_VIE, "sortie v2", autreEngin, 2)!!
        val probleme = espace.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "p3", args, 3)!!
        val kidB = ChiffreSaisies.kid(saisies.m[illisible]!!.args)!!
        coffre.indisponibles += "agent:${Jetons.B}:cle:$kidB"
        val bilan = espacePagine(1).envoyer()
        // L'engin de la saisie illisible est inconnu : toute base vie posterieure attend.
        assertEquals(listOf(Jetons.A to probleme), serveur.recus)
        assertEquals(1, bilan.illisibles)
        assertEquals(1, bilan.retenues)
        assertTrue(bilan.aReessayer)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m[illisible]!!.statut)
        assertEquals(StatutHistorique.EN_ATTENTE.code, saisies.m[suivante]!!.statut)
    }

    @Test
    fun `cle perdue - base vie sortie de la file au statut illisible, la suite du meme geste part`() = runBlocking {
        connecterDeux()
        val sortie = buildJsonObject { put("p_vehicle", "v1"); put("p_type", "sortie") }
        val autreEngin = buildJsonObject { put("p_vehicle", "v2"); put("p_type", "sortie") }
        val perdue = espace.enregistrer(Jetons.B, Geste.BASE_VIE, "sortie", sortie, 1)!!
        val suivante = espace.enregistrer(Jetons.A, Geste.BASE_VIE, "sortie v2", autreEngin, 2)!!
        val kidB = ChiffreSaisies.kid(saisies.m[perdue]!!.args)!!
        coffre.m.remove("agent:${Jetons.B}:cle:$kidB")
        val bilan = espacePagine(1).envoyer()
        assertEquals(listOf(Jetons.A to suivante), serveur.recus)
        assertEquals(1, bilan.perdues)
        assertEquals(StatutHistorique.ILLISIBLE.code, saisies.m[perdue]!!.statut)
    }

    @Test
    fun `tete de file hors ligne - la lecture continue, la suite part`() = runBlocking {
        connecterDeux()
        val e = espacePagine(2)
        (1L..3L).forEach { e.enregistrer(Jetons.A, Geste.DECLARER_PROBLEME, "A$it", args, it) }
        val b = e.enregistrer(Jetons.B, Geste.DECLARER_PROBLEME, "B4", args, 4)!!
        // Jeton de A expire, service d'authentification injoignable (404) : A hors ligne, B valide.
        coffre.ecrire("agent:${Jetons.A}:acces", Jetons.de(Jetons.A, 1))
        serveur.renouvellement404 = true
        val bilan = e.envoyer()
        assertEquals(listOf(Jetons.B to b), serveur.recus)
        assertTrue(bilan.aReessayer)
    }

    @Test
    fun `coffre indisponible a la connexion - erreur dite, rien d'enregistre`() = runBlocking {
        coffre.echecs = 2
        val r = espace.connecter("a@kogon.test", serveur.motDePasse, "284917", "284917")
        assertTrue(r is ResultatAgent.Erreur)
        assertNull(agents.m[Jetons.A])
    }
}
