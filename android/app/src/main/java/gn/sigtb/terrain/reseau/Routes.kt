package gn.sigtb.terrain.reseau

/**
 * Seul endroit ou figurent les noms de routes et de fonctions serveur (contrats d'API).
 * Routes Edge versionnees `/functions/v1/sigtb-terrain/v1/...` (contrats, section 1.3).
 */
object Routes {
    private const val TERRAIN = "/functions/v1/sigtb-terrain/v1"

    const val ACTIVER = "$TERRAIN/appareils/activer"
    const val CONFIGURATION = "$TERRAIN/appareils/configuration"
    const val SANTE = "$TERRAIN/appareils/sante"
    const val POSITIONS = "$TERRAIN/positions"

    const val CONNEXION = "/auth/v1/token?grant_type=password"
    const val RAFRAICHIR = "/auth/v1/token?grant_type=refresh_token"

    const val RPC = "/rest/v1/rpc"
    const val OUVRIR_SESSION_TERRAIN = "$RPC/ouvrir_session_terrain"
    const val SYNCHRONISER = "$RPC/synchroniser_saisies_mobile"
    const val ENREGISTRER_PIECE = "$RPC/enregistrer_piece_jointe"
    const val CONFIRMER_PIECE = "$RPC/confirmer_piece_jointe"

    const val STOCKAGE_OBJET = "/storage/v1/object"

    /**
     * Type d'objet des photos de declaration pour `enregistrer_piece_jointe` (D-083).
     * A ajouter cote serveur a `piece_resoudre_objet` par le lot 8 ; en attendant, le serveur
     * refusera la piece (statut « a arbitrer » localement, la declaration reste conservee).
     */
    const val OBJET_PIECE_DECLARATION = "evenement_operationnel"

    /** En-tetes d'appareil (contrats, section 2). Le jeton n'est jamais place dans l'URL. */
    const val ENTETE_APPAREIL = "X-SIGTB-Appareil"
    const val ENTETE_JETON = "X-SIGTB-Jeton"
    const val ENTETE_VERSION = "X-SIGTB-App-Version"
}
