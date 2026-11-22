package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Test

class FrequenceAdaptativeTest {

    private val p = ParametresFrequence()

    @Test
    fun `valeurs initiales du CDC`() {
        assertEquals(10, p.mouvementS)
        assertEquals(15, p.lentS)
        assertEquals(60, p.arretS)
        assertEquals(240, p.immobilisationS)
    }

    @Test
    fun `etat inconnu au depart, frequence la plus rapide`() {
        val f = FrequenceAdaptative(p)
        assertEquals(EtatDeplacement.INCONNU, f.etat)
        assertEquals(10, f.intervalleS())
    }

    @Test
    fun `mouvement, lent, puis arret confirme et immobilisation`() {
        val f = FrequenceAdaptative(p)
        assertEquals(EtatDeplacement.MOUVEMENT, f.observer(40.0, 0))
        assertEquals(10, f.intervalleS())
        assertEquals(EtatDeplacement.LENT, f.observer(8.0, 10_000))
        assertEquals(15, f.intervalleS())
        assertEquals(EtatDeplacement.ARRET_PROVISOIRE, f.observer(0.5, 20_000))
        assertEquals(15, f.intervalleS())
        assertEquals(EtatDeplacement.ARRET_PROVISOIRE, f.observer(0.0, 20_000 + 119_000))
        assertEquals(EtatDeplacement.ARRET_CONFIRME, f.observer(0.0, 20_000 + 120_000))
        assertEquals(60, f.intervalleS())
        assertEquals(EtatDeplacement.IMMOBILISATION, f.observer(0.0, 20_000 + 900_000))
        assertEquals(240, f.intervalleS())
    }

    @Test
    fun `un redemarrage remet la frequence rapide et le compteur d'arret a zero`() {
        val f = FrequenceAdaptative(p)
        f.observer(0.0, 0)
        f.observer(0.0, 1_000_000)
        assertEquals(EtatDeplacement.IMMOBILISATION, f.etat)
        assertEquals(EtatDeplacement.MOUVEMENT, f.observer(30.0, 1_010_000))
        assertEquals(10, f.intervalleS())
        assertEquals(EtatDeplacement.ARRET_PROVISOIRE, f.observer(0.0, 1_020_000))
    }

    @Test
    fun `une vitesse absente ou invalide ne change pas l'etat`() {
        val f = FrequenceAdaptative(p)
        f.observer(40.0, 0)
        assertEquals(EtatDeplacement.MOUVEMENT, f.observer(null, 10_000))
        assertEquals(EtatDeplacement.MOUVEMENT, f.observer(Double.NaN, 20_000))
        assertEquals(EtatDeplacement.MOUVEMENT, f.observer(-1.0, 30_000))
    }

    @Test
    fun `parametres du serveur appliques et bornes`() {
        val f = FrequenceAdaptative(p)
        f.appliquer(ParametresFrequence(mouvementS = 1, lentS = 20, arretS = 90, immobilisationS = 100_000))
        assertEquals(ParametresFrequence.MIN_S, f.parametres.mouvementS)
        assertEquals(20, f.parametres.lentS)
        assertEquals(90, f.parametres.arretS)
        assertEquals(ParametresFrequence.MAX_S, f.parametres.immobilisationS)
        f.observer(50.0, 0)
        assertEquals(ParametresFrequence.MIN_S, f.intervalleS())
    }
}
