package gn.sigtb.terrain.securite

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.util.Log
import java.security.KeyStore
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Secret de la tablette (jeton d'appareil ; aucun secret de chauffeur n'est conserve), chiffre par une
 * cle AES-256-GCM non exportable de l'Android Keystore. Les valeurs chiffrees sont rangees
 * dans des preferences privees ; la cle ne quitte jamais le Keystore.
 *
 * La cle n'exige pas l'authentification de l'utilisateur : la collecte doit fonctionner
 * ecran verrouille. Une cle invalidee (reinitialisation du verrouillage sur certains
 * constructeurs) rend les secrets illisibles : la tablette doit alors etre reenregistree.
 */
class CoffreSecrets(context: Context) : Coffre {

    private val prefs = context.applicationContext.getSharedPreferences(FICHIER, Context.MODE_PRIVATE)

    @Synchronized
    override fun ecrire(nom: String, valeur: String?): Boolean {
        if (valeur == null) return prefs.edit().remove(nom).commit()
        return try {
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.ENCRYPT_MODE, cle())
            val chiffre = cipher.doFinal(valeur.toByteArray(Charsets.UTF_8))
            val iv = cipher.iv
            val tout = ByteArray(1 + iv.size + chiffre.size)
            tout[0] = iv.size.toByte()
            System.arraycopy(iv, 0, tout, 1, iv.size)
            System.arraycopy(chiffre, 0, tout, 1 + iv.size, chiffre.size)
            prefs.edit().putString(nom, Base64.encodeToString(tout, Base64.NO_WRAP)).commit()
        } catch (e: Exception) {
            Log.e(TAG, "Secret $nom non ecrit", e)
            false
        }
    }

    @Synchronized
    override fun lire(nom: String): String? {
        val b64 = prefs.getString(nom, null) ?: return null
        return try {
            dechiffrer(b64)
        } catch (e: Exception) {
            Log.e(TAG, "Secret $nom illisible", e)
            null
        }
    }

    /**
     * PERDUE seulement sur une preuve d'illisibilite definitive : etiquette GCM refusee (cle du
     * Keystore remplacee, contenu altere) ou format corrompu. Toute autre erreur (Keystore
     * occupe, verrouille, indisponible) est INDISPONIBLE : la valeur peut redevenir lisible.
     */
    @Synchronized
    override fun etat(nom: String): EtatEntree {
        val b64 = prefs.getString(nom, null) ?: return EtatEntree.ABSENTE
        return try {
            dechiffrer(b64)
            EtatEntree.LISIBLE
        } catch (e: AEADBadTagException) {
            EtatEntree.PERDUE
        } catch (e: IllegalArgumentException) {
            EtatEntree.PERDUE
        } catch (e: IndexOutOfBoundsException) {
            EtatEntree.PERDUE
        } catch (e: Exception) {
            EtatEntree.INDISPONIBLE
        }
    }

    private fun dechiffrer(b64: String): String {
        val tout = Base64.decode(b64, Base64.NO_WRAP)
        val tailleIv = tout[0].toInt()
        val iv = tout.copyOfRange(1, 1 + tailleIv)
        val chiffre = tout.copyOfRange(1 + tailleIv, tout.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, cle(), GCMParameterSpec(128, iv))
        return String(cipher.doFinal(chiffre), Charsets.UTF_8)
    }

    fun effacerTout() {
        prefs.edit().clear().commit()
    }

    /**
     * Cle du coffre. Elle n'est creee que si l'alias n'existe pas : une cle presente mais
     * momentanement illisible leve une erreur (secret illisible), elle n'est jamais remplacee,
     * ce qui rendrait illisibles tous les secrets et les cles des agents.
     */
    private fun cle(): SecretKey {
        val ks = KeyStore.getInstance(KEYSTORE).apply { load(null) }
        if (ks.containsAlias(ALIAS)) {
            return ks.getKey(ALIAS, null) as? SecretKey ?: throw IllegalStateException("cle du coffre illisible")
        }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return gen.generateKey()
    }

    companion object {
        const val JETON_APPAREIL = "jeton_appareil"

        private const val FICHIER = "sigtb_coffre"
        private const val KEYSTORE = "AndroidKeyStore"
        private const val ALIAS = "sigtb_terrain_coffre_v1"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val TAG = "SigtbCoffre"
    }
}
