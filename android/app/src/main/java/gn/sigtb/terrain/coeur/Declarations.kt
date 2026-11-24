package gn.sigtb.terrain.coeur

/**
 * Famille d'affichage d'une declaration sur l'ecran « Declarer » (D-216) : technique (atelier),
 * securite, exploitation. Sert a la couleur et a l'ordre des boutons, jamais au routage (serveur).
 */
enum class FamilleDeclaration { TECHNIQUE, SECURITE, EXPLOITATION }

/**
 * Declarations terrain (CDC directeur 6.6, D-216) et fonction de la liste blanche qui les recoit
 * (contrats d'API, section 7). Les codes sont ceux du catalogue `evenements_types`
 * (`declaration_libre`) : jamais renommes, les APK precedentes envoient les memes. Le serveur
 * decide de la suite (routage par type, D-216) : l'application ne cree qu'une declaration.
 */
enum class TypeDeclaration(
    val code: String,
    val libelle: String,
    val fonction: String,
    val famille: FamilleDeclaration = FamilleDeclaration.EXPLOITATION,
    /** Description exigee par le serveur (contrat 7.2 : observation et autre anomalie). */
    val descriptionObligatoire: Boolean = false,
    /** Parametres fixes propres au type (ex. phase de la pause). */
    val parametresFixes: Map<String, String> = emptyMap(),
) {
    PANNE("panne", "Panne mecanique", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    PROBLEME_FREINAGE("probleme_freinage", "Freinage", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    PROBLEME_DIRECTION("probleme_direction", "Direction", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    PROBLEME_PNEUMATIQUE("probleme_pneumatique", "Pneumatique", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    PROBLEME_ELECTRIQUE("probleme_electrique", "Electrique", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    PROBLEME_MOTEUR("probleme_moteur", "Moteur", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    FUITE("fuite", "Fuite (huile, carburant, liquide)", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    IMMOBILISATION_SIGNALEE("immobilisation_signalee", "Camion immobilise", FONCTION_EVENEMENT, FamilleDeclaration.TECHNIQUE),
    ACCIDENT("accident", "Accident", FONCTION_EVENEMENT, FamilleDeclaration.SECURITE),
    ANOMALIE_SECURITE("anomalie_securite", "Anomalie de securite", FONCTION_EVENEMENT, FamilleDeclaration.SECURITE),
    PROBLEME_CHARGEMENT("probleme_chargement", "Probleme de chargement", FONCTION_EVENEMENT),
    ANOMALIE("anomalie", "Autre anomalie", FONCTION_EVENEMENT, descriptionObligatoire = true),
    OBSERVATION("observation", "Observation", FONCTION_EVENEMENT, descriptionObligatoire = true),
    PAUSE_DEBUT("pause_debut", "Debut de pause", "declarer_pause", parametresFixes = mapOf("phase" to "debut")),
    PAUSE_FIN("pause_fin", "Fin de pause", "declarer_pause", parametresFixes = mapOf("phase" to "fin")),
    ARRIVEE("arrivee", "Arrivee", "declarer_arrivee");

    companion object {
        fun depuisCode(code: String): TypeDeclaration? = entries.firstOrNull { it.code == code }

        /** Codes envoyes en `p_type` a `declarer_evenement_terrain` (catalogue `declaration_libre`). */
        fun codesLibres(): List<String> = entries.filter { it.fonction == FONCTION_EVENEMENT }.map { it.code }

        /** Erreur lisible, ou null si la declaration peut partir (meme regle que le serveur). */
        fun valider(type: TypeDeclaration, description: String?): String? = when {
            type.descriptionObligatoire && description.isNullOrBlank() -> "Decrire en quelques mots : « ${type.libelle} »"
            (description?.trim()?.length ?: 0) > 1000 -> "1000 caracteres au plus"
            else -> null
        }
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
