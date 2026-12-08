package gn.sigtb.terrain.securite

import gn.sigtb.terrain.coeur.agent.ChiffreSaisies

/** Coffre de secrets chiffres (CoffreSecrets : cle AES-GCM du Keystore). Interface pour les tests JVM. */
/** Etat d'une entree du coffre, sans la rendre. */
enum class EtatEntree {
    ABSENTE,
    LISIBLE,

    /** Ne sera plus jamais lisible : cle du Keystore remplacee ou contenu altere. */
    PERDUE,

    /** Keystore momentanement indisponible : a reessayer. */
    INDISPONIBLE,
}

interface Coffre {
    fun lire(nom: String): String?
    /** Faux si l'ecriture a echoue (Keystore indisponible) : rien n'est leve. */
    fun ecrire(nom: String, valeur: String?): Boolean
    fun etat(nom: String): EtatEntree = if (lire(nom) != null) EtatEntree.LISIBLE else EtatEntree.ABSENTE
}

/**
 * Secrets d'un agent sur la tablette (R6, D-283), chiffres par le Keystore : jeton d'acces,
 * jeton de renouvellement, empreinte du code de deverrouillage et cles de chiffrement de ses
 * saisies. Le mot de passe du compte n'est jamais conserve. Les noms sont propres a chaque
 * agent : rien n'est partage entre agents.
 *
 * Cles des saisies : chacune sous son propre nom (`cle:<kid>`), jamais ecrasee ni effacee ;
 * `cle_active` designe celle des nouvelles saisies. Une cle momentanement illisible n'est
 * donc jamais remplacee sous le meme nom : ses saisies redeviennent lisibles avec elle.
 */
class CoffreAgents(private val coffre: Coffre) {
    fun acces(agent: String): String? = coffre.lire(nom(agent, "acces"))
    fun renouvellement(agent: String): String? = coffre.lire(nom(agent, "renouvellement"))
    fun empreinteCode(agent: String): String? = coffre.lire(nom(agent, "code"))

    /**
     * Le jeton de renouvellement est ecrit avant le jeton d'acces : un renouvellement interrompu
     * ne perd pas la session. Une ecriture echouee est retentee une fois ; faux si elle echoue
     * encore (le jeton de renouvellement precedent, deja consomme, sera refuse : reconnexion).
     */
    fun enregistrerSession(agent: String, acces: String, renouvellement: String): Boolean {
        val r = coffre.ecrire(nom(agent, "renouvellement"), renouvellement) || coffre.ecrire(nom(agent, "renouvellement"), renouvellement)
        if (!r) return false
        return coffre.ecrire(nom(agent, "acces"), acces) || coffre.ecrire(nom(agent, "acces"), acces)
    }

    fun enregistrerEmpreinte(agent: String, empreinte: String) = coffre.ecrire(nom(agent, "code"), empreinte)

    /** Cle active des nouvelles saisies, ou null (jamais creee ou illisible). */
    fun cleActive(agent: String): ChiffreSaisies.Cle? = coffre.lire(nom(agent, "cle_active"))?.let { cle(agent, it) }

    /** Etat de l'entree de la cle `kid` : distingue une cle perdue d'un Keystore momentanement indisponible. */
    fun etatCle(agent: String, kid: String): EtatEntree = coffre.etat(nom(agent, "cle:$kid"))

    /** Cle d'identifiant `kid`, ou null (inconnue ou illisible). */
    fun cle(agent: String, kid: String): ChiffreSaisies.Cle? = ChiffreSaisies.Cle.decoder(kid, coffre.lire(nom(agent, "cle:$kid")))

    /** Nouvelle cle active : ecrite sous son propre nom avant d'etre designee active. */
    fun activerNouvelleCle(agent: String, cle: ChiffreSaisies.Cle): Boolean {
        if (coffre.lire(nom(agent, "cle:${cle.kid}")) != null) return false
        return coffre.ecrire(nom(agent, "cle:${cle.kid}"), cle.encoder()) && coffre.ecrire(nom(agent, "cle_active"), cle.kid)
    }

    /** Fin de session (refus du serveur) : jetons effaces ; empreinte, cles et saisies conservees. */
    fun oublierSession(agent: String) {
        coffre.ecrire(nom(agent, "acces"), null)
        coffre.ecrire(nom(agent, "renouvellement"), null)
    }

    private fun nom(agent: String, quoi: String) = "agent:${agent.trim().lowercase()}:$quoi"
}
