package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SyntheseDiagnosticTest {

    private val t0 = 1_700_000_000_000L
    private val min = 60_000L

    private fun synthese(
        dernierEnvoi: Long? = t0 - 2 * min,
        positions: Int = 0,
        declarations: Int = 0,
        erreurs: Int = 0,
        plusAncienne: Long? = null,
        localisation: Boolean = true,
        gps: Boolean = true,
        collecte: Boolean = true,
        capture: Long? = t0 - 30_000,
    ) = Diagnostic.synthese(t0, dernierEnvoi, positions, declarations, erreurs, plusAncienne, localisation, gps, collecte, capture)

    @Test
    fun `tout va bien`() {
        val s = synthese()
        assertEquals(Niveau.BON, s.niveauGlobal)
        assertEquals("Dernier envoi il y a 2 min", s.synchro.detail)
        assertEquals("Rien en attente", s.file.detail)
    }

    @Test
    fun `file non vide sans envoi depuis plus d'une heure`() {
        val s = synthese(dernierEnvoi = t0 - 90 * min, positions = 12, plusAncienne = t0 - 80 * min)
        assertEquals(Niveau.ALERTE, s.synchro.niveau)
        assertEquals(Niveau.ALERTE, s.file.niveau)
        assertTrue(s.file.detail.startsWith("12 en attente"))
    }

    @Test
    fun `aucun envoi jamais reussi n'est pas presente comme bon`() {
        assertEquals(Niveau.ALERTE, synthese(dernierEnvoi = null, positions = 1).synchro.niveau)
        assertEquals(Niveau.ATTENTION, synthese(dernierEnvoi = null).synchro.niveau)
    }

    @Test
    fun `declarations refusees en alerte`() {
        assertEquals(Niveau.ALERTE, synthese(erreurs = 2).file.niveau)
    }

    @Test
    fun `gps inactif, position ancienne ou absente`() {
        assertEquals(Niveau.ALERTE, synthese(localisation = false).gps.niveau)
        assertEquals(Niveau.ALERTE, synthese(gps = false).gps.niveau)
        val ancienne = synthese(capture = t0 - 20 * min).gps
        assertEquals(Niveau.ATTENTION, ancienne.niveau)
        assertTrue(ancienne.detail.contains("ancienne"))
        assertEquals("Collecte active, aucune position enregistree", synthese(capture = null).gps.detail)
    }

    @Test
    fun `durees lisibles`() {
        assertEquals("moins d'une minute", Diagnostic.duree(30_000))
        assertEquals("1 h 5 min", Diagnostic.duree(65 * min))
        assertEquals("2 j", Diagnostic.duree(2 * 1440 * min))
    }
}
