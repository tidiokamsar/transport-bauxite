package gn.sigtb.terrain.coeur

/**
 * Etat « Mise a jour requise » (D-210) : le serveur refuse la synchronisation des saisies pour une
 * version inferieure a la version minimale android (`version_application_refusee`, SQLSTATE PT426,
 * HTTP 426, classe `VERSION_REFUSEE` par [Reprise.classer]). Contenu de l'ecran calcule ici, sans
 * Android, pour etre teste sous JVM ; l'ecran Compose (`ui/Ecrans.kt`) ne fait que l'afficher.
 */
object MiseAJour {
    const val PREFIXE_REFUS = "version_application_refusee"

    /** Adresse de telechargement de l'APK servie par le serveur (D-207), hors des releases du site. */
    fun adresseApk(urlServeur: String): String = urlServeur.trimEnd('/') + "/telechargements/sigtb-terrain.apk"

    data class Contenu(
        val titre: String,
        val motif: String,
        val consigne: String,
        val libelleLien: String,
        val lien: String,
    )

    /** Motif lisible du serveur : prefixe technique retire ; message absent : texte generique, jamais de version supposee. */
    fun motif(message: String?): String {
        val brut = message?.trim().orEmpty()
        val sansPrefixe = if (brut.startsWith(PREFIXE_REFUS)) brut.removePrefix(PREFIXE_REFUS).trimStart(' ', ':').trim() else brut
        return sansPrefixe.ifBlank { "La version de cette application n'est plus acceptee par le serveur." }
    }

    /** Contenu de l'ecran, ou null si aucun refus de version n'est en cours. */
    fun contenu(versionMinRequise: String?, versionApp: String, urlServeur: String): Contenu? {
        if (versionMinRequise == null) return null
        return Contenu(
            titre = "Mise a jour requise",
            motif = motif(versionMinRequise) + " (version installee : $versionApp)",
            consigne = "Les saisies et positions en attente restent enregistrees sur la tablette : elles partiront " +
                "apres l'installation de la nouvelle version. Installer la mise a jour par-dessus l'application : la desinstaller effacerait les saisies en attente.",
            libelleLien = "Telecharger la nouvelle version",
            lien = adresseApk(urlServeur),
        )
    }
}
