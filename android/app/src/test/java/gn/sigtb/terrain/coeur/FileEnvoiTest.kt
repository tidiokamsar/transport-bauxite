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
    fun `taille de lot bornee par le contrat et reduite apres 413`() {
        assertEquals(200, FileEnvoi.tailleLot(null, null))
        assertEquals(200, FileEnvoi.tailleLot(500, null))
        assertEquals(50, FileEnvoi.tailleLot(50, null))
        assertEquals(1, FileEnvoi.tailleLot(0, null))
        assertEquals(100, FileEnvoi.tailleLot(200, FileEnvoi.reduireLot(200)))
        assertEquals(1, FileEnvoi.reduireLot(1))
        assertEquals(50, FileEnvoi.tailleLot(50, 80))
    }
}
