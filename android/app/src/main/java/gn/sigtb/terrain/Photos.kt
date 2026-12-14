package gn.sigtb.terrain

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import java.io.File
import java.security.MessageDigest
import java.util.UUID
import kotlin.math.max

/**
 * Photos de declaration : prise par l'appareil photo du systeme dans un fichier prive,
 * puis compression (cote le plus long 1600 px, JPEG qualite 75) avant mise en file.
 * L'orientation EXIF est appliquee par ImageDecoder. L'original est supprime.
 */
object Photos {
    private const val COTE_MAX = 1600
    private const val QUALITE = 75

    fun dossierBrut(context: Context): File = File(context.filesDir, "photos_brutes").apply { mkdirs() }
    private fun dossierFile(context: Context): File = File(context.filesDir, "photos").apply { mkdirs() }

    fun nouveauFichierBrut(context: Context): File = File(dossierBrut(context), "${UUID.randomUUID()}.jpg")

    fun compresser(context: Context, brut: File): PhotoPrete? {
        if (!brut.exists() || brut.length() == 0L) return null
        return try {
            val source = ImageDecoder.createSource(brut)
            val bitmap = ImageDecoder.decodeBitmap(source) { decodeur, info, _ ->
                val l = info.size.width
                val h = info.size.height
                val plusGrand = max(l, h)
                if (plusGrand > COTE_MAX) {
                    val f = COTE_MAX.toFloat() / plusGrand
                    decodeur.setTargetSize((l * f).toInt().coerceAtLeast(1), (h * f).toInt().coerceAtLeast(1))
                }
                decodeur.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
            val sortie = File(dossierFile(context), "${UUID.randomUUID()}.jpg")
            try {
                publierPhoto(brut, sortie, { bitmap.compress(Bitmap.CompressFormat.JPEG, QUALITE, it) }) {
                    PhotoPrete(it, sha256(it), it.length())
                }
            } finally {
                bitmap.recycle()
            }
        } catch (e: Exception) {
            null
        }
    }

    fun sha256(f: File): String {
        val md = MessageDigest.getInstance("SHA-256")
        f.inputStream().use { flux ->
            val tampon = ByteArray(8192)
            while (true) {
                val n = flux.read(tampon)
                if (n < 0) break
                md.update(tampon, 0, n)
            }
        }
        return md.digest().joinToString("") { "%02x".format(it) }
    }
}
