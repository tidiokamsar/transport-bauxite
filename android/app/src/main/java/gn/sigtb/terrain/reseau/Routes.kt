package gn.sigtb.terrain.reseau

/**
 * Seul endroit ou figurent les noms de routes et de fonctions serveur (contrats d'API).
 *
 * Lot 2 (D-152, implemente) : fonctions RPC d'appareil appelees avec la cle publique et le
 * jeton d'appareil en parametre `p_jeton`. Lot 4 : la porte de synchronisation lit le jeton dans
 * l'en-tete `X-SIGTB-Jeton`. Lot 5 (a venir) : positions, configuration (Edge) et ouverture du
 * service par le chauffeur (RPC, jeton en en-tete), contrats 3.7.
 */
object Routes {
    const val RPC = "/rest/v1/rpc"
    private const val TERRAIN = "/functions/v1/sigtb-terrain/v1"

    // Lot 2 (noms definitifs)
    const val ECHANGER_INVITATION = "$RPC/appareil_echanger_invitation"
    const val AUTHENTIFIER = "$RPC/appareil_authentifier"
    const val RENOUVELER_JETON = "$RPC/appareil_renouveler_jeton"
    const val DIAGNOSTIC = "$RPC/appareil_diagnostic"

    // Lot 5 (contrats cibles)
    const val CONFIGURATION = "$TERRAIN/appareils/configuration"
    const val POSITIONS = "$TERRAIN/positions"
    const val CHAUFFEURS_AFFECTES = "$RPC/appareil_chauffeurs_affectes"
    const val OUVRIR_SERVICE = "$RPC/appareil_ouvrir_service"
    const val FERMER_SERVICE = "$RPC/appareil_fermer_service"

    // Lots 4 et 8
    const val SYNCHRONISER = "$RPC/synchroniser_saisies_mobile"
    const val ENREGISTRER_PIECE = "$RPC/enregistrer_piece_jointe"
    const val CONFIRMER_PIECE = "$RPC/confirmer_piece_jointe"
    const val STOCKAGE_OBJET = "/storage/v1/object"

    /**
     * Type d'objet des photos de declaration pour `enregistrer_piece_jointe` (D-083).
     * A ajouter cote serveur a `piece_resoudre_objet`, avec l'acces par jeton d'appareil (lot 8) ;
     * en attendant, la photo est refusee et la declaration passe « a arbitrer », conservee.
     */
    const val OBJET_PIECE_DECLARATION = "evenement_operationnel"

    /** Code SQL du refus d'un jeton (inconnu, expire, appareil suspendu, revoque ou remplace). */
    const val CODE_JETON_REFUSE = "28000"

    /** En-tetes d'appareil (contrats, section 2). Le jeton n'est jamais place dans l'URL. */
    const val ENTETE_APPAREIL = "X-SIGTB-Appareil"
    const val ENTETE_JETON = "X-SIGTB-Jeton"
    const val ENTETE_VERSION = "X-SIGTB-App-Version"
}
