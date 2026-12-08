package gn.sigtb.terrain.coeur.agent

/** Saisie en file, reduite a ce que la regle d'envoi regarde. */
data class SaisieEnFile(val clientId: String, val auteur: String, val captureLe: Long)

sealed class DecisionEnvoi {
    abstract val auteur: String

    /** Lot d'un seul auteur, envoye avec un jeton de cet auteur. */
    data class Envoyer(override val auteur: String, val jeton: String, val clientIds: List<String>) : DecisionEnvoi()

    /** Aucun jeton valide de l'auteur : ses saisies restent en file, l'agent doit se reconnecter. */
    data class ReconnexionRequise(override val auteur: String, val nombre: Int) : DecisionEnvoi()
}

/**
 * Invariant d'auteur cote Android (R6, D-283) : une saisie ne part qu'avec un jeton dont le
 * sujet est son auteur ; un lot ne melange jamais deux auteurs. Sans jeton valide, rien n'est
 * envoye sous un autre compte ni sous l'appareil : « reconnexion requise ».
 */
object RegleEnvoi {
    const val TAILLE_LOT = 50

    fun planifier(attente: List<SaisieEnFile>, jetons: Map<String, String?>, taille: Int = TAILLE_LOT): List<DecisionEnvoi> {
        require(taille > 0)
        return attente.groupBy { it.auteur.trim().lowercase() }.toSortedMap().flatMap { (auteur, saisies) ->
            val jeton = jetons.entries.firstOrNull { it.key.trim().lowercase() == auteur }?.value
            if (jeton == null || !JetonAcces.estDe(jeton, auteur)) {
                listOf(DecisionEnvoi.ReconnexionRequise(auteur, saisies.size))
            } else {
                saisies.sortedWith(compareBy({ it.captureLe }, { it.clientId })).chunked(taille).map { lot ->
                    DecisionEnvoi.Envoyer(auteur, jeton, lot.map { it.clientId })
                }
            }
        }
    }
}
