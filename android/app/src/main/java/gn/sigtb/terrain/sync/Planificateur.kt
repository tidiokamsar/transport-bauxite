package gn.sigtb.terrain.sync

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import gn.sigtb.terrain.ResultatEnvoi
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.localisation.ServiceCollecte
import java.util.concurrent.TimeUnit

/**
 * Envoi differe par WorkManager : contrainte reseau, reprise exponentielle (30 s, plafonnee
 * par WorkManager a 5 h). Le service de collecte envoie aussi directement quand il tourne ;
 * les deux chemins partagent les memes verrous et la meme idempotence.
 */
object Planificateur {
    private const val ENVOI = "sigtb_envoi"
    private const val SURVEILLANCE = "sigtb_surveillance"

    private val reseau = Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()

    fun envoyerBientot(context: Context) {
        val req = OneTimeWorkRequestBuilder<EnvoiWorker>()
            .setConstraints(reseau)
            .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
            .build()
        WorkManager.getInstance(context).enqueueUniqueWork(ENVOI, ExistingWorkPolicy.KEEP, req)
    }

    /** Surveillance toutes les 15 min (minimum WorkManager) : configuration, sante, reprise du service. */
    fun installerSurveillance(context: Context) {
        // Sans contrainte reseau : la relance du service ne doit pas attendre le reseau.
        val req = PeriodicWorkRequestBuilder<SurveillanceWorker>(15, TimeUnit.MINUTES).build()
        WorkManager.getInstance(context).enqueueUniquePeriodicWork(SURVEILLANCE, ExistingPeriodicWorkPolicy.KEEP, req)
    }

    fun annuler(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(ENVOI)
        WorkManager.getInstance(context).cancelUniqueWork(SURVEILLANCE)
    }
}

class EnvoiWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val terrain = (applicationContext as SigtbTerrainApp).terrain
        val p = terrain.envoyerPositions()
        val d = terrain.envoyerDeclarations()
        return when {
            p == ResultatEnvoi.A_REESSAYER || d == ResultatEnvoi.A_REESSAYER -> Result.retry()
            else -> Result.success()
        }
    }
}

class SurveillanceWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        val app = applicationContext as SigtbTerrainApp
        val terrain = app.terrain
        if (!terrain.etat.courant.enregistree) return Result.success()
        // Interrogee meme apres un refus du jeton : une reactivation par l'administrateur le leve.
        terrain.rafraichirConfiguration()
        if (terrain.etat.courant.revoque) return Result.success()
        if (!terrain.etat.courant.serviceActif) terrain.envoyerSante()
        // Fiche de version (D-221) lue au plus toutes les 6 h : la proposition s'affiche a l'accueil,
        // rien n'est telecharge ni installe sans une personne.
        val verifiee = terrain.etat.courant.majVerifieeMs
        if (verifiee == null || System.currentTimeMillis() - verifiee > 6 * 3_600_000L) terrain.verifierMiseAJour()
        // Service demande mais tue par le systeme : tentative de relance. Android peut la
        // refuser depuis l'arriere-plan (Android 12+) ; l'echec est consigne, jamais masque.
        if (terrain.etat.courant.serviceDemande && !terrain.etat.courant.serviceActif) {
            ServiceCollecte.demarrer(applicationContext, origine = "surveillance")
        }
        Planificateur.envoyerBientot(applicationContext)
        return Result.success()
    }
}
