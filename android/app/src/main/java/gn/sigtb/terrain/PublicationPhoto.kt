package gn.sigtb.terrain

import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.OutputStream

/** Le nom de destination est unique. On garde la capture tant que la copie n'est pas exploitable. */
internal fun <T> publierPhoto(brut: File, sortie: File, encoder: (OutputStream) -> Boolean, verifier: (File) -> T): T {
    try {
        FileOutputStream(sortie).use { flux ->
            if (!encoder(flux) || flux.channel.size() == 0L) throw IOException("Compression photo incomplete")
            flux.fd.sync()
        }
        val resultat = verifier(sortie)
        brut.delete()
        return resultat
    } catch (e: Exception) {
        sortie.delete()
        throw e
    }
}
