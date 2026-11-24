package gn.sigtb.terrain.coeur

/**
 * Declarations terrain (CDC directeur 6.6) et fonction de la liste blanche qui les recoit
 * (contrats d'API, section 7). Le serveur decide de la suite (immobilisation, incident) :
 * l'application ne cree rien d'autre qu'une declaration.
 */
enum class TypeDeclaration(
    val code: String,
    val libelle: String,
    val fonction: String,
    /** Parametres fixes propres au type (ex. phase de la pause). */
    val parametresFixes: Map<String, String> = emptyMap(),
) {
    PANNE("panne", "Panne", FONCTION_EVENEMENT),
    ACCIDENT("accident", "Accident", FONCTION_EVENEMENT),
    ANOMALIE("anomalie", "Anomalie", FONCTION_EVENEMENT),
    PROBLEME_CHARGEMENT("probleme_chargement", "Probleme de chargement", FONCTION_EVENEMENT),
    PAUSE_DEBUT("pause_debut", "Debut de pause", "declarer_pause", mapOf("phase" to "debut")),
    PAUSE_FIN("pause_fin", "Fin de pause", "declarer_pause", mapOf("phase" to "fin")),
    ARRIVEE("arrivee", "Arrivee", "declarer_arrivee");

    companion object {
        fun depuisCode(code: String): TypeDeclaration? = entries.firstOrNull { it.code == code }
    }
}

private const val FONCTION_EVENEMENT = "declarer_evenement_terrain"

/** Statuts locaux d'une declaration ; seul SYNCHRONISEE signifie « confirme par le serveur ». */
object StatutDeclaration {
    const val EN_ATTENTE = "en_attente"
    /** Declaration acceptee, photos pas encore toutes confirmees : pas encore « synchronisee ». */
    const val PIECES_EN_ATTENTE = "pieces_en_attente"
    const val SYNCHRONISEE = "synchronisee"
    const val A_ARBITRER = "a_arbitrer"
    const val ERREUR_DEFINITIVE = "erreur_definitive"
    /** Saisie refusee puis corrigee par une nouvelle saisie liee (D-210) : conservee, jamais renvoyee. */
    const val REMPLACEE = "remplacee"

    fun libelle(statut: String): String = when (statut) {
        EN_ATTENTE -> "Sur la tablette, en attente d'envoi"
        PIECES_EN_ATTENTE -> "Recue, photo en cours d'envoi"
        SYNCHRONISEE -> "Confirmee par le serveur"
        A_ARBITRER -> "A arbitrer : a voir avec le chef de poste, ou a corriger"
        ERREUR_DEFINITIVE -> "Refusee par le serveur : a corriger"
        REMPLACEE -> "Corrigee par une nouvelle saisie"
        else -> statut
    }
}

object StatutPhoto {
    const val EN_ATTENTE = "en_attente"
    const val ENREGISTREE = "enregistree"
    const val TELEVERSEE = "televersee"
    const val CONFIRMEE = "confirmee"
    const val ERREUR_DEFINITIVE = "erreur_definitive"
}

object StatutPosition {
    const val EN_ATTENTE = "en_attente"
    const val REJETEE = "rejetee"
}
