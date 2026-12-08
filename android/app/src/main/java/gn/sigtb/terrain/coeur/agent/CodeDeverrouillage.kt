package gn.sigtb.terrain.coeur.agent

import java.security.MessageDigest
import java.util.Base64
import javax.crypto.SecretKeyFactory
import javax.crypto.spec.PBEKeySpec

/**
 * Code de deverrouillage local d'un agent (R6, D-283). Il ouvre l'espace de l'agent sur une
 * tablette partagee ; il ne remplace pas le mot de passe du compte, qui n'est jamais conserve.
 *
 * Seule une empreinte PBKDF2 (sel propre a l'agent) est gardee, elle-meme chiffree par la cle
 * du Keystore de la tablette (CoffreSecrets) : une copie de la base ou des preferences ne
 * suffit pas a l'attaquer hors de la tablette. Apres ESSAIS_MAX erreurs, l'espace exige une
 * reconnexion en ligne avec le mot de passe.
 */
object CodeDeverrouillage {
    const val LONGUEUR_MIN = 6
    const val LONGUEUR_MAX = 12
    const val ESSAIS_MAX = 5
    const val ITERATIONS = 120_000
    private const val ALGO = "PBKDF2WithHmacSHA256"
    private const val PREFIXE = "pbkdf2-sha256"

    data class Empreinte(val iterations: Int, val sel: ByteArray, val hash: ByteArray)

    /** Message d'erreur, ou null si le code est acceptable (et egal a sa confirmation si fournie). */
    fun valider(code: String?, confirmation: String? = null): String? {
        val c = code?.trim().orEmpty()
        if (c.length !in LONGUEUR_MIN..LONGUEUR_MAX || !c.all { it in '0'..'9' }) {
            return "Le code comporte de $LONGUEUR_MIN a $LONGUEUR_MAX chiffres"
        }
        if (c.toSet().size == 1) return "Code trop simple : chiffres tous identiques"
        val pas = c.zipWithNext { a, b -> b - a }.toSet()
        if (pas == setOf(1) || pas == setOf(-1)) return "Code trop simple : suite de chiffres"
        if (confirmation != null && confirmation.trim() != c) return "Les deux codes ne sont pas identiques"
        return null
    }

    fun empreinte(code: String, sel: ByteArray, iterations: Int = ITERATIONS): Empreinte {
        require(sel.size >= 16) { "sel de 16 octets au moins" }
        val spec = PBEKeySpec(code.trim().toCharArray(), sel, iterations, 256)
        try {
            val hash = SecretKeyFactory.getInstance(ALGO).generateSecret(spec).encoded
            return Empreinte(iterations, sel.copyOf(), hash)
        } finally {
            spec.clearPassword()
        }
    }

    fun encoder(e: Empreinte): String {
        val b = Base64.getEncoder()
        return "$PREFIXE$${e.iterations}$${b.encodeToString(e.sel)}$${b.encodeToString(e.hash)}"
    }

    fun decoder(s: String?): Empreinte? {
        val p = s?.split('$') ?: return null
        if (p.size != 4 || p[0] != PREFIXE) return null
        return try {
            val it = p[1].toInt()
            if (it < 10_000) return null
            Empreinte(it, Base64.getDecoder().decode(p[2]), Base64.getDecoder().decode(p[3]))
        } catch (e: Exception) {
            null
        }
    }

    /** Comparaison a temps constant. */
    fun verifier(code: String?, encodee: String?): Boolean {
        val e = decoder(encodee) ?: return false
        val c = code?.trim().orEmpty()
        if (c.isEmpty()) return false
        return MessageDigest.isEqual(empreinte(c, e.sel, e.iterations).hash, e.hash)
    }
}
