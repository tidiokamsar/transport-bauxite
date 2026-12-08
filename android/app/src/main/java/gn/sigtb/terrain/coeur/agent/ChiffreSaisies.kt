package gn.sigtb.terrain.coeur.agent

import java.security.SecureRandom
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Chiffrement des saisies de chaque agent sur la tablette (R6, D-283, erratum du 2026-12-08).
 *
 * - Une cle AES-256 aleatoire par agent, identifiee par `kid` et gardee dans le coffre
 *   (chiffre par l'Android Keystore) ; elle n'est pas derivee du code de deverrouillage, pour
 *   que la file d'un agent verrouille parte en arriere-plan avec son propre jeton.
 * - Chaque valeur est liee a sa ligne par les donnees associees (auteur, client_id, champ) :
 *   une ligne dont l'auteur a ete modifie, ou une valeur deplacee d'un champ ou d'une ligne a
 *   l'autre, ne se dechiffre plus et n'est donc jamais envoyee.
 * - Format : `c1:<kid>:<base64(iv || chiffre)>`. Aucune valeur en clair n'est acceptee en
 *   lecture (pas de repli).
 */
object ChiffreSaisies {
    const val VERSION = "c1"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val TAILLE_IV = 12
    private const val TAILLE_TAG = 128
    private val KID = Regex("^[0-9a-f]{16}$")

    data class Cle(val kid: String, val octets: ByteArray) {
        init {
            require(KID.matches(kid)) { "identifiant de cle invalide" }
            require(octets.size == 32) { "cle AES-256 attendue" }
        }

        fun encoder(): String = Base64.getEncoder().encodeToString(octets)

        override fun equals(other: Any?) = other is Cle && other.kid == kid && other.octets.contentEquals(octets)
        override fun hashCode() = kid.hashCode()
        override fun toString() = "Cle($kid)"

        companion object {
            fun decoder(kid: String, b64: String?): Cle? = try {
                b64?.let { Cle(kid, Base64.getDecoder().decode(it)) }
            } catch (e: IllegalArgumentException) {
                null
            }
        }
    }

    fun nouvelleCle(alea: SecureRandom): Cle {
        val kid = ByteArray(8).also(alea::nextBytes).joinToString("") { "%02x".format(it) }
        return Cle(kid, ByteArray(32).also(alea::nextBytes))
    }

    /** Identifiant de la cle d'une valeur chiffree, ou null si la valeur n'est pas au format. */
    fun kid(valeur: String?): String? {
        val p = valeur?.split(':', limit = 3) ?: return null
        return if (p.size == 3 && p[0] == VERSION && KID.matches(p[1])) p[1] else null
    }

    fun chiffrer(cle: Cle, auteur: String, clientId: String, champ: String, clair: String, alea: SecureRandom): String {
        val iv = ByteArray(TAILLE_IV).also(alea::nextBytes)
        val c = Cipher.getInstance(TRANSFORMATION)
        c.init(Cipher.ENCRYPT_MODE, SecretKeySpec(cle.octets, "AES"), GCMParameterSpec(TAILLE_TAG, iv))
        c.updateAAD(associees(cle.kid, auteur, clientId, champ))
        val chiffre = c.doFinal(clair.toByteArray(Charsets.UTF_8))
        return "$VERSION:${cle.kid}:" + Base64.getEncoder().encodeToString(iv + chiffre)
    }

    /** Valeur en clair, ou null : autre cle, autre ligne, autre champ, valeur alteree ou en clair. */
    fun dechiffrer(cle: Cle?, auteur: String, clientId: String, champ: String, valeur: String?): String? {
        if (cle == null || valeur == null || kid(valeur) != cle.kid) return null
        return try {
            val tout = Base64.getDecoder().decode(valeur.split(':', limit = 3)[2])
            if (tout.size <= TAILLE_IV) return null
            val c = Cipher.getInstance(TRANSFORMATION)
            c.init(Cipher.DECRYPT_MODE, SecretKeySpec(cle.octets, "AES"), GCMParameterSpec(TAILLE_TAG, tout, 0, TAILLE_IV))
            c.updateAAD(associees(cle.kid, auteur, clientId, champ))
            String(c.doFinal(tout, TAILLE_IV, tout.size - TAILLE_IV), Charsets.UTF_8)
        } catch (e: Exception) {
            null
        }
    }

    private fun associees(kid: String, auteur: String, clientId: String, champ: String): ByteArray =
        "sigtb-r6|$VERSION|$kid|${auteur.trim().lowercase()}|$clientId|$champ".toByteArray(Charsets.UTF_8)
}
