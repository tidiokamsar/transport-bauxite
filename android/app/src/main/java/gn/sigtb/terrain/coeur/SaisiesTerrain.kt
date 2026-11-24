package gn.sigtb.terrain.coeur

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.put
import java.math.BigDecimal

/**
 * Saisies structurees de la tablette (D-221, migration 20261222090000_android_terrain) : ticket
 * de pesee, releve de compteur, carburant recu, debut et fin d'immobilisation. Chacune devient
 * cote serveur un evenement a qualifier par une personne (aucune piece metier creee par la
 * tablette). Les regles de validation reprennent celles du serveur pour prevenir l'agent avant
 * l'envoi ; le serveur reste seul juge (une saisie refusee se corrige par une nouvelle saisie liee,
 * D-210). Aucune valeur n'est completee ni calculee : seules les valeurs saisies partent.
 */
enum class TypeSaisie(
    val code: String,
    val libelle: String,
    val fonction: String,
    /** Champs du formulaire (cles locales), dans l'ordre d'affichage. */
    val champs: List<String>,
    val phase: String? = null,
) {
    TICKET_PESEE("ticket_pesee", "Ticket de pesee", "appareil_declarer_ticket_pesee",
        listOf(Champs.NUMERO_TICKET, Champs.UNITE_POIDS, Champs.POIDS_NET, Champs.POIDS_BRUT, Champs.TARE, Champs.VOYAGE)),
    RELEVE_COMPTEUR("releve_compteur", "Releve de compteur", "appareil_declarer_releve_compteur",
        listOf(Champs.UNITE, Champs.VALEUR, Champs.MOMENT)),
    CARBURANT("reception_carburant", "Carburant recu", "appareil_declarer_reception_carburant",
        listOf(Champs.LITRES, Champs.NUMERO_BON, Champs.COMPTEUR, Champs.UNITE_COMPTEUR)),
    IMMOBILISATION_DEBUT("immobilisation_debut", "Debut d'immobilisation", "appareil_declarer_immobilisation",
        listOf(Champs.CAUSE), phase = "debut"),
    IMMOBILISATION_FIN("immobilisation_fin", "Fin d'immobilisation (remise en service)", "appareil_declarer_immobilisation",
        emptyList(), phase = "fin");

    companion object {
        fun depuisCode(code: String): TypeSaisie? = entries.firstOrNull { it.code == code }
    }
}

/** Cles des champs saisis (valeurs brutes conservees telles que tapees, pour la correction). */
object Champs {
    const val NUMERO_TICKET = "numero_ticket"
    const val UNITE_POIDS = "unite_poids"
    const val POIDS_NET = "poids_net"
    const val POIDS_BRUT = "poids_brut"
    const val TARE = "tare"
    const val VOYAGE = "trip_id"
    const val UNITE = "unite"
    const val VALEUR = "valeur"
    const val MOMENT = "moment"
    const val LITRES = "litres"
    const val NUMERO_BON = "numero_bon"
    const val COMPTEUR = "compteur"
    const val UNITE_COMPTEUR = "unite_compteur"
    const val CAUSE = "cause"

    /** Champs numeriques (clavier numerique, virgule acceptee). */
    val NUMERIQUES = setOf(POIDS_NET, POIDS_BRUT, TARE, VALEUR, LITRES, COMPTEUR)

    fun libelle(cle: String): String = when (cle) {
        NUMERO_TICKET -> "Numero du ticket"
        UNITE_POIDS -> "Unite des poids (celle du ticket)"
        POIDS_NET -> "Poids net"
        POIDS_BRUT -> "Poids brut"
        TARE -> "Tare"
        VOYAGE -> "Voyage"
        UNITE -> "Compteur"
        VALEUR -> "Valeur lue au compteur"
        MOMENT -> "Moment du releve"
        LITRES -> "Litres recus"
        NUMERO_BON -> "Numero du bon (facultatif)"
        COMPTEUR -> "Compteur au plein (facultatif)"
        UNITE_COMPTEUR -> "Unite du compteur"
        CAUSE -> "Cause"
        else -> cle
    }
}

/** Contexte fixe par la tablette a l'enregistrement (jamais estime). */
data class ContexteSaisie(
    val latitude: Double? = null,
    val longitude: Double? = null,
    val positionCaptureLe: String? = null,
    val tripId: String? = null,
    val driverId: String? = null,
)

object SaisiesTerrain {

    private val json = Json { ignoreUnknownKeys = true }
    private val REFERENCE = Regex("^[^\\p{Cntrl}]{1,50}$")

    /**
     * Nombre saisi : chiffres, une virgule ou un point decimal, espaces de milliers toleres.
     * Null si vide ou illisible (jamais remplace par zero).
     */
    fun nombre(brut: String?): BigDecimal? {
        val s = brut?.replace(' ', ' ')?.replace(" ", "")?.replace(',', '.')?.trim().orEmpty()
        if (s.isEmpty() || !Regex("^[0-9]+(\\.[0-9]+)?$").matches(s)) return null
        return s.toBigDecimal()
    }

    private fun texte(champs: Map<String, String>, cle: String): String? = champs[cle]?.trim()?.takeIf { it.isNotEmpty() }

    /** Erreurs par champ (cle vide = erreur d'ensemble) ; vide si la saisie peut partir. */
    fun valider(type: TypeSaisie, champs: Map<String, String>): Map<String, String> {
        val e = linkedMapOf<String, String>()
        fun numerique(cle: String, strictPositif: Boolean, requis: Boolean): BigDecimal? {
            val brut = texte(champs, cle)
            if (brut == null) {
                if (requis) e[cle] = "Obligatoire"
                return null
            }
            val n = nombre(brut)
            when {
                n == null -> e[cle] = "Nombre attendu (exemple : 38,5)"
                strictPositif && n.signum() <= 0 -> e[cle] = "Doit etre superieur a zero"
            }
            return n
        }
        when (type) {
            TypeSaisie.TICKET_PESEE -> {
                val numero = texte(champs, Champs.NUMERO_TICKET)
                if (numero == null) e[Champs.NUMERO_TICKET] = "Obligatoire"
                else if (!REFERENCE.matches(numero)) e[Champs.NUMERO_TICKET] = "50 caracteres au plus"
                if (texte(champs, Champs.UNITE_POIDS) !in setOf("kg", "t")) e[Champs.UNITE_POIDS] = "Choisir t ou kg"
                val net = numerique(Champs.POIDS_NET, strictPositif = true, requis = false)
                val brut = numerique(Champs.POIDS_BRUT, strictPositif = true, requis = false)
                val tare = numerique(Champs.TARE, strictPositif = true, requis = false)
                val brutSaisi = texte(champs, Champs.POIDS_BRUT) != null
                val tareSaisie = texte(champs, Champs.TARE) != null
                when {
                    brutSaisi != tareSaisie -> e[if (brutSaisi) Champs.TARE else Champs.POIDS_BRUT] = "Brut et tare se saisissent ensemble"
                    texte(champs, Champs.POIDS_NET) == null && !brutSaisi -> e[""] = "Saisir le poids net, ou le brut et la tare"
                    brut != null && tare != null && tare >= brut -> e[Champs.TARE] = "La tare doit etre inferieure au brut"
                    net != null && brut != null && tare != null && net.compareTo(brut - tare) != 0 ->
                        e[Champs.POIDS_NET] = "Net different de brut moins tare (${(brut - tare).toPlainString()}) : verifier le ticket"
                }
            }
            TypeSaisie.RELEVE_COMPTEUR -> {
                if (texte(champs, Champs.UNITE) !in setOf("km", "heure")) e[Champs.UNITE] = "Choisir km ou heures"
                if (texte(champs, Champs.MOMENT) == null) e[Champs.MOMENT] = "Choisir le moment"
                numerique(Champs.VALEUR, strictPositif = false, requis = true)
            }
            TypeSaisie.CARBURANT -> {
                numerique(Champs.LITRES, strictPositif = true, requis = true)
                texte(champs, Champs.NUMERO_BON)?.let { if (!REFERENCE.matches(it)) e[Champs.NUMERO_BON] = "50 caracteres au plus" }
                numerique(Champs.COMPTEUR, strictPositif = false, requis = false)
                val compteur = texte(champs, Champs.COMPTEUR) != null
                val unite = texte(champs, Champs.UNITE_COMPTEUR)
                if (compteur && unite !in setOf("km", "heure")) e[Champs.UNITE_COMPTEUR] = "Choisir km ou heures pour le compteur"
                if (!compteur && unite != null) e[Champs.COMPTEUR] = "Saisir le compteur ou retirer son unite"
            }
            TypeSaisie.IMMOBILISATION_DEBUT -> if (texte(champs, Champs.CAUSE) == null) e[Champs.CAUSE] = "Choisir la cause"
            TypeSaisie.IMMOBILISATION_FIN -> Unit
        }
        return e
    }

    /**
     * Parametres de la fonction serveur pour la porte `appareil_synchroniser` (cle `k` -> `p_k`).
     * Seules les cles de la signature deployee, jamais une valeur absente.
     */
    fun parametres(
        type: TypeSaisie,
        champs: Map<String, String>,
        clientId: String,
        captureLe: String,
        observation: String?,
        contexte: ContexteSaisie,
    ): String = buildJsonObject {
        put("client_id", clientId)
        put("capture_le", captureLe)
        fun mettreNombre(cle: String) { nombre(texte(champs, cle))?.let { put(cle, JsonPrimitive(it)) } }
        fun mettreTexte(cle: String) { texte(champs, cle)?.let { put(cle, it) } }
        when (type) {
            TypeSaisie.TICKET_PESEE -> {
                mettreTexte(Champs.NUMERO_TICKET); mettreTexte(Champs.UNITE_POIDS)
                mettreNombre(Champs.POIDS_NET); mettreNombre(Champs.POIDS_BRUT); mettreNombre(Champs.TARE)
            }
            TypeSaisie.RELEVE_COMPTEUR -> { mettreTexte(Champs.UNITE); mettreNombre(Champs.VALEUR); mettreTexte(Champs.MOMENT) }
            TypeSaisie.CARBURANT -> {
                mettreNombre(Champs.LITRES); mettreTexte(Champs.NUMERO_BON); mettreNombre(Champs.COMPTEUR)
                if (texte(champs, Champs.COMPTEUR) != null) mettreTexte(Champs.UNITE_COMPTEUR)
            }
            TypeSaisie.IMMOBILISATION_DEBUT, TypeSaisie.IMMOBILISATION_FIN -> {
                put("phase", type.phase!!)
                if (type == TypeSaisie.IMMOBILISATION_DEBUT) mettreTexte(Champs.CAUSE)
            }
        }
        observation?.trim()?.takeIf { it.isNotEmpty() }?.let { put("description", it) }
        if (contexte.latitude != null && contexte.longitude != null && contexte.positionCaptureLe != null) {
            put("latitude", contexte.latitude)
            put("longitude", contexte.longitude)
            put("position_capture_le", contexte.positionCaptureLe)
        }
        voyage(type, champs, contexte)?.let { put("trip_id", it) }
        contexte.driverId?.let { put("driver_id", it) }
    }.toString()

    /** Choix « sans voyage » du ticket : aucun voyage n'est envoye, meme si un voyage est en cours. */
    const val SANS_VOYAGE = "aucun"

    /**
     * Voyage envoye : l'immobilisation n'en a pas (signature serveur) ; le ticket prend le voyage
     * choisi, sinon celui du service ; les autres saisies, celui du service. Jamais devine.
     */
    fun voyage(type: TypeSaisie, champs: Map<String, String>, contexte: ContexteSaisie): String? = when (type) {
        TypeSaisie.IMMOBILISATION_DEBUT, TypeSaisie.IMMOBILISATION_FIN -> null
        TypeSaisie.TICKET_PESEE -> when (val choisi = texte(champs, Champs.VOYAGE)) {
            null -> contexte.tripId
            SANS_VOYAGE -> null
            else -> choisi
        }
        else -> contexte.tripId
    }

    /** Valeurs saisies serialisees pour la file locale (reprises telles quelles a la correction). */
    fun encoderChamps(champs: Map<String, String>): String =
        JsonObject(champs.filterValues { it.isNotBlank() }.mapValues { JsonPrimitive(it.value.trim()) }).toString()

    fun decoderChamps(brut: String?): Map<String, String> {
        if (brut.isNullOrBlank()) return emptyMap()
        return try {
            json.parseToJsonElement(brut).jsonObject.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.contentOrNull?.let { k to it } }.toMap()
        } catch (e: Exception) {
            emptyMap()
        }
    }

    /** Resume lisible des valeurs saisies (liste des saisies). */
    fun resume(type: TypeSaisie, champs: Map<String, String>): String = when (type) {
        TypeSaisie.TICKET_PESEE -> buildString {
            append("Ticket ").append(champs[Champs.NUMERO_TICKET] ?: "?")
            val u = champs[Champs.UNITE_POIDS].orEmpty()
            champs[Champs.POIDS_NET]?.let { append(", net ").append(it).append(' ').append(u) }
            champs[Champs.POIDS_BRUT]?.let { append(", brut ").append(it).append(' ').append(u) }
            champs[Champs.TARE]?.let { append(", tare ").append(it).append(' ').append(u) }
        }
        TypeSaisie.RELEVE_COMPTEUR -> "${champs[Champs.VALEUR] ?: "?"} ${if (champs[Champs.UNITE] == "heure") "h" else "km"}"
        TypeSaisie.CARBURANT -> buildString {
            append(champs[Champs.LITRES] ?: "?").append(" L")
            champs[Champs.NUMERO_BON]?.let { append(", bon ").append(it) }
        }
        TypeSaisie.IMMOBILISATION_DEBUT -> "Cause : ${champs[Champs.CAUSE] ?: "?"}"
        TypeSaisie.IMMOBILISATION_FIN -> "Remise en service"
    }
}
