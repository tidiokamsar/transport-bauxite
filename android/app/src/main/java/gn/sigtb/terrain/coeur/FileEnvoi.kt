package gn.sigtb.terrain.coeur

/**
 * Accuse du serveur pour un lot de positions (`appareil_envoyer_positions`, contrats 4).
 * `positions` : accuse par position (`acceptee`, `deja_recue`, `refusee` avec motif), quand le
 * serveur le fournit ; sinon la regle de `derniere_sequence_acceptee` s'applique.
 */
data class AccuseLot(
    val lotClientId: String?,
    val acceptees: Int,
    val dejaRecues: Int,
    val rejetees: List<Rejet>,
    val derniereSequenceAcceptee: Long?,
    val recuLe: String?,
    val positions: List<AccusePosition> = emptyList(),
) {
    data class Rejet(val sequence: Long, val code: String)
    data class AccusePosition(val sequence: Long?, val clientId: String?, val statut: String, val motif: String?)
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

    /** Plafond du serveur (`gps_lot_max`, 500 par defaut, migration 20261203090000). */
    const val LOT_MAX_CONTRAT = 500
    const val LOT_MIN = 1

    /**
     * Rien n'est purge sans accuse. Accuse par position : acceptee ou deja recue -> purgee,
     * refusee -> conservee avec son motif, absente -> remise en file. Sans accuse par position :
     * purge jusqu'a `derniere_sequence_acceptee`. Un accuse d'un autre lot ne purge rien.
     */
    fun deciderPurge(sequencesDuLot: List<Long>, lotClientId: String, accuse: AccuseLot): DecisionPurge {
        if (accuse.lotClientId != null && !accuse.lotClientId.equals(lotClientId, ignoreCase = true)) {
            return DecisionPurge(emptyList(), emptyMap(), sequencesDuLot.sorted())
        }
        val supprimer = mutableListOf<Long>()
        val rejeter = mutableMapOf<Long, String>()
        val remettre = mutableListOf<Long>()
        if (accuse.positions.any { it.sequence != null }) {
            val parSequence = accuse.positions.filter { it.sequence != null }.associateBy { it.sequence!! }
            for (s in sequencesDuLot.sorted()) {
                val a = parSequence[s]
                when (a?.statut) {
                    "acceptee", "deja_recue" -> supprimer += s
                    "refusee" -> rejeter[s] = a?.motif ?: "refusee"
                    else -> remettre += s
                }
            }
            return DecisionPurge(supprimer, rejeter, remettre)
        }
        val rejets = accuse.rejetees.associate { it.sequence to it.code }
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

    /** Taille de lot apres un refus « lot trop grand » : moitie, au moins 1. */
    fun reduireLot(actuel: Int): Int = (actuel / 2).coerceAtLeast(LOT_MIN)

    /** Taille effective : celle connue du serveur bornee par le plafond. */
    fun tailleLot(lotMaxServeur: Int?, reduit: Int?): Int {
        val base = (lotMaxServeur ?: LOT_MAX_CONTRAT).coerceIn(LOT_MIN, LOT_MAX_CONTRAT)
        return if (reduit != null) reduit.coerceIn(LOT_MIN, base) else base
    }
}
