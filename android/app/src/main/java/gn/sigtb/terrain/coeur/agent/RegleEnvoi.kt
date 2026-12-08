package gn.sigtb.terrain.coeur.agent

/**
 * Saisie en file, reduite a ce que la regle d'envoi regarde. `chaine` : cle d'une suite de
 * saisies dependantes sur un meme engin, peut-etre d'agents differents (base vie : sortie puis
 * retour ; arret : debut puis fin), par exemple `arret:<engin>` ; null pour une saisie isolee.
 */
data class SaisieEnFile(
    val clientId: String,
    val auteur: String,
    val captureLe: Long,
    val chaine: String? = null,
)

sealed class DecisionEnvoi {
    abstract val auteur: String

    /** Lot d'un seul auteur, envoye avec un jeton de cet auteur. */
    data class Envoyer(override val auteur: String, val jeton: String, val clientIds: List<String>) : DecisionEnvoi()

    /** Aucun jeton valide de l'auteur : ses saisies restent en file, l'agent doit se reconnecter. */
    data class ReconnexionRequise(override val auteur: String, val nombre: Int) : DecisionEnvoi()

    /** Saisies retenues derriere une saisie anterieure non envoyee de la meme chaine. */
    data class Retenues(override val auteur: String, val clientIds: List<String>) : DecisionEnvoi()
}

/**
 * Invariant d'auteur cote Android (R6, D-283) : une saisie ne part qu'avec un jeton dont le
 * sujet est son auteur ; un lot ne melange jamais deux auteurs. Sans jeton valide, rien n'est
 * envoye sous un autre compte ni sous l'appareil : « reconnexion requise ».
 *
 * Ordre : les lots suivent l'ordre global de capture (heure, puis client_id) ; un lot est une
 * suite de saisies consecutives d'un meme auteur, et ne porte qu'une saisie par chaine (la porte
 * poursuit un lot apres une erreur passagere : une fin envoyee avec un debut renvoye serait
 * refusee pour de bon). Une saisie posterieure a une saisie non
 * envoyee (reconnexion requise ou retenue) de la meme chaine est retenue : envoyee avant elle,
 * le serveur la refuserait (retour sans sortie, fin sans debut). `dejaBloquees` : chaines d'une
 * saisie non envoyee lue avant cette liste (page precedente de la file).
 */
object RegleEnvoi {
    const val TAILLE_LOT = 50

    fun planifier(
        attente: List<SaisieEnFile>,
        jetons: Map<String, String?>,
        taille: Int = TAILLE_LOT,
        dejaBloquees: Set<String> = emptySet(),
    ): List<DecisionEnvoi> {
        require(taille > 0)
        val parAuteur = jetons.entries.associate { it.key.trim().lowercase() to it.value }
        val envois = mutableListOf<DecisionEnvoi>()
        val manquants = linkedMapOf<String, Int>()
        val retenues = linkedMapOf<String, MutableList<String>>()
        val bloques = dejaBloquees.toMutableSet()
        var auteurLot: String? = null
        var jetonLot: String? = null
        val lot = mutableListOf<String>()
        val chainesLot = mutableSetOf<String>()

        fun clore() {
            if (lot.isNotEmpty()) envois += DecisionEnvoi.Envoyer(auteurLot!!, jetonLot!!, lot.toList())
            lot.clear()
            chainesLot.clear()
        }

        for (s in attente.sortedWith(compareBy({ it.captureLe }, { it.clientId }))) {
            val auteur = s.auteur.trim().lowercase()
            val jeton = parAuteur[auteur]?.takeIf { JetonAcces.estDe(it, auteur) }
            when {
                jeton == null -> {
                    manquants[auteur] = (manquants[auteur] ?: 0) + 1
                    s.chaine?.let { bloques += it }
                }
                s.chaine != null && s.chaine in bloques -> retenues.getOrPut(auteur) { mutableListOf() } += s.clientId
                else -> {
                    if (auteur != auteurLot || lot.size >= taille || (s.chaine != null && s.chaine in chainesLot)) {
                        clore()
                        auteurLot = auteur
                        jetonLot = jeton
                    }
                    lot += s.clientId
                    s.chaine?.let { chainesLot += it }
                }
            }
        }
        clore()
        return envois + manquants.map { (a, n) -> DecisionEnvoi.ReconnexionRequise(a, n) } +
            retenues.map { (a, ids) -> DecisionEnvoi.Retenues(a, ids) }
    }
}
