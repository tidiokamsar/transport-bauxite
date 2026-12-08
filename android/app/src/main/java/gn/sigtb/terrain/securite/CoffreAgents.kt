package gn.sigtb.terrain.securite

/** Coffre de secrets chiffres (CoffreSecrets : cle AES-GCM du Keystore). Interface pour les tests JVM. */
interface Coffre {
    fun lire(nom: String): String?
    fun ecrire(nom: String, valeur: String?)
}

/**
 * Secrets d'un agent sur la tablette (R6, D-283), chiffres par le Keystore : jeton d'acces,
 * jeton de renouvellement et empreinte du code de deverrouillage. Le mot de passe du compte
 * n'est jamais conserve. Les cles sont propres a chaque agent : rien n'est partage entre agents.
 */
class CoffreAgents(private val coffre: Coffre) {
    fun acces(agent: String): String? = coffre.lire(nom(agent, "acces"))
    fun renouvellement(agent: String): String? = coffre.lire(nom(agent, "renouvellement"))
    fun empreinteCode(agent: String): String? = coffre.lire(nom(agent, "code"))

    /** Le jeton de renouvellement est ecrit avant le jeton d'acces : un renouvellement interrompu ne perd pas la session. */
    fun enregistrerSession(agent: String, acces: String, renouvellement: String) {
        coffre.ecrire(nom(agent, "renouvellement"), renouvellement)
        coffre.ecrire(nom(agent, "acces"), acces)
    }

    fun enregistrerEmpreinte(agent: String, empreinte: String) = coffre.ecrire(nom(agent, "code"), empreinte)

    /** Fin de session (refus du serveur) : jetons effaces, empreinte conservee, saisies conservees. */
    fun oublierSession(agent: String) {
        coffre.ecrire(nom(agent, "acces"), null)
        coffre.ecrire(nom(agent, "renouvellement"), null)
    }

    private fun nom(agent: String, quoi: String) = "agent:${agent.trim().lowercase()}:$quoi"
}
