package gn.sigtb.terrain.coeur

import gn.sigtb.terrain.reseau.AnalyseReponses
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** D-221 : correction d'une saisie refusee (principe D-210), profils d'accueil, listes de choix. */
class CorrectionsEtProfilsTest {

    // ---------------------------------------------------------------- corrections

    @Test
    fun `seule une saisie refusee ou a arbitrer, sans objet serveur, se corrige`() {
        assertTrue(Corrections.peutCorriger(StatutDeclaration.ERREUR_DEFINITIVE, null, null, "22023"))
        assertTrue(Corrections.peutCorriger(StatutDeclaration.A_ARBITRER, null, null, "23505"))
        assertFalse(Corrections.peutCorriger(StatutDeclaration.EN_ATTENTE, null, null, null))
        assertFalse(Corrections.peutCorriger(StatutDeclaration.SYNCHRONISEE, null, null, null))
        assertFalse("deja corrigee", Corrections.peutCorriger(StatutDeclaration.REMPLACEE, null, "c-2", "22023"))
        assertFalse("une correction au plus", Corrections.peutCorriger(StatutDeclaration.ERREUR_DEFINITIVE, null, "c-2", "22023"))
        assertFalse("declaration acceptee, photo refusee", Corrections.peutCorriger(StatutDeclaration.A_ARBITRER, "obj-1", null, null))
        assertFalse(Corrections.peutCorriger(StatutDeclaration.ERREUR_DEFINITIVE, null, null, "operation_invalide"))
        // Fonction pas encore en liste blanche au premier envoi : corrigeable une fois la migration deployee.
        assertTrue(Corrections.peutCorriger(StatutDeclaration.ERREUR_DEFINITIVE, null, null, "operation_interdite"))
    }

    @Test
    fun `une correction garde la fonction de l'originale`() {
        assertTrue(Corrections.memeFonction("ticket_pesee", "ticket_pesee"))
        assertTrue(Corrections.memeFonction("immobilisation_debut", "immobilisation_fin"))
        assertTrue(Corrections.memeFonction("panne", "accident"))
        assertFalse(Corrections.memeFonction("ticket_pesee", "reception_carburant"))
        assertFalse(Corrections.memeFonction("inconnu", "inconnu"))
    }

    @Test
    fun `statut remplace lisible et distinct`() {
        assertEquals("Corrigee par une nouvelle saisie", StatutDeclaration.libelle(StatutDeclaration.REMPLACEE))
        assertTrue(StatutDeclaration.libelle(StatutDeclaration.ERREUR_DEFINITIVE).contains("corriger"))
    }

    // ---------------------------------------------------------------- profils

    @Test
    fun `profils - boutons attendus, aucun bouton orphelin`() {
        assertEquals(ActionAccueil.TICKET, Profil.PESEUR.actions.first())
        assertEquals(ActionAccueil.COMPTEUR, Profil.POINTEUR.actions.first())
        assertEquals(ActionAccueil.SERVICE, Profil.CHAUFFEUR.actions.first())
        Profil.entries.forEach { p -> assertTrue(p.actions.contains(ActionAccueil.MES_SAISIES)) }
        assertEquals(Profil.POINTEUR, Profil.depuisCode("pointeur"))
        assertNull(Profil.depuisCode("admin"))
        // Chaque type de saisie est atteignable depuis au moins un profil.
        val atteints = Profil.entries.flatMap { it.actions }.mapNotNull { it.saisie }.toSet() +
            setOf(TypeSaisie.IMMOBILISATION_DEBUT, TypeSaisie.IMMOBILISATION_FIN)
        assertEquals(TypeSaisie.entries.toSet(), atteints)
    }

    // ---------------------------------------------------------------- listes de choix

    private val reponse = """
        {"serveur_le":"2026-11-24T08:00:00+00:00","vehicule":{"id":"b1","immatriculation":"RC-1234"},
         "causes_immobilisation":[{"code":"panne","libelle":"Panne"},{"code":"pneumatique","libelle":"Pneumatique"}],
         "unites_compteur":[{"code":"km","libelle":"Kilometres"},{"code":"heure","libelle":"Heures moteur"}],
         "moments_releve":[{"code":"prise_de_poste","libelle":"Prise de poste"}],
         "unites_poids":[{"code":"t","libelle":"Tonnes"}],
         "voyages":[{"id":"v1","reference":"V-001","etat":"en_cours","date_prevue":"2026-11-24"}]}
    """.trimIndent()

    @Test
    fun `listes lues du serveur avec leur heure`() {
        val l = AnalyseReponses.listes(AnalyseReponses.json.parseToJsonElement(reponse), 1_000L)!!
        assertEquals(1_000L, l.recueLeMs)
        assertEquals(AnalyseReponses.instantMs("2026-11-24T08:00:00+00:00"), l.serveurLeMs)
        assertEquals("RC-1234", l.immatriculation)
        assertEquals(listOf("panne", "pneumatique"), l.causesImmobilisation.map { it.code })
        assertEquals(listOf("v1", SaisiesTerrain.SANS_VOYAGE), l.pour(Champs.VOYAGE)!!.map { it.code })
        assertEquals("V-001 (en_cours)", l.pour(Champs.VOYAGE)!!.first().libelle)
        assertNull(AnalyseReponses.listes(AnalyseReponses.json.parseToJsonElement("""{"voyages":[]}"""), 0))
    }

    @Test
    fun `formulaire bloque tant qu'une liste requise manque, jamais de liste inventee`() {
        assertEquals(listOf(Champs.UNITE_POIDS), ListesTerrain.manquantes(null, TypeSaisie.TICKET_PESEE))
        assertEquals(listOf(Champs.UNITE, Champs.MOMENT), ListesTerrain.manquantes(null, TypeSaisie.RELEVE_COMPTEUR))
        assertTrue(ListesTerrain.manquantes(null, TypeSaisie.CARBURANT).isEmpty())
        assertTrue(ListesTerrain.manquantes(null, TypeSaisie.IMMOBILISATION_FIN).isEmpty())
        val l = AnalyseReponses.listes(AnalyseReponses.json.parseToJsonElement(reponse), 0)!!
        assertTrue(ListesTerrain.manquantes(l, TypeSaisie.IMMOBILISATION_DEBUT).isEmpty())
        assertEquals(listOf(Champs.CAUSE), ListesTerrain.manquantes(l.copy(causesImmobilisation = emptyList()), TypeSaisie.IMMOBILISATION_DEBUT))
    }
}
