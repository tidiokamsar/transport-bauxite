package gn.sigtb.terrain.coeur

/**
 * Correction d'une saisie refusee sur la tablette, meme principe que la PWA (D-210) : la
 * correction est une NOUVELLE saisie (nouveau client_id) qui porte `corrige_client_id` ; le
 * serveur n'accepte le lien que vers une saisie du meme appareil, recue, non acceptee, de la meme
 * fonction et pas deja corrigee. L'originale n'est jamais effacee ni reecrite : elle passe a l'etat
 * local « remplacee », avec ses valeurs et son motif.
 */
object Corrections {

    /** Code d'accuse pour lequel une correction serait de nouveau refusee (operation mal formee, D-210 M-3). */
    private val CODES_NON_CORRIGEABLES = setOf("operation_invalide")

    /**
     * Une saisie se corrige si le serveur l'a refusee ou mise a arbitrer sans creer d'objet
     * (`objetServeurId` nul : une declaration acceptee dont seule la photo a ete refusee n'est pas
     * une saisie refusee), si elle n'est pas deja remplacee et si son code le permet.
     */
    fun peutCorriger(statut: String, objetServeurId: String?, remplaceePar: String?, codeRefus: String?): Boolean =
        (statut == StatutDeclaration.ERREUR_DEFINITIVE || statut == StatutDeclaration.A_ARBITRER) &&
            objetServeurId == null && remplaceePar == null && codeRefus !in CODES_NON_CORRIGEABLES

    /** Meme fonction serveur obligatoire (controle du serveur) : le type ne change pas a la correction. */
    fun memeFonction(typeOrigine: String, typeCorrection: String): Boolean {
        val a = TypeSaisie.depuisCode(typeOrigine)?.fonction ?: TypeDeclaration.depuisCode(typeOrigine)?.fonction
        val b = TypeSaisie.depuisCode(typeCorrection)?.fonction ?: TypeDeclaration.depuisCode(typeCorrection)?.fonction
        return a != null && a == b
    }
}
