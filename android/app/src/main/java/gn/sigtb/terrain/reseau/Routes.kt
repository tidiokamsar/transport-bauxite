package gn.sigtb.terrain.reseau

/**
 * Seul endroit ou figurent les noms de fonctions serveur. Etat constate en production
 * (`dfc929b`, migrations 20261202090000 appareils, 20261203090000 positions et service,
 * 20261203110000 evenements terrain) : toutes sont des RPC PostgREST, appelees avec la cle
 * publique ; le jeton d'appareil est passe en `p_jeton` (fonctions du lot 2) ou dans l'en-tete
 * `X-SIGTB-Jeton` (toutes les autres).
 */
object Routes {
    const val RPC = "/rest/v1/rpc"

    // Appareil (D-152)
    const val ECHANGER_INVITATION = "$RPC/appareil_echanger_invitation"
    const val AUTHENTIFIER = "$RPC/appareil_authentifier"
    const val RENOUVELER_JETON = "$RPC/appareil_renouveler_jeton"
    const val DIAGNOSTIC = "$RPC/appareil_diagnostic"

    // Positions et service du chauffeur (D-157)
    const val ENVOYER_POSITIONS = "$RPC/appareil_envoyer_positions"
    const val CHAUFFEURS_AFFECTES = "$RPC/appareil_chauffeurs_affectes"
    const val OUVRIR_SERVICE = "$RPC/appareil_ouvrir_service"
    const val FERMER_SERVICE = "$RPC/appareil_fermer_service"
    const val ETAT_SERVICE = "$RPC/appareil_etat_service"
    /** Accorde aux comptes seulement en production (pas a anon) : appele rarement, echec silencieux. */
    const val GPS_PARAMETRES = "$RPC/gps_parametres"

    // Declarations hors ligne et photos (D-159)
    const val SYNCHRONISER = "$RPC/appareil_synchroniser"
    const val ENREGISTRER_PIECE = "$RPC/appareil_enregistrer_piece"
    const val CONFIRMER_PIECE = "$RPC/appareil_confirmer_piece"

    // Listes de choix des saisies structurees (D-221)
    const val LISTES_TERRAIN = "$RPC/appareil_listes_terrain"
    // Controle avant depart (D-217, contrat 7.3)
    const val POINTS_CONTROLE_DEPART = "$RPC/appareil_points_controle_depart"
    // Arrets declares (D-231) et releve de passation (D-232)
    const val CODES_ARRET = "$RPC/appareil_codes_arret"
    const val DERNIERE_RELEVE = "$RPC/appareil_derniere_releve"
    const val STOCKAGE_OBJET = "/storage/v1/object"

    /** Code SQL du refus d'un jeton (inconnu, expire, appareil suspendu, revoque ou remplace). */
    const val CODE_JETON_REFUSE = "28000"

    /** Trois photos au plus par evenement (appareil_enregistrer_piece). */
    const val PHOTOS_MAX = 3

    /** En-tetes d'appareil (contrats, section 2). Le jeton n'est jamais place dans l'URL. */
    const val ENTETE_APPAREIL = "X-SIGTB-Appareil"
    const val ENTETE_JETON = "X-SIGTB-Jeton"
    const val ENTETE_VERSION = "X-SIGTB-App-Version"
}
