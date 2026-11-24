package gn.sigtb.terrain.coeur

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** D-210 : refus de version des portes de synchronisation et etat « Mise a jour requise ». */
class MiseAJourTest {
    private val message = "version_application_refusee : Version 0.1.0 inferieure a la version minimale 0.2.0 : mettre a jour l'application."

    @Test
    fun `refus PT426 en HTTP 426 classe VERSION_REFUSEE`() {
        assertEquals(ClasseEchec.VERSION_REFUSEE, Reprise.classer(426, "PT426", message))
    }

    @Test
    fun `prefixe reconnu meme si le statut HTTP est change`() {
        assertEquals(ClasseEchec.VERSION_REFUSEE, Reprise.classer(400, "PT426", message))
        assertEquals(ClasseEchec.DEFINITIF, Reprise.classer(400, "corps_invalide", "autre refus"))
    }

    @Test
    fun `aucun ecran sans refus`() {
        assertNull(MiseAJour.contenu(null, "0.1.0", "https://sigtb.infranetgn.com"))
    }

    @Test
    fun `rendu de l etat mise a jour requise`() {
        val c = MiseAJour.contenu(message, "0.1.0", "https://sigtb.infranetgn.com/")!!
        assertEquals("Mise a jour requise", c.titre)
        assertEquals("Version 0.1.0 inferieure a la version minimale 0.2.0 : mettre a jour l'application. (version installee : 0.1.0)", c.motif)
        assertEquals("https://sigtb.infranetgn.com/telechargements/sigtb-terrain.apk", c.lien)
        assertTrue(c.consigne.contains("restent enregistrees sur la tablette"))
        assertTrue(c.libelleLien.startsWith("Telecharger"))
    }

    @Test
    fun `message absent ou vide donne un texte generique sans version supposee`() {
        assertEquals("La version de cette application n'est plus acceptee par le serveur.", MiseAJour.motif(""))
        assertEquals("La version de cette application n'est plus acceptee par le serveur.", MiseAJour.motif("version_application_refusee : "))
    }
}
