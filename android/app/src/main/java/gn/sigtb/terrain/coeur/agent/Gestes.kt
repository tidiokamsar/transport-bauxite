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
    // declarer_evenement_compte et declarer_arret_compte : has_module_view('trips') suffit sur le serveur.
    DECLARER_PROBLEME("probleme", "Declarer un probleme", "declarer_evenement_compte", emptySet(), setOf("trips"), disponible = true),
    ARRET("arret", "Debut ou fin d'arret", "declarer_arret_compte", emptySet(), setOf("trips"), disponible = true),
    RELEVE_COMPTEUR("releve", "Releve compteur", "saisir_releve_compteur", setOf("trips"), disponible = false),
    CONTROLE_DEPART("controle", "Controle avant depart", "enregistrer_controle_depart", setOf("trips"), disponible = false),
    PRISE_POSTE_HSE("hse", "Prise de poste HSE", "enregistrer_prise_poste_hse", setOf("hse"), disponible = false),
    BASE_VIE("base_vie", "Sortie ou retour base vie", "pointer_base_vie", setOf("trips", "planning"), disponible = true),
    DEMANDE_ATELIER("atelier", "Demande a l'atelier", "creer_demande_atelier", emptySet(), setOf("vehicles", "maintenance"), disponible = true),
    ;

    /**
     * Droits lus sur le serveur (null : jamais lus, aucun geste n'est propose). Chaque geste de
     * cette version porte sur un camion choisi dans la liste des engins, lisible seulement avec
     * la lecture de `vehicles` (RLS) : sans elle, le geste serait sans effet, il n'est pas propose.
     */
    fun permis(modulesEcriture: Set<String>?, modulesLecture: Set<String>?): Boolean {
        if (!disponible || modulesEcriture == null) return false
        if (MODULE_ENGINS !in modulesLecture.orEmpty()) return false
        // La lecture est jugee sur les modules lisibles lus (has_module_view) : l'ecriture ne l'implique pas toujours.
        return ecriture.any { it in modulesEcriture } || lecture.any { it in modulesLecture.orEmpty() }
    }

    companion object {
        /** Module dont la lecture donne la liste des engins (politique de `vehicles`). */
        const val MODULE_ENGINS = "vehicles"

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

/**
 * Debut ou fin d'arret (`declarer_arret_compte`, D-231) declare par le compte de l'agent.
 * Debut : un code du catalogue `codes_temps` (actif, saisie chauffeur ou bureau) est exige.
 * Fin : aucun code n'est envoye, le serveur reprend celui de l'arret en cours du camion (un
 * code different serait refuse). Le serveur refuse un second debut tant qu'un arret est
 * ouvert, une fin sans arret ouvert ou anterieure au debut. Aucune position n'est jointe (D-265).
 */
object DeclarationArret {
    val PHASES = listOf("debut" to "Debut d'arret", "fin" to "Fin d'arret")
    const val DESCRIPTION_MAX = 2000
    private const val AVANCE_MAX_MS = 2 * 60_000L

    data class Saisie(val vehicleId: String?, val phase: String?, val code: String?, val survenuLeMs: Long?, val description: String?)

    /** `codesConnus` : codes lus sur le serveur ; un code absent de la liste n'est pas propose. */
    fun erreurs(s: Saisie, maintenantMs: Long, codesConnus: Set<String>): Map<String, String> {
        val e = linkedMapOf<String, String>()
        if (s.vehicleId.isNullOrBlank()) e["vehicle_id"] = "Choisir le camion."
        if (PHASES.none { it.first == s.phase }) e["phase"] = "Choisir debut ou fin d'arret."
        if (s.phase == "debut" && (s.code.isNullOrBlank() || s.code !in codesConnus)) e["code"] = "Choisir le motif de l'arret."
        when {
            s.survenuLeMs == null -> e["survenu_le"] = "Indiquer l'heure."
            s.survenuLeMs > maintenantMs + AVANCE_MAX_MS -> e["survenu_le"] = "L'heure ne peut pas etre dans le futur."
        }
        if ((s.description?.trim()?.length ?: 0) > DESCRIPTION_MAX) e["description"] = "Observation de $DESCRIPTION_MAX caracteres au plus."
        return e
    }

    /** Arguments de `declarer_arret_compte` ; `clientId` (UUID) fixe a la creation de la saisie (idempotence). */
    fun arguments(s: Saisie, clientId: String, codesConnus: Set<String>): JsonObject {
        require(erreurs(s, s.survenuLeMs ?: 0, codesConnus).isEmpty()) { "saisie invalide" }
        val d = s.description?.trim().orEmpty()
        return buildJsonObject {
            put("p_client_id", clientId)
            put("p_vehicle_id", s.vehicleId)
            put("p_capture_le", Instant.ofEpochMilli(s.survenuLeMs!!).toString())
            put("p_phase", s.phase)
            if (s.phase == "debut") put("p_code", s.code)
            if (d.isNotEmpty()) put("p_description", d)
        }
    }

    fun resume(s: Saisie, libelleCode: String?, immatriculation: String?): String {
        val phase = PHASES.firstOrNull { it.first == s.phase }?.second ?: s.phase.orEmpty()
        val tete = if (s.phase == "debut" && libelleCode != null) "$phase : $libelleCode" else phase
        return listOfNotNull(tete, immatriculation).joinToString(" - ")
    }
}

/**
 * Demande a l'atelier (`creer_demande_atelier`, D-240) : memes listes, controles et arguments que
 * la PWA (`src/components/Maintenance/demandesAtelier.ts`). Aucune position n'est jointe (D-265).
 */
object DemandeAtelier {
    val CATEGORIES: List<Pair<String, String>> = listOf(
        "moteur" to "Moteur", "freinage" to "Freinage", "direction" to "Direction", "pneumatique" to "Pneumatique",
        "electrique" to "Electrique", "hydraulique" to "Hydraulique", "carrosserie" to "Carrosserie", "eclairage" to "Eclairage",
        "fuite" to "Fuite", "autre" to "Autre",
    )
    val GRAVITES: List<Pair<String, String>> = listOf("faible" to "Faible", "moyenne" to "Moyenne", "elevee" to "Elevee", "critique" to "Critique")
    const val DESCRIPTION_MIN = 5
    const val DESCRIPTION_MAX = 2000
    private const val AVANCE_MAX_MS = 5 * 60_000L

    data class Saisie(
        val vehicleId: String?, val categorie: String?, val gravite: String?, val description: String?,
        val constateLeMs: Long?, val immobilisant: Boolean,
    )

    fun erreurs(s: Saisie, maintenantMs: Long): Map<String, String> {
        val e = linkedMapOf<String, String>()
        if (s.vehicleId.isNullOrBlank()) e["vehicle_id"] = "Choisir le camion concerne."
        if (CATEGORIES.none { it.first == s.categorie }) e["categorie"] = "Choisir la categorie de la panne."
        if (GRAVITES.none { it.first == s.gravite }) e["gravite"] = "Choisir la gravite."
        val d = s.description?.trim()?.length ?: 0
        if (d < DESCRIPTION_MIN || d > DESCRIPTION_MAX) e["description"] = "Description de $DESCRIPTION_MIN a $DESCRIPTION_MAX caracteres."
        when {
            s.constateLeMs == null -> e["constate_le"] = "Indiquer la date et l'heure du constat."
            s.constateLeMs > maintenantMs + AVANCE_MAX_MS -> e["constate_le"] = "Le constat ne peut pas etre dans le futur."
        }
        return e
    }

    /** Arguments de `creer_demande_atelier` ; `clientId` (texte) fixe a la creation de la saisie. */
    fun arguments(s: Saisie, clientId: String): JsonObject {
        require(erreurs(s, s.constateLeMs ?: 0).isEmpty()) { "saisie invalide" }
        return buildJsonObject {
            put("p_client_id", clientId)
            put("p_vehicle_id", s.vehicleId)
            put("p_categorie", s.categorie)
            put("p_gravite", s.gravite)
            put("p_description", s.description!!.trim())
            put("p_constate_le", Instant.ofEpochMilli(s.constateLeMs!!).toString())
            put("p_immobilisant", s.immobilisant)
        }
    }

    fun resume(s: Saisie, immatriculation: String?): String {
        val c = CATEGORIES.firstOrNull { it.first == s.categorie }?.second ?: s.categorie.orEmpty()
        val g = GRAVITES.firstOrNull { it.first == s.gravite }?.second ?: s.gravite.orEmpty()
        return listOfNotNull("Atelier : $c ($g)", immatriculation).joinToString(" - ")
    }
}

/**
 * Sortie ou retour de base vie (`pointer_base_vie`, R3) pointe par l'agent sur la tablette
 * (`p_source` = tablette). Le serveur retient le poste ouvert et le voyage par l'heure ; il
 * refuse une sortie sans poste ouvert, un engin immobilise ou une sortie deja ouverte.
 */
object PointageBaseVie {
    val TYPES = listOf("sortie" to "Sortie de base vie", "retour" to "Retour a la base vie")
    const val NOTE_MAX = 500

    data class Saisie(val vehicleId: String?, val type: String?, val survenuLeMs: Long?, val note: String?)

    fun erreurs(s: Saisie, maintenantMs: Long): Map<String, String> {
        val e = linkedMapOf<String, String>()
        if (s.vehicleId.isNullOrBlank()) e["vehicle_id"] = "Choisir le camion."
        if (TYPES.none { it.first == s.type }) e["type"] = "Choisir sortie ou retour."
        when {
            s.survenuLeMs == null -> e["survenu_le"] = "Heure du pointage requise."
            s.survenuLeMs > maintenantMs + 5 * 60_000L -> e["survenu_le"] = "L'heure ne peut pas etre dans le futur."
        }
        if ((s.note?.trim()?.length ?: 0) > NOTE_MAX) e["note"] = "Note de $NOTE_MAX caracteres au plus."
        return e
    }

    fun arguments(s: Saisie): JsonObject {
        require(erreurs(s, s.survenuLeMs ?: 0).isEmpty()) { "saisie invalide" }
        val instant = Instant.ofEpochMilli(s.survenuLeMs!!).toString()
        val note = s.note?.trim().orEmpty()
        return buildJsonObject {
            put("p_vehicle", s.vehicleId)
            put("p_type", s.type)
            put("p_survenu_le", instant)
            if (note.isNotEmpty()) put("p_note", note)
            put("p_appareil_le", instant)
            put("p_source", "tablette")
        }
    }

    fun resume(s: Saisie, immatriculation: String?): String =
        listOfNotNull(TYPES.firstOrNull { it.first == s.type }?.second ?: s.type, immatriculation).joinToString(" - ")
}
