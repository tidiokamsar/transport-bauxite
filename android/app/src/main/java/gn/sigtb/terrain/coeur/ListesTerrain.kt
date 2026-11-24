package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable

/** Valeur d'une liste de choix lue du serveur. */
@Serializable
data class Choix(val code: String, val libelle: String)

/** Voyage recent du camion associe, propose au ticket de pesee. */
@Serializable
data class VoyageChoix(val id: String, val reference: String, val etat: String? = null, val datePrevue: String? = null)

/**
 * Listes de choix de la tablette (`appareil_listes_terrain`, D-221), copiees localement avec
 * l'heure du serveur et l'heure de reception : hors connexion, la copie est affichee avec sa
 * date, jamais comme actuelle (CDC 15). Aucune liste n'est inventee : sans copie, le formulaire
 * qui en depend demande une connexion.
 */
@Serializable
data class ListesTerrain(
    val serveurLeMs: Long?,
    val recueLeMs: Long,
    val immatriculation: String? = null,
    val causesImmobilisation: List<Choix> = emptyList(),
    val unitesCompteur: List<Choix> = emptyList(),
    val momentsReleve: List<Choix> = emptyList(),
    val unitesPoids: List<Choix> = emptyList(),
    val voyages: List<VoyageChoix> = emptyList(),
    /** Type du camion associe (`vehicles.vehicle_type`, D-217). */
    val vehiculeType: String? = null,
    /** Points du controle avant depart applicables au camion (D-217) ; null : serveur anterieur. */
    val pointsControleDepart: List<PointControle>? = null,
    val controleDepartExige: Boolean = false,
    /** Defauts ouverts du camion (D-232) ; null : serveur anterieur. */
    val defautsOuverts: List<DefautOuvert>? = null,
    /** Derniere releve de passation (D-232) ; `derniereReleveFournie` distingue « aucune » d'un serveur anterieur. */
    val derniereReleve: ReleveServeur? = null,
    val derniereReleveFournie: Boolean = false,
    val niveauxCarburant: List<Choix> = emptyList(),
    /** Messages courts du catalogue (D-234) ; null : serveur anterieur. */
    val messagesCourts: List<Choix>? = null,
    /** Plan d'essieux du camion (D-234) ; null : serveur anterieur. */
    val positionsPneus: PositionsPneus? = null,
) {
    /** Liste necessaire au champ, ou null si le champ n'est pas une liste. */
    fun pour(champ: String): List<Choix>? = when (champ) {
        Champs.CAUSE -> causesImmobilisation
        Champs.UNITE, Champs.UNITE_COMPTEUR -> unitesCompteur
        Champs.MOMENT -> momentsReleve
        Champs.UNITE_POIDS -> unitesPoids
        Champs.VOYAGE -> voyages.map { Choix(it.id, it.reference + (it.etat?.let { e -> " ($e)" } ?: "")) } +
            Choix(SaisiesTerrain.SANS_VOYAGE, "Sans voyage")
        else -> null
    }

    companion object {
        /** Champs remplis par un choix dans une liste du serveur. */
        val CHAMPS_LISTE = setOf(Champs.CAUSE, Champs.UNITE, Champs.UNITE_COMPTEUR, Champs.MOMENT, Champs.UNITE_POIDS, Champs.VOYAGE)

        /** Listes sans lesquelles la saisie ne peut pas etre faite (le voyage et l'unite du compteur au plein sont facultatifs). */
        private val FACULTATIVES = setOf(Champs.VOYAGE, Champs.UNITE_COMPTEUR)

        /**
         * Listes requises absentes pour un type de saisie : le formulaire reste bloque tant
         * qu'elles ne sont pas recues (aucune liste inventee sur la tablette).
         */
        fun manquantes(listes: ListesTerrain?, type: TypeSaisie): List<String> = type.champs.filter { c ->
            c in CHAMPS_LISTE && c !in FACULTATIVES && (listes == null || listes.pour(c).isNullOrEmpty())
        }
    }
}
