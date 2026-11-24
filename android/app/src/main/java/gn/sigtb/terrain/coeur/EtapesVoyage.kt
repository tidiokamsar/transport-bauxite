package gn.sigtb.terrain.coeur

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put

/**
 * Etapes de la rotation declarees par le chauffeur (D-213, migration
 * 20261226090000_etapes_voyage_tablette). Une declaration est un evenement a confirmer par le
 * pointeur ou le chef d'exploitation : la tablette ne fait jamais avancer le voyage. Le serveur
 * derive camion, chauffeur et voyage, et refuse une etape qui n'est pas permise depuis l'etat
 * effectif du voyage (etat confirme, ou derniere etape encore en attente). Les pesees et les
 * exceptions (annulation, interruption) restent au bureau.
 */
enum class EtapeVoyage(val code: String, val bouton: String, val libelleEtat: String) {
    AT_LOADING("AT_LOADING", "Je suis arrive au chargement", "Arrive au chargement"),
    LOADING("LOADING", "Le chargement commence", "En chargement"),
    LOADED("LOADED", "Je suis charge", "Charge"),
    IN_TRANSIT("IN_TRANSIT", "Je pars vers la destination", "En route"),
    AT_DESTINATION("AT_DESTINATION", "Je suis arrive a destination", "Arrive a destination"),
    UNLOADING("UNLOADING", "Le dechargement commence", "En dechargement"),
    DELIVERED("DELIVERED", "J'ai decharge : livraison terminee", "Livre");

    companion object {
        fun depuisCode(code: String?): EtapeVoyage? = entries.firstOrNull { it.code == code }
    }
}

/** Etape declaree, encore a confirmer par le bureau (objet service, `etapes_en_attente`). */
@Serializable
data class EtapeEnAttente(val evenementId: String? = null, val etape: String, val captureLeMs: Long? = null)

/** Derniere etape rejetee par le bureau depuis la derniere etape du voyage (`derniere_etape_rejetee`). */
@Serializable
data class EtapeRejetee(val etape: String? = null, val motif: String? = null, val rejeteeLeMs: Long? = null)

/** Declaration d'etape de la file locale, reduite a ce qui compte pour le calcul. */
data class EtapeLocale(
    val clientId: String,
    val etape: String,
    val tripId: String?,
    val captureLeMs: Long,
    val statut: String,
    /** Evenement cree par le serveur (accuse de la porte), si recu. */
    val objetServeurId: String?,
    /** Heure locale du dernier accuse ou essai d'envoi. */
    val envoyeeLeMs: Long?,
)

/** Ce que l'accueil du chauffeur affiche pour le voyage engage. */
data class SituationEtapes(
    val tripId: String?,
    /** Etat confirme par le serveur (derniere lecture de l'objet service). */
    val etatConfirme: String?,
    /** Etat a partir duquel la prochaine etape se declare (confirme ou derniere etape en attente). */
    val etatEffectif: String?,
    /** Etapes declarees non encore confirmees (serveur et file locale), dans l'ordre de capture. */
    val enAttente: List<String>,
    /** Prochaine etape proposee ; null si aucune (pas de voyage, pesee ou fin de rotation). */
    val suivante: EtapeVoyage?,
    val rejet: EtapeRejetee?,
)

object EtapesVoyage {

    const val TYPE = "etape_voyage"
    const val FONCTION = "appareil_declarer_etape_voyage"
    const val LIBELLE = "Etape du voyage"

    private val json = Json { ignoreUnknownKeys = true }

    /**
     * Etape proposee depuis un etat du voyage : miroir des transitions du serveur
     * (`transition_voyage_autorisee`) restreint aux etapes declarables par la tablette. Depuis
     * l'etat charge, le depart (la pesee au depart reste au bureau) ; depuis le dechargement, la
     * livraison. Aucune etape pour un voyage hors du cycle d'execution.
     */
    fun suivante(etat: String?): EtapeVoyage? = when (etat) {
        "ASSIGNED" -> EtapeVoyage.AT_LOADING
        "AT_LOADING" -> EtapeVoyage.LOADING
        "LOADING" -> EtapeVoyage.LOADED
        "LOADED", "WEIGHED_OUT" -> EtapeVoyage.IN_TRANSIT
        "IN_TRANSIT" -> EtapeVoyage.AT_DESTINATION
        "AT_DESTINATION" -> EtapeVoyage.UNLOADING
        "UNLOADING", "WEIGHED_IN" -> EtapeVoyage.DELIVERED
        else -> null
    }

    /** Libelle lisible d'un etat du voyage pour le chauffeur. */
    fun libelleEtat(etat: String?): String = when (etat) {
        null -> "inconnu"
        "ASSIGNED" -> "Affecte, pas encore parti"
        "WEIGHED_OUT" -> "Pese au depart"
        "WEIGHED_IN" -> "Pese a l'arrivee"
        else -> EtapeVoyage.depuisCode(etat)?.libelleEtat ?: etat
    }

    /** Statuts locaux qui ne comptent plus : refusee, a arbitrer ou corrigee. */
    private val ECARTES = setOf(StatutDeclaration.ERREUR_DEFINITIVE, StatutDeclaration.A_ARBITRER, StatutDeclaration.REMPLACEE)

    /**
     * Situation du voyage engage. Les declarations locales comptent tant que la derniere lecture
     * de l'objet service ne peut pas les contenir (non envoyees, ou envoyees apres cette lecture) ;
     * celles deja connues du serveur viennent de `etapes_en_attente` (doublons retires par
     * l'identifiant de l'evenement). Rien n'est suppose confirme sans le serveur.
     */
    fun situation(
        tripId: String?,
        etatConfirme: String?,
        enAttenteServeur: List<EtapeEnAttente>,
        locales: List<EtapeLocale>,
        serviceRecuMs: Long?,
        rejet: EtapeRejetee? = null,
    ): SituationEtapes {
        if (tripId == null) return SituationEtapes(null, null, null, emptyList(), null, null)
        val connusServeur = enAttenteServeur.mapNotNull { it.evenementId }.toSet()
        val localesUtiles = locales.filter { l ->
            l.tripId == tripId && l.statut !in ECARTES && l.objetServeurId !in connusServeur &&
                (l.statut == StatutDeclaration.EN_ATTENTE || serviceRecuMs == null ||
                    maxOf(l.captureLeMs, l.envoyeeLeMs ?: 0L) >= serviceRecuMs)
        }
        val fusion = enAttenteServeur.map { (it.captureLeMs ?: Long.MIN_VALUE) to it.etape } +
            localesUtiles.map { it.captureLeMs to it.etape }
        val ordonnees = fusion.sortedBy { it.first }.map { it.second }
        val effectif = ordonnees.lastOrNull() ?: etatConfirme
        // Un rejet n'est rappele que s'il n'a pas deja ete suivi d'une nouvelle declaration.
        val rejetAffiche = rejet?.takeIf { r -> ordonnees.isEmpty() && (r.motif != null || r.etape != null) }
        return SituationEtapes(tripId, etatConfirme, effectif, ordonnees, suivante(effectif), rejetAffiche)
    }

    /** Valeurs conservees dans la file locale (reprises a l'envoi). */
    fun encoderValeurs(etape: EtapeVoyage, etatDepuis: String?): String = buildJsonObject {
        put("etape", etape.code)
        etatDepuis?.let { put("etat_depuis", it) }
    }.toString()

    fun etapeDe(valeurs: String?): String? {
        if (valeurs.isNullOrBlank()) return null
        return try {
            ((json.parseToJsonElement(valeurs) as? JsonObject)?.get("etape") as? JsonPrimitive)?.contentOrNull
        } catch (e: Exception) {
            null
        }
    }

    /**
     * Parametres de `appareil_declarer_etape_voyage` pour la porte `appareil_synchroniser`
     * (cle `k` -> `p_k`). Le voyage envoye n'est qu'un controle : le serveur refuse si le voyage
     * engage du camion a change. Position seulement avec son heure, jamais estimee.
     */
    fun parametres(etape: String, clientId: String, captureLe: String, observation: String?, contexte: ContexteSaisie): String =
        buildJsonObject {
            put("client_id", clientId)
            put("capture_le", captureLe)
            put("etape", etape)
            observation?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
            if (contexte.latitude != null && contexte.longitude != null && contexte.positionCaptureLe != null) {
                put("latitude", contexte.latitude)
                put("longitude", contexte.longitude)
                put("position_capture_le", contexte.positionCaptureLe)
            }
            contexte.tripId?.let { put("trip_id", it) }
            contexte.driverId?.let { put("driver_id", it) }
        }.toString()

    /** Libelle d'une ligne de la file (Mes saisies). */
    fun resume(valeurs: String?): String = EtapeVoyage.depuisCode(etapeDe(valeurs))?.let { "${it.libelleEtat} (a confirmer par le pointeur)" }
        ?: "Etape inconnue"
}
