package gn.sigtb.terrain.coeur

/**
 * Etat de service tel que renvoye par le serveur (configuration de l'appareil).
 * Tout champ absent est traite comme « non » : la collecte est fermee par defaut (D-151).
 */
data class EtatService(
    val etatAppareil: String?,
    val vehicleId: String?,
    val enService: Boolean?,
    val noteInformationSignee: Boolean?,
    /** Fin prevue du shift, si le serveur la donne (ms epoch). */
    val finPrevueMs: Long?,
    /** Heure locale de reception de cette configuration (ms epoch). */
    val recueMs: Long,
    /** `collecte_autorisee` de l'objet service : un service est ouvert sur cette tablette (D-157). */
    val collecteAutorisee: Boolean? = null,
)

sealed class DecisionCollecte {
    data object Autorisee : DecisionCollecte()
    data class Bloquee(val motif: String) : DecisionCollecte()
}

/**
 * Politique D-151 : la collecte ne demarre que si la tablette est enregistree, active,
 * associee a un camion en service (shift ouvert) et que la note d'information du chauffeur
 * est signee. Hors service, pas de collecte.
 *
 * Hors ligne, la derniere configuration recue reste valable au plus `validiteHorsLigneMs`
 * (et jamais au-dela de la fin prevue du shift) : une coupure reseau en cours de shift ne
 * doit pas interrompre la collecte, mais une configuration perimee ne l'autorise pas.
 */
object PolitiqueCollecte {

    const val VALIDITE_HORS_LIGNE_DEFAUT_MS: Long = 12 * 3_600_000L

    fun decider(
        enregistree: Boolean,
        revoquee: Boolean,
        versionRefusee: Boolean,
        permissionLocalisation: Boolean,
        service: EtatService?,
        maintenantMs: Long,
        validiteHorsLigneMs: Long = VALIDITE_HORS_LIGNE_DEFAUT_MS,
    ): DecisionCollecte {
        if (!enregistree) return DecisionCollecte.Bloquee("Tablette non enregistree")
        if (revoquee) return DecisionCollecte.Bloquee("Jeton refuse (tablette revoquee, suspendue, remplacee ou jeton expire)")
        if (versionRefusee) return DecisionCollecte.Bloquee("Mise a jour de l'application requise")
        if (!permissionLocalisation) return DecisionCollecte.Bloquee("Permission de localisation absente")
        if (service == null) return DecisionCollecte.Bloquee("Configuration du serveur jamais recue")
        if (maintenantMs - service.recueMs > validiteHorsLigneMs) {
            return DecisionCollecte.Bloquee("Configuration du serveur trop ancienne (hors ligne)")
        }
        when (service.etatAppareil) {
            "actif" -> Unit
            "en_attente" -> return DecisionCollecte.Bloquee("Tablette en attente de validation")
            "suspendu" -> return DecisionCollecte.Bloquee("Tablette suspendue")
            "revoque" -> return DecisionCollecte.Bloquee("Tablette revoquee par l'administrateur")
            "remplace" -> return DecisionCollecte.Bloquee("Tablette remplacee")
            else -> return DecisionCollecte.Bloquee("Etat de la tablette inconnu")
        }
        if (service.vehicleId.isNullOrBlank()) return DecisionCollecte.Bloquee("Tablette associee a aucun camion")
        if (service.enService != true) return DecisionCollecte.Bloquee("Camion hors service (aucun shift ouvert)")
        if (service.finPrevueMs != null && maintenantMs > service.finPrevueMs) {
            return DecisionCollecte.Bloquee("Fin de shift prevue depassee")
        }
        if (service.collecteAutorisee != true) return DecisionCollecte.Bloquee("Aucun service chauffeur ouvert sur la tablette")
        if (service.noteInformationSignee != true) {
            return DecisionCollecte.Bloquee("Note d'information du chauffeur non signee")
        }
        return DecisionCollecte.Autorisee
    }
}
