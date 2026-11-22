package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class QualificationLocaleTest {

    private val maintenant = 1_800_000_000_000L

    private fun mesure(
        lat: Double = 10.5, lon: Double = -12.3, precision: Float? = 6f,
        capture: Long = maintenant - 1_000, ageFix: Long? = 500, simulee: Boolean = false,
    ) = Mesure(lat, lon, precision, 30.0, 90f, 400.0, capture, ageFix, "fused", simulee)

    @Test
    fun `mesure correcte enregistree sans drapeau`() {
        val q = QualificationLocale.qualifier(mesure(), null, maintenant)
        assertEquals(Verdict.ENREGISTRER, q.verdict)
        assertTrue(q.drapeaux.isEmpty())
    }

    @Test
    fun `coordonnees hors bornes ignorees, jamais corrigees`() {
        assertEquals(Verdict.IGNORER_INVALIDE, QualificationLocale.qualifier(mesure(lat = 91.0), null, maintenant).verdict)
        assertEquals(Verdict.IGNORER_INVALIDE, QualificationLocale.qualifier(mesure(lon = -180.5), null, maintenant).verdict)
        assertEquals(Verdict.IGNORER_INVALIDE, QualificationLocale.qualifier(mesure(lat = Double.NaN), null, maintenant).verdict)
    }

    @Test
    fun `fix en cache trop ancien ignore`() {
        val q = QualificationLocale.qualifier(mesure(ageFix = 60_000), null, maintenant)
        assertEquals(Verdict.IGNORER_ANCIENNE, q.verdict)
    }

    @Test
    fun `doublon exact ignore`() {
        val m = mesure()
        assertEquals(Verdict.IGNORER_DOUBLON, QualificationLocale.qualifier(m.copy(), m, maintenant).verdict)
    }

    @Test
    fun `meme heure mais autres coordonnees conservee`() {
        val m = mesure()
        assertEquals(Verdict.ENREGISTRER, QualificationLocale.qualifier(m.copy(latitude = 10.6), m, maintenant).verdict)
    }

    @Test
    fun `imprecise et sans precision conservees avec drapeau`() {
        val q1 = QualificationLocale.qualifier(mesure(precision = 120f), null, maintenant)
        assertEquals(Verdict.ENREGISTRER, q1.verdict)
        assertTrue(Drapeau.IMPRECISE in q1.drapeaux)
        val q2 = QualificationLocale.qualifier(mesure(precision = null), null, maintenant)
        assertEquals(Verdict.ENREGISTRER, q2.verdict)
        assertTrue(Drapeau.SANS_PRECISION in q2.drapeaux)
    }

    @Test
    fun `horloge suspecte dans le futur et avant la precedente`() {
        val futur = QualificationLocale.qualifier(mesure(capture = maintenant + 10 * 60_000), null, maintenant)
        assertEquals(Verdict.ENREGISTRER, futur.verdict)
        assertTrue(Drapeau.HORLOGE_SUSPECTE in futur.drapeaux)

        val precedente = mesure(capture = maintenant - 1_000)
        val arriere = QualificationLocale.qualifier(mesure(capture = maintenant - 5_000, lat = 10.7), precedente, maintenant)
        assertEquals(Verdict.ENREGISTRER, arriere.verdict)
        assertTrue(Drapeau.HORLOGE_SUSPECTE in arriere.drapeaux)
    }

    @Test
    fun `position simulee etiquetee`() {
        val q = QualificationLocale.qualifier(mesure(simulee = true), null, maintenant)
        assertEquals(Verdict.ENREGISTRER, q.verdict)
        assertTrue(Drapeau.SIMULEE in q.drapeaux)
    }

    @Test
    fun `conversion de vitesse`() {
        assertEquals(36.0, QualificationLocale.msVersKmh(10f), 1e-6)
    }
}
