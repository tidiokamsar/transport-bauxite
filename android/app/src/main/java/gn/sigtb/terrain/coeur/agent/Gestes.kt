package gn.sigtb.terrain.coeur.agent

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant

/**
 * Gestes de l'application des agents (R6, D-283) : fonction serveur appelee par la porte
 * `synchroniser_saisies_mobile` (liste blanche du mode compte) et droits qui conditionnent
 * l'affichage. Le serveur reste seul juge : un geste affiche peut etre refuse (licence,
 * perimetre du site, regle metier), le refus est alors rendu a l'agent.
 *
 * `disponible` : le formulaire du geste existe dans cette version. Un geste sans formulaire
 * n'est jamais affiche (aucune action sans effet).
 */
enum class Geste(
    val code: String,
    val libelle: String,
    val fonction: String,
    /** Un de ces modules en ecriture suffit (has_module_write). */
    val ecriture: Set<String>,
    /** Ou un de ces modules en lecture (has_module_view), pour les fonctions qui ne demandent que la lecture. */
    val lecture: Set<String> = emptySet(),
    val disponible: Boolean,
) {
    DECLARER_PROBLEME("probleme", "Declarer un probleme", "declarer_evenement_compte", setOf("trips"), disponible = true),
    ARRET("arret", "Debut ou fin d'arret", "declarer_arret_compte", setOf("trips"), disponible = false),
    RELEVE_COMPTEUR("releve", "Releve compteur", "saisir_releve_compteur", setOf("trips"), disponible = false),
    CONTROLE_DEPART("controle", "Controle avant depart", "enregistrer_controle_depart", setOf("trips"), disponible = false),
    PRISE_POSTE_HSE("hse", "Prise de poste HSE", "enregistrer_prise_poste_hse", setOf("hse"), disponible = false),
    BASE_VIE("base_vie", "Sortie ou retour base vie", "pointer_base_vie", setOf("trips", "planning"), disponible = false),
    DEMANDE_ATELIER("atelier", "Demande a l'atelier", "creer_demande_atelier", emptySet(), setOf("vehicles", "maintenance"), disponible = false),
    ;

    /** Droits lus sur le serveur (null : jamais lus, aucun geste n'est propose). */
    fun permis(modulesEcriture: Set<String>?, modulesLecture: Set<String>?): Boolean {
        if (!disponible || modulesEcriture == null) return false
        return ecriture.any { it in modulesEcriture } || lecture.any { it in modulesLecture.orEmpty() || it in modulesEcriture }
    }

    companion object {
        fun depuisCode(code: String?): Geste? = entries.firstOrNull { it.code == code }
        fun permis(modulesEcriture: Set<String>?, modulesLecture: Set<String>?): List<Geste> =
            entries.filter { it.permis(modulesEcriture, modulesLecture) }
    }
}

data class TypeProbleme(val code: String, val libelle: String, val groupe: String)

/**
 * Declarer un probleme (`declarer_evenement_compte`, D-216) : memes types, controles et
 * arguments que la PWA (`src/components/Evenements/declarations.ts`).
 */
object DeclarationProbleme {
    /** Copie des types `declaration_libre` (migration 20261228150000), comme TYPES_DECLARABLES de la PWA. */
    val TYPES: List<TypeProbleme> = listOf(
        TypeProbleme("panne", "Panne mecanique", "Technique"),
        TypeProbleme("probleme_freinage", "Probleme de freinage", "Technique"),
        TypeProbleme("probleme_direction", "Probleme de direction", "Technique"),
        TypeProbleme("probleme_pneumatique", "Probleme de pneumatique", "Technique"),
        TypeProbleme("probleme_electrique", "Probleme electrique", "Technique"),
        TypeProbleme("probleme_moteur", "Probleme moteur", "Technique"),
        TypeProbleme("fuite", "Fuite (huile, carburant, liquide)", "Technique"),
        TypeProbleme("immobilisation_signalee", "Immobilisation signalee", "Technique"),
        TypeProbleme("accident", "Accident", "Securite"),
        TypeProbleme("anomalie_securite", "Anomalie de securite", "Securite"),
        TypeProbleme("probleme_chargement", "Probleme de chargement", "Exploitation"),
        TypeProbleme("anomalie", "Autre anomalie", "Exploitation"),
        TypeProbleme("observation", "Observation", "Exploitation"),
    )

    /** Types pour lesquels le serveur exige une description. */
    val DESCRIPTION_REQUISE = setOf("anomalie", "observation")
    const val DESCRIPTION_MAX = 2000
    private const val AVANCE_MAX_MS = 2 * 60_000L

    data class Saisie(val type: String?, val vehicleId: String?, val survenuLeMs: Long?, val description: String?)

    fun erreurs(s: Saisie, maintenantMs: Long): Map<String, String> {
        val e = linkedMapOf<String, String>()
        if (TYPES.none { it.code == s.type }) e["type"] = "Choisir le type de probleme."
        if (s.vehicleId.isNullOrBlank()) e["vehicle_id"] = "Choisir le camion concerne."
        when {
            s.survenuLeMs == null -> e["survenu_le"] = "Indiquer la date et l'heure du probleme."
            s.survenuLeMs > maintenantMs + AVANCE_MAX_MS -> e["survenu_le"] = "La date et l'heure ne peuvent pas etre dans le futur."
        }
        val d = s.description?.trim().orEmpty()
        if (s.type in DESCRIPTION_REQUISE && d.isEmpty()) e["description"] = "Decrire le probleme (obligatoire pour ce type)."
        if (d.length > DESCRIPTION_MAX) e["description"] = "Description de $DESCRIPTION_MAX caracteres au plus."
        return e
    }

    /** Arguments de `declarer_evenement_compte` ; `idEvenement` fixe a la creation de la saisie (idempotence). */
    fun arguments(s: Saisie, idEvenement: String): JsonObject {
        require(erreurs(s, s.survenuLeMs ?: 0).isEmpty()) { "saisie invalide" }
        val d = s.description?.trim().orEmpty()
        return buildJsonObject {
            put("p_client_id", idEvenement)
            put("p_type", s.type)
            put("p_vehicle_id", s.vehicleId)
            put("p_capture_le", Instant.ofEpochMilli(s.survenuLeMs!!).toString())
            if (d.isNotEmpty()) put("p_description", d)
        }
    }

    fun resume(s: Saisie, immatriculation: String?): String {
        val type = TYPES.firstOrNull { it.code == s.type }?.libelle ?: s.type.orEmpty()
        return listOfNotNull(type, immatriculation).joinToString(" - ")
    }
}
