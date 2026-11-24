package gn.sigtb.terrain.coeur

/**
 * « Me connecter (espace agent) » (D-214 : une seule application, deux modes). Le mode camion
 * ecrit par le jeton de la tablette ; l'espace agent est l'application web SIGTB (PWA), ouverte
 * dans le navigateur du telephone, ou l'agent se connecte avec son propre compte et ses droits.
 * Aucune session ni mot de passe ne transite par l'application Android.
 */
object EspaceAgent {

    const val LIBELLE = "Me connecter (espace agent)"

    const val EXPLICATION = "Mode camion : la tablette envoie les saisies du camion avec son jeton, sans compte. " +
        "Espace agent : ouvre SIGTB dans le navigateur, ou vous vous connectez avec votre propre compte " +
        "(vos droits, vos ecrans, hors ligne gere par SIGTB)."

    /**
     * Adresse de l'application web : la racine du serveur configure (le meme que l'API). Null si
     * l'adresse n'est pas une URL https ou http valide (jamais d'adresse inventee).
     */
    fun adresse(urlServeur: String?): String? {
        val u = urlServeur?.trim()?.trimEnd('/') ?: return null
        if (!(u.startsWith("https://") || u.startsWith("http://"))) return null
        val hote = u.substringAfter("://").substringBefore('/')
        if (hote.isBlank() || hote.any { it.isWhitespace() }) return null
        return "$u/"
    }
}
