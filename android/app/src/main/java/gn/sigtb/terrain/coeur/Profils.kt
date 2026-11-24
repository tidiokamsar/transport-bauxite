package gn.sigtb.terrain.coeur

/** Action proposee a l'accueil (gros bouton). */
enum class ActionAccueil(val libelle: String, val saisie: TypeSaisie? = null) {
    SERVICE("Mon service (chauffeur)"),
    /** Controle avant depart du camion (D-217), mis en avant quand il est exige et pas encore fait. */
    CONTROLE("Controle avant depart"),
    /** Ma mission : voyage engage, etape suivante (D-213), voyages suivants du poste (D-215). */
    ETAPE("Ma mission"),
    /** Consignes du dispatch, bouton « J'ai lu » (D-215). */
    CONSIGNES("Consignes du bureau"),
    /** Demande d'aide au bureau (D-215). */
    AIDE("Demander de l'aide"),
    TICKET("Ticket de pesee", TypeSaisie.TICKET_PESEE),
    COMPTEUR("Releve de compteur", TypeSaisie.RELEVE_COMPTEUR),
    CARBURANT("Carburant recu", TypeSaisie.CARBURANT),
    IMMOBILISATION("Immobilisation (debut ou fin)"),
    DECLARER("Declarer un probleme (panne, freins, pneu, accident...)"),
    MES_SAISIES("Mes saisies et leur etat"),
}

/**
 * Profil d'accueil de la tablette (D-221) : ordre et choix des gros boutons seulement. Ce n'est
 * pas un droit : la tablette ecrit par son jeton, le serveur fixe camion, chauffeur et site, et
 * toute saisie reste un evenement a qualifier par une personne.
 */
enum class Profil(val code: String, val libelle: String, val description: String, val actions: List<ActionAccueil>) {
    CHAUFFEUR(
        "chauffeur", "Chauffeur", "Service, controle avant depart, ma mission, consignes, aide, ticket de pesee, kilometres, carburant, incidents",
        listOf(ActionAccueil.SERVICE, ActionAccueil.CONTROLE, ActionAccueil.ETAPE, ActionAccueil.CONSIGNES, ActionAccueil.AIDE, ActionAccueil.TICKET, ActionAccueil.COMPTEUR, ActionAccueil.CARBURANT,
            ActionAccueil.DECLARER, ActionAccueil.IMMOBILISATION, ActionAccueil.MES_SAISIES),
    ),
    POINTEUR(
        "pointeur", "Pointeur", "Compteur d'heures, immobilisation, carburant de l'engin",
        listOf(ActionAccueil.COMPTEUR, ActionAccueil.IMMOBILISATION, ActionAccueil.CARBURANT,
            ActionAccueil.DECLARER, ActionAccueil.SERVICE, ActionAccueil.MES_SAISIES),
    ),
    PESEUR(
        "peseur", "Peseur", "Ticket de pesee du camion associe a cette tablette",
        listOf(ActionAccueil.TICKET, ActionAccueil.DECLARER, ActionAccueil.MES_SAISIES),
    );

    companion object {
        fun depuisCode(code: String?): Profil? = entries.firstOrNull { it.code == code }
    }
}
