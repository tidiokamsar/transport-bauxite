package gn.sigtb.terrain.coeur

/** Accuse du serveur pour un lot de positions (contrats d'API, section 4). */
data class AccuseLot(
    val lotClientId: String,
    val acceptees: Int,
    val dejaRecues: Int,
    val rejetees: List<Rejet>,
    val derniereSequenceAcceptee: Long?,
    val recuLe: String?,
) {
    data class Rejet(val sequence: Long, val code: String)
}

/**
 * Ce que le terminal fait de chaque ligne d'un lot apres l'accuse.
 * - aSupprimer : accusees (acceptees ou deja recues), retirees de la file ;
 * - aRejeter : refusees par le serveur, conservees localement avec leur motif, jamais renvoyees ;
 * - aRemettre : non couvertes par l'accuse, rendues a la file pour un prochain lot.
 */
data class DecisionPurge(
    val aSupprimer: List<Long>,
    val aRejeter: Map<Long, String>,
    val aRemettre: List<Long>,
)

object FileEnvoi {

    const val LOT_MAX_CONTRAT = 200
    const val LOT_MIN = 1

    /**
     * Regle du contrat : le terminal ne purge que jusqu'a `derniere_sequence_acceptee`, et
     * seulement apres l'accuse. Un accuse d'un autre lot ne purge rien.
     */
    fun deciderPurge(sequencesDuLot: List<Long>, lotClientId: String, accuse: AccuseLot): DecisionPurge {
        if (accuse.lotClientId != lotClientId) {
            return DecisionPurge(emptyList(), emptyMap(), sequencesDuLot.sorted())
        }
        val rejets = accuse.rejetees.associate { it.sequence to it.code }
        val supprimer = mutableListOf<Long>()
        val rejeter = mutableMapOf<Long, String>()
        val remettre = mutableListOf<Long>()
        val plafond = accuse.derniereSequenceAcceptee
        for (s in sequencesDuLot.sorted()) {
            val code = rejets[s]
            when {
                code != null -> rejeter[s] = code
                plafond != null && s <= plafond -> supprimer += s
                else -> remettre += s
            }
        }
        return DecisionPurge(supprimer, rejeter, remettre)
    }

    /** Taille de lot apres un refus « lot trop grand » (413) : moitie, au moins 1. */
    fun reduireLot(actuel: Int): Int = (actuel / 2).coerceAtLeast(LOT_MIN)

    /** Taille effective : celle du serveur (`lot_max`) bornee par le contrat. */
    fun tailleLot(lotMaxServeur: Int?, reduit: Int?): Int {
        val base = (lotMaxServeur ?: LOT_MAX_CONTRAT).coerceIn(LOT_MIN, LOT_MAX_CONTRAT)
        return if (reduit != null) reduit.coerceIn(LOT_MIN, base) else base
    }
}
