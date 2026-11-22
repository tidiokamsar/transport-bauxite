package gn.sigtb.terrain.coeur

/**
 * Frequence de collecte adaptative (CDC directeur 6.3).
 *
 * Intervalles : valeurs initiales du CDC (mouvement 10 s, lent 15 s, arret confirme 60 s,
 * immobilisation prolongee 3 a 5 min, ici 240 s), remplacees par celles du serveur
 * (`frequences` de la configuration de l'appareil) des qu'elles sont recues.
 *
 * Seuils de vitesse et de duree : le CDC ne les fixe pas. Les valeurs ci-dessous sont des
 * reglages techniques initiaux, a ajuster au pilote (spec section 5) ; elles ne servent qu'a
 * choisir l'intervalle de collecte et ne sont jamais envoyees comme une donnee metier.
 */
data class ParametresFrequence(
    val mouvementS: Int = 10,
    val lentS: Int = 15,
    val arretS: Int = 60,
    val immobilisationS: Int = 240,
    /** En dessous : le camion est considere a l'arret pour le choix de la frequence. */
    val vitesseArretKmh: Double = 3.0,
    /** En dessous (et au-dessus du seuil d'arret) : mouvement lent. */
    val vitesseLenteKmh: Double = 15.0,
    /** Duree d'arret continu avant de passer en « arret confirme ». */
    val dureeArretConfirmeS: Int = 120,
    /** Duree d'arret continu avant de passer en « immobilisation prolongee ». */
    val dureeImmobilisationS: Int = 900,
) {
    /** Bornes de securite : une valeur serveur aberrante ne bloque ni ne vide la batterie. */
    fun borne(): ParametresFrequence = copy(
        mouvementS = mouvementS.coerceIn(MIN_S, MAX_S),
        lentS = lentS.coerceIn(MIN_S, MAX_S),
        arretS = arretS.coerceIn(MIN_S, MAX_S),
        immobilisationS = immobilisationS.coerceIn(MIN_S, MAX_S),
        vitesseArretKmh = vitesseArretKmh.coerceIn(0.0, 50.0),
        vitesseLenteKmh = vitesseLenteKmh.coerceIn(vitesseArretKmh.coerceIn(0.0, 50.0), 120.0),
        dureeArretConfirmeS = dureeArretConfirmeS.coerceIn(0, 3600),
        dureeImmobilisationS = dureeImmobilisationS.coerceIn(dureeArretConfirmeS.coerceIn(0, 3600), 86_400),
    )

    companion object {
        const val MIN_S = 5
        const val MAX_S = 3600
    }
}

enum class EtatDeplacement(val libelle: String) {
    INCONNU("Inconnu"),
    MOUVEMENT("En mouvement"),
    LENT("Mouvement lent"),
    ARRET_PROVISOIRE("Arret (a confirmer)"),
    ARRET_CONFIRME("Arret confirme"),
    IMMOBILISATION("Immobilisation prolongee"),
}

/**
 * Machine a etats sans dependance Android (testee sur JVM).
 * Une vitesse absente ne change pas l'etat : rien n'est deduit d'une mesure manquante.
 */
class FrequenceAdaptative(parametres: ParametresFrequence = ParametresFrequence()) {

    var parametres: ParametresFrequence = parametres.borne()
        private set

    var etat: EtatDeplacement = EtatDeplacement.INCONNU
        private set

    private var debutArretMs: Long? = null

    fun appliquer(nouveaux: ParametresFrequence) {
        parametres = nouveaux.borne()
    }

    /** Observe une mesure et renvoie le nouvel etat. */
    fun observer(vitesseKmh: Double?, instantMs: Long): EtatDeplacement {
        if (vitesseKmh == null || vitesseKmh.isNaN() || vitesseKmh < 0) return etat
        val p = parametres
        etat = when {
            vitesseKmh >= p.vitesseLenteKmh -> { debutArretMs = null; EtatDeplacement.MOUVEMENT }
            vitesseKmh >= p.vitesseArretKmh -> { debutArretMs = null; EtatDeplacement.LENT }
            else -> {
                val debut = debutArretMs ?: instantMs.also { debutArretMs = it }
                val dureeS = (instantMs - debut).coerceAtLeast(0) / 1000
                when {
                    dureeS >= p.dureeImmobilisationS -> EtatDeplacement.IMMOBILISATION
                    dureeS >= p.dureeArretConfirmeS -> EtatDeplacement.ARRET_CONFIRME
                    else -> EtatDeplacement.ARRET_PROVISOIRE
                }
            }
        }
        return etat
    }

    /** Intervalle de collecte courant, en secondes. */
    fun intervalleS(): Int = intervallePour(etat, parametres)

    companion object {
        fun intervallePour(etat: EtatDeplacement, p: ParametresFrequence): Int = when (etat) {
            // Etat inconnu : frequence la plus rapide pour qualifier le deplacement au plus tot.
            EtatDeplacement.INCONNU, EtatDeplacement.MOUVEMENT -> p.mouvementS
            // Arret a confirmer : on garde une frequence rapide, le depart peut etre immediat.
            EtatDeplacement.LENT, EtatDeplacement.ARRET_PROVISOIRE -> p.lentS
            EtatDeplacement.ARRET_CONFIRME -> p.arretS
            EtatDeplacement.IMMOBILISATION -> p.immobilisationS
        }
    }
}
