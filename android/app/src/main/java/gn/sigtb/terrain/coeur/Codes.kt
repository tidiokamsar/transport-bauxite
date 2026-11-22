package gn.sigtb.terrain.coeur

/**
 * Formats des codes saisis sur la tablette.
 * - Invitation (lot 2, contrats 3.2) : 12 caracteres, groupes de 4 (XXXX-XXXX-XXXX), alphabet de
 *   32 signes sans I ni O ; le serveur ignore tirets et casse.
 * - Code chauffeur (decision du proprietaire du 2026-11-22, contrats 3.7) : 6 chiffres.
 */
object Codes {
    const val LONGUEUR_INVITATION = 12
    const val LONGUEUR_CODE_CHAUFFEUR = 6

    /** Normalise une saisie ou le contenu d'un QR ; null si aucun code complet n'y figure. */
    fun invitation(brut: String?): String? {
        if (brut == null) return null
        val m = Regex("([A-Za-z0-9]{4})-?([A-Za-z0-9]{4})-?([A-Za-z0-9]{4})").find(brut) ?: return null
        return m.groupValues.drop(1).joinToString("-").uppercase()
    }

    /** Saisie en cours : caracteres utiles en majuscules, tirets remis tous les 4 caracteres. */
    fun formaterSaisieInvitation(brut: String): String =
        brut.uppercase().filter { it.isLetterOrDigit() }.take(LONGUEUR_INVITATION).chunked(4).joinToString("-")

    fun codeChauffeurValide(code: String): Boolean =
        code.length == LONGUEUR_CODE_CHAUFFEUR && code.all { it in '0'..'9' }
}
