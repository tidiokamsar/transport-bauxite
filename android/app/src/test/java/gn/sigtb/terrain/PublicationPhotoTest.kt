package gn.sigtb.terrain

import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.IOException

class PublicationPhotoTest {
    @get:Rule val dossier = TemporaryFolder()

    @Test fun originalConserveSiCompressionInterrompueOuEmpreinteImpossible() {
        val brut = dossier.newFile("original").apply { writeText("capture") }
        val sortie = dossier.root.resolve("jpeg")
        for (cas in 0..3) {
            try {
                publierPhoto(brut, sortie, {
                    if (cas != 1) it.write(1)
                    if (cas == 2) throw IOException("interruption")
                    cas != 0
                }) { if (cas == 3) throw IOException("lecture"); it.length() }
                fail("La preparation aurait du echouer")
            } catch (_: IOException) {
                assertEquals("capture", brut.readText())
                assertFalse(sortie.exists())
            }
        }
        assertEquals(1L, publierPhoto(brut, sortie, { it.write(1); true }) { it.length() })
        assertFalse(brut.exists())
        assertEquals(1L, sortie.length())
    }
}
