package gn.sigtb.terrain.coeur

/**
 * Synthese du diagnostic de la tablette (lot T6) : trois voyants lisibles en
 * cabine (synchronisation, file en attente, GPS), calcules a partir des
 * mesures deja tenues par l'application. Fonction pure, testee en JVM.
 *
 * Aucune valeur n'est inventee : une information absente est signalee
 * « inconnue » ou « jamais », jamais remplacee par une valeur par defaut.
 * Les seuils sont des seuils d'affichage, pas des regles serveur.
 */
enum class Niveau { BON, ATTENTION, ALERTE }

data class Voyant(val titre: String, val niveau: Niveau, val detail: String)

data class SyntheseDiagnostic(val synchro: Voyant, val file: Voyant, val gps: Voyant) {
    val niveauGlobal: Niveau get() = listOf(synchro, file, gps).maxOf { it.niveau }
}

object Diagnostic {
    /** Au-dela, une file non vide sans envoi reussi est signalee. */
    const val SYNCHRO_ATTENTION_MS = 15 * 60_000L
    const val SYNCHRO_ALERTE_MS = 60 * 60_000L
    /** Une position plus ancienne n'est plus « recente » (meme regle d'affichage que la carte web). */
    const val POSITION_ANCIENNE_MS = 5 * 60_000L

    fun duree(ms: Long): String {
        val minutes = ms / 60_000
        return when {
            minutes < 1 -> "moins d'une minute"
            minutes < 60 -> "$minutes min"
            minutes < 1440 -> "${minutes / 60} h ${minutes % 60} min"
            else -> "${minutes / 1440} j"
        }
    }

    fun synthese(
        maintenantMs: Long,
        dernierEnvoiMs: Long?,
        positionsEnAttente: Int,
        declarationsEnAttente: Int,
        declarationsEnErreur: Int,
        plusAncienneEnAttenteMs: Long?,
        localisationActive: Boolean,
        gpsActif: Boolean,
        collecteActive: Boolean,
        derniereCaptureMs: Long?,
    ): SyntheseDiagnostic {
        val enAttente = positionsEnAttente + declarationsEnAttente
        val ageEnvoi = dernierEnvoiMs?.let { (maintenantMs - it).coerceAtLeast(0) }

        val synchro = when {
            dernierEnvoiMs == null && enAttente > 0 -> Voyant("Synchronisation", Niveau.ALERTE, "Aucun envoi reussi depuis l'installation")
            dernierEnvoiMs == null -> Voyant("Synchronisation", Niveau.ATTENTION, "Jamais synchronisee (rien a envoyer)")
            enAttente > 0 && ageEnvoi!! >= SYNCHRO_ALERTE_MS -> Voyant("Synchronisation", Niveau.ALERTE, "Dernier envoi il y a ${duree(ageEnvoi)}")
            enAttente > 0 && ageEnvoi!! >= SYNCHRO_ATTENTION_MS -> Voyant("Synchronisation", Niveau.ATTENTION, "Dernier envoi il y a ${duree(ageEnvoi)}")
            else -> Voyant("Synchronisation", Niveau.BON, "Dernier envoi il y a ${duree(ageEnvoi!!)}")
        }

        val ageAttente = plusAncienneEnAttenteMs?.let { (maintenantMs - it).coerceAtLeast(0) }
        val file = when {
            declarationsEnErreur > 0 -> Voyant("File en attente", Niveau.ALERTE, "$declarationsEnErreur declaration(s) refusee(s) ou en erreur, $enAttente en attente")
            enAttente == 0 -> Voyant("File en attente", Niveau.BON, "Rien en attente")
            ageAttente != null && ageAttente >= SYNCHRO_ALERTE_MS -> Voyant("File en attente", Niveau.ALERTE, "$enAttente en attente, la plus ancienne depuis ${duree(ageAttente)}")
            else -> Voyant("File en attente", Niveau.ATTENTION, "$enAttente en attente" + (ageAttente?.let { ", la plus ancienne depuis ${duree(it)}" } ?: ""))
        }

        val ageCapture = derniereCaptureMs?.let { (maintenantMs - it).coerceAtLeast(0) }
        val gps = when {
            !localisationActive -> Voyant("GPS", Niveau.ALERTE, "Localisation systeme desactivee")
            !gpsActif -> Voyant("GPS", Niveau.ALERTE, "Recepteur GPS inactif")
            !collecteActive -> Voyant("GPS", Niveau.ATTENTION, "Collecte arretee" + (ageCapture?.let { ", derniere position il y a ${duree(it)}" } ?: ""))
            ageCapture == null -> Voyant("GPS", Niveau.ATTENTION, "Collecte active, aucune position enregistree")
            ageCapture >= POSITION_ANCIENNE_MS -> Voyant("GPS", Niveau.ATTENTION, "Derniere position il y a ${duree(ageCapture)} (ancienne)")
            else -> Voyant("GPS", Niveau.BON, "Derniere position il y a ${duree(ageCapture)}")
        }
        return SyntheseDiagnostic(synchro, file, gps)
    }
}
