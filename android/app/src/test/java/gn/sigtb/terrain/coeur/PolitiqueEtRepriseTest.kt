package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PolitiqueEtRepriseTest {

    private val maintenant = 1_800_000_000_000L

    private fun service(
        etat: String? = "actif", vehicule: String? = "v1", enService: Boolean? = true, note: Boolean? = true,
        fin: Long? = null, recue: Long = maintenant - 60_000,
    ) = EtatService(etat, vehicule, enService, note, fin, recue)

    private fun decider(s: EtatService?, enregistree: Boolean = true, revoquee: Boolean = false, permission: Boolean = true) =
        PolitiqueCollecte.decider(enregistree, revoquee, false, permission, s, maintenant)

    @Test
    fun `collecte autorisee seulement en service avec note signee`() {
        assertEquals(DecisionCollecte.Autorisee, decider(service()))
    }

    @Test
    fun `fermee par defaut quand une information manque`() {
        assertTrue(decider(null) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(enService = null)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(note = null)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(vehicule = null)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(etat = null)) is DecisionCollecte.Bloquee)
    }

    @Test
    fun `hors service, note non signee, tablette suspendue ou revoquee`() {
        assertTrue(decider(service(enService = false)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(note = false)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(etat = "suspendu")) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(etat = "en_attente")) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(), revoquee = true) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(), enregistree = false) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(), permission = false) is DecisionCollecte.Bloquee)
    }

    @Test
    fun `configuration hors ligne valable un temps borne et jamais apres la fin de shift`() {
        assertEquals(DecisionCollecte.Autorisee, decider(service(recue = maintenant - 11 * 3_600_000L)))
        assertTrue(decider(service(recue = maintenant - 13 * 3_600_000L)) is DecisionCollecte.Bloquee)
        assertTrue(decider(service(fin = maintenant - 1)) is DecisionCollecte.Bloquee)
        assertEquals(DecisionCollecte.Autorisee, decider(service(fin = maintenant + 3_600_000L)))
    }

    @Test
    fun `classement des echecs`() {
        assertEquals(ClasseEchec.TEMPORAIRE, Reprise.classer(null, "reseau", true))
        assertEquals(ClasseEchec.APPAREIL_REVOQUE, Reprise.classer(401, "jeton_invalide", true))
        assertEquals(ClasseEchec.APPAREIL_REVOQUE, Reprise.classer(401, "jeton_absent", true))
        // 401 de la passerelle (cle publique), pas une revocation
        assertEquals(ClasseEchec.PASSERELLE, Reprise.classer(401, null, true))
        assertEquals(ClasseEchec.SESSION_CHAUFFEUR, Reprise.classer(401, "session_absente", false))
        assertEquals(ClasseEchec.APPAREIL_INACTIF, Reprise.classer(403, "appareil_inactif", true))
        assertEquals(ClasseEchec.DEFINITIF, Reprise.classer(403, "hors_perimetre", true))
        assertEquals(ClasseEchec.VERSION_REFUSEE, Reprise.classer(426, "version_trop_ancienne", true))
        assertEquals(ClasseEchec.LOT_TROP_GRAND, Reprise.classer(413, "lot_trop_grand", true))
        assertEquals(ClasseEchec.TEMPORAIRE, Reprise.classer(429, "trop_de_requetes", true))
        assertEquals(ClasseEchec.TEMPORAIRE, Reprise.classer(503, "indisponible", true))
        assertEquals(ClasseEchec.DEFINITIF, Reprise.classer(400, "corps_invalide", true))
    }

    @Test
    fun `attente exponentielle bornee`() {
        assertEquals(30, Reprise.attenteS(0))
        assertEquals(60, Reprise.attenteS(1))
        assertEquals(120, Reprise.attenteS(2))
        assertEquals(1800, Reprise.attenteS(10))
        assertEquals(1800, Reprise.attenteS(1000))
    }

    @Test
    fun `statuts de synchronisation`() {
        assertEquals(ActionOperation.SYNCHRONISEE, StatutsSynchronisation.interpreter("ok"))
        assertEquals(ActionOperation.SYNCHRONISEE, StatutsSynchronisation.interpreter("rejouee"))
        assertEquals(ActionOperation.A_ARBITRER, StatutsSynchronisation.interpreter("a_arbitrer"))
        assertEquals(ActionOperation.ERREUR_DEFINITIVE, StatutsSynchronisation.interpreter("erreur_definitive"))
        assertEquals(ActionOperation.ERREUR_DEFINITIVE, StatutsSynchronisation.interpreter("erreur"))
        assertEquals(ActionOperation.A_RENVOYER, StatutsSynchronisation.interpreter("erreur_temporaire"))
        assertEquals(ActionOperation.A_RENVOYER, StatutsSynchronisation.interpreter(null))
    }

    @Test
    fun `catalogue des declarations`() {
        assertEquals(7, TypeDeclaration.entries.size)
        assertEquals("declarer_pause", TypeDeclaration.PAUSE_DEBUT.fonction)
        assertEquals("debut", TypeDeclaration.PAUSE_DEBUT.parametresFixes["phase"])
        assertEquals("declarer_evenement_terrain", TypeDeclaration.PROBLEME_CHARGEMENT.fonction)
        assertEquals(TypeDeclaration.ARRIVEE, TypeDeclaration.depuisCode("arrivee"))
    }
}
