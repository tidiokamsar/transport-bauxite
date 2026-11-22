package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FileEnvoiTest {

    private fun accuse(lot: String = "L1", derniere: Long?, rejets: List<AccuseLot.Rejet> = emptyList()) =
        AccuseLot(lot, acceptees = 0, dejaRecues = 0, rejetees = rejets, derniereSequenceAcceptee = derniere, recuLe = null)

    @Test
    fun `accuse complet, tout est purge`() {
        val d = FileEnvoi.deciderPurge(listOf(10, 11, 12), "L1", accuse(derniere = 12))
        assertEquals(listOf(10L, 11L, 12L), d.aSupprimer)
        assertTrue(d.aRejeter.isEmpty())
        assertTrue(d.aRemettre.isEmpty())
    }

    @Test
    fun `purge seulement jusqu'a la derniere sequence acceptee`() {
        val d = FileEnvoi.deciderPurge(listOf(12, 10, 11, 13), "L1", accuse(derniere = 11))
        assertEquals(listOf(10L, 11L), d.aSupprimer)
        assertEquals(listOf(12L, 13L), d.aRemettre)
    }

    @Test
    fun `positions rejetees conservees avec leur motif, jamais purgees`() {
        val d = FileEnvoi.deciderPurge(
            listOf(10, 11, 12), "L1",
            accuse(derniere = 12, rejets = listOf(AccuseLot.Rejet(11, "coordonnees_invalides"))),
        )
        assertEquals(listOf(10L, 12L), d.aSupprimer)
        assertEquals(mapOf(11L to "coordonnees_invalides"), d.aRejeter)
    }

    @Test
    fun `accuse d'un autre lot ne purge rien`() {
        val d = FileEnvoi.deciderPurge(listOf(10, 11), "L1", accuse(lot = "L2", derniere = 99))
        assertTrue(d.aSupprimer.isEmpty())
        assertEquals(listOf(10L, 11L), d.aRemettre)
    }

    @Test
    fun `accuse sans derniere sequence ne purge rien`() {
        val d = FileEnvoi.deciderPurge(listOf(10, 11), "L1", accuse(derniere = null))
        assertTrue(d.aSupprimer.isEmpty())
        assertEquals(listOf(10L, 11L), d.aRemettre)
    }

    @Test
    fun `accuse par position de appareil_envoyer_positions`() {
        val a = AccuseLot(
            "L1", 1, 1, listOf(AccuseLot.Rejet(12, "hors_service")), 11, null,
            positions = listOf(
                AccuseLot.AccusePosition(10, "c10", "acceptee", null),
                AccuseLot.AccusePosition(11, "c11", "deja_recue", null),
                AccuseLot.AccusePosition(12, "c12", "refusee", "hors_service"),
            ),
        )
        val d = FileEnvoi.deciderPurge(listOf(10, 11, 12, 13), "L1", a)
        assertEquals(listOf(10L, 11L), d.aSupprimer)
        assertEquals(mapOf(12L to "hors_service"), d.aRejeter)
        // 13 absente de l'accuse : remise en file, jamais purgee
        assertEquals(listOf(13L), d.aRemettre)
    }

    @Test
    fun `taille de lot bornee par le contrat et reduite apres 413`() {
        assertEquals(500, FileEnvoi.tailleLot(null, null))
        assertEquals(500, FileEnvoi.tailleLot(900, null))
        assertEquals(50, FileEnvoi.tailleLot(50, null))
        assertEquals(1, FileEnvoi.tailleLot(0, null))
        assertEquals(100, FileEnvoi.tailleLot(200, FileEnvoi.reduireLot(200)))
        assertEquals(1, FileEnvoi.reduireLot(1))
        assertEquals(50, FileEnvoi.tailleLot(50, 80))
    }
}
