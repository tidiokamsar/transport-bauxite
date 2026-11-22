package gn.sigtb.terrain.coeur

/** Classe d'un echec d'appel, d'apres le statut HTTP et le code du corps d'erreur (contrats, section 12). */
enum class ClasseEchec {
    /**
     * Jeton d'appareil refuse par SIGTB : SQLSTATE 28000 des RPC du lot 2 (jeton inconnu ou expire,
     * appareil suspendu, revoque ou remplace) ou 401 portant un code SIGTB des routes Edge.
     * L'application cesse d'envoyer et de collecter, et l'affiche.
     */
    JETON_REFUSE,
    /** 401 sans code SIGTB : cle publique ou passerelle refusee (erreur de configuration du build). */
    PASSERELLE,
    /** 403 appareil_inactif ou appareil_non_associe : en attente ou sans camion. File conservee. */
    APPAREIL_INACTIF,
    /** 426 : version trop ancienne, envoi arrete jusqu'a la mise a jour. */
    VERSION_REFUSEE,
    /** 413 : lot trop grand, reduire et renvoyer. */
    LOT_TROP_GRAND,
    /** Reseau, 404 (route pas encore deployee), 408, 429, 5xx : renvoyer plus tard, memes identifiants. */
    TEMPORAIRE,
    /** Autre 4xx : requete refusee telle quelle, ne pas renvoyer a l'identique. */
    DEFINITIF,
}

object Reprise {

    /** Codes qui prouvent un refus du jeton d'appareil par SIGTB (contrats 3.4 et 12). */
    val CODES_JETON_REFUSE = setOf("28000", "jeton_invalide", "jeton_absent", "appareil_revoque")

    fun classer(http: Int?, code: String?): ClasseEchec = when {
        http == null -> ClasseEchec.TEMPORAIRE
        code in CODES_JETON_REFUSE -> ClasseEchec.JETON_REFUSE
        // Un 401 sans code SIGTB vient de la passerelle (cle publique absente ou refusee) :
        // ce n'est pas une revocation, la tablette ne s'arrete pas pour autant.
        http == 401 -> ClasseEchec.PASSERELLE
        http == 403 && (code == "appareil_inactif" || code == "appareil_non_associe") -> ClasseEchec.APPAREIL_INACTIF
        http == 426 -> ClasseEchec.VERSION_REFUSEE
        http == 413 -> ClasseEchec.LOT_TROP_GRAND
        http == 404 || http == 408 || http == 429 || http >= 500 -> ClasseEchec.TEMPORAIRE
        else -> ClasseEchec.DEFINITIF
    }

    /**
     * Attente exponentielle bornee (s) avant la tentative `n` (0 = premiere reprise).
     * WorkManager applique sa propre reprise exponentielle ; cette fonction sert a la boucle du
     * service et a l'affichage de la prochaine tentative.
     */
    fun attenteS(tentative: Int, baseS: Long = 30, maxS: Long = 30 * 60): Long {
        if (tentative <= 0) return baseS.coerceAtMost(maxS)
        val n = tentative.coerceAtMost(30)
        val brut = baseS shl n
        return if (brut <= 0 || brut > maxS) maxS else brut
    }
}

/** Action locale pour une operation de la porte de synchronisation (contrats, section 7). */
enum class ActionOperation { SYNCHRONISEE, A_ARBITRER, ERREUR_DEFINITIVE, A_RENVOYER }

object StatutsSynchronisation {
    fun interpreter(statut: String?): ActionOperation = when (statut) {
        "ok", "rejouee" -> ActionOperation.SYNCHRONISEE
        "a_arbitrer" -> ActionOperation.A_ARBITRER
        // « erreur » : statut actuel de D-103, archive cote serveur, equivalent a erreur_definitive.
        "erreur_definitive", "erreur" -> ActionOperation.ERREUR_DEFINITIVE
        // erreur_temporaire, statut absent ou inconnu : rien n'est presente comme synchronise.
        else -> ActionOperation.A_RENVOYER
    }
}
