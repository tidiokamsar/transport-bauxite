package gn.sigtb.terrain.coeur

/**
 * Mesure brute fournie par le systeme de localisation, telle quelle (aucune interpolation,
 * aucune correction). `captureMs` est l'heure de la mesure donnee par Android
 * (`Location.getTime()`, horloge GPS ou systeme), jamais l'heure d'enregistrement.
 */
data class Mesure(
    val latitude: Double,
    val longitude: Double,
    val precisionM: Float?,
    val vitesseKmh: Double?,
    val capDeg: Float?,
    val altitudeM: Double?,
    val captureMs: Long,
    /** Age du fix au moment ou il est recu (horloge monotone), en ms ; null si inconnu. */
    val ageFixMs: Long?,
    /** `fused`, `gps`, `network`... */
    val fournisseur: String,
    /** Position fournie par une application de simulation (option developpeur). */
    val simulee: Boolean,
)

/** Drapeaux locaux, envoyes a titre indicatif ; la qualification qui fait foi est celle du serveur. */
enum class Drapeau(val code: String) {
    SANS_PRECISION("sans_precision"),
    IMPRECISE("imprecise"),
    HORLOGE_SUSPECTE("horloge_suspecte"),
    SIMULEE("simulee"),
}

enum class Verdict { ENREGISTRER, IGNORER_INVALIDE, IGNORER_DOUBLON, IGNORER_ANCIENNE }

data class Qualification(val verdict: Verdict, val drapeaux: Set<Drapeau> = emptySet())

data class ParametresQualification(
    /** Precision au-dela de laquelle la mesure est marquee imprecise (reglage technique initial). */
    val precisionMaxM: Float = 50f,
    /** Ecart toleré entre l'heure de la mesure et l'horloge de la tablette. */
    val toleranceHorlogeMs: Long = 2 * 60_000L,
    /** Un fix plus vieux que cela a sa reception est une position en cache, pas une nouvelle capture. */
    val ageFixMaxMs: Long = 30_000L,
)

/**
 * Qualification locale d'une position avant son entree dans la file.
 *
 * Regles :
 * - coordonnees hors bornes ou non numeriques : ignoree (jamais corrigee) ;
 * - fix en cache trop ancien : ignore, ce n'est pas une nouvelle capture ;
 * - meme heure de capture et memes coordonnees que la precedente : doublon ignore ;
 * - tout le reste est ENREGISTRE tel quel, avec des drapeaux (imprecise, horloge suspecte,
 *   simulee) : le brut est conserve, le serveur qualifie (architecture 4.2).
 */
object QualificationLocale {

    fun qualifier(
        m: Mesure,
        precedente: Mesure?,
        maintenantMs: Long,
        p: ParametresQualification = ParametresQualification(),
    ): Qualification {
        if (m.latitude.isNaN() || m.longitude.isNaN() ||
            m.latitude !in -90.0..90.0 || m.longitude !in -180.0..180.0
        ) return Qualification(Verdict.IGNORER_INVALIDE)

        if (m.ageFixMs != null && m.ageFixMs > p.ageFixMaxMs) return Qualification(Verdict.IGNORER_ANCIENNE)

        if (precedente != null && m.captureMs == precedente.captureMs &&
            m.latitude == precedente.latitude && m.longitude == precedente.longitude
        ) return Qualification(Verdict.IGNORER_DOUBLON)

        val drapeaux = mutableSetOf<Drapeau>()
        when {
            m.precisionM == null || m.precisionM.isNaN() -> drapeaux += Drapeau.SANS_PRECISION
            m.precisionM > p.precisionMaxM -> drapeaux += Drapeau.IMPRECISE
        }
        val ecart = m.captureMs - maintenantMs
        if (ecart > p.toleranceHorlogeMs || -ecart > p.toleranceHorlogeMs) drapeaux += Drapeau.HORLOGE_SUSPECTE
        if (precedente != null && m.captureMs < precedente.captureMs) drapeaux += Drapeau.HORLOGE_SUSPECTE
        if (m.simulee) drapeaux += Drapeau.SIMULEE
        return Qualification(Verdict.ENREGISTRER, drapeaux)
    }

    /** Conversion m/s (Android) vers km/h (contrat d'API). */
    fun msVersKmh(ms: Float): Double = ms * 3.6
}
