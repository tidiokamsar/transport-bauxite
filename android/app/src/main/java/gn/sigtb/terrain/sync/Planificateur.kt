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
import gn.sigtb.terrain.SigtbTerrainApp
import kotlinx.coroutines.CancellationException
import java.util.concurrent.TimeUnit

/**
 * Envoi differe par WorkManager (R6, D-283) : la file des saisies des agents part avec la
 * contrainte reseau et une reprise exponentielle (30 s, plafonnee par WorkManager a 5 h).
 * Chaque saisie part avec le jeton de son auteur (EspaceAgents) ; le mode camion (positions,
 * declarations par jeton de tablette) n'est plus envoye (D-264, D-265).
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
        // APPEND_OR_REPLACE : une saisie creee pendant un envoi declenche un nouvel envoi apres lui (revue R6, constat 5).
        WorkManager.getInstance(context).enqueueUniqueWork(ENVOI, ExistingWorkPolicy.APPEND_OR_REPLACE, req)
    }

    /**
     * La surveillance periodique du mode camion (installee avec KEEP par les versions
     * precedentes, elle survit a la mise a jour) est annulee au demarrage.
     */
    fun annulerSurveillance(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(SURVEILLANCE)
    }

    fun annuler(context: Context) {
        WorkManager.getInstance(context).cancelUniqueWork(ENVOI)
        annulerSurveillance(context)
    }
}

class EnvoiWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result = try {
        val bilan = (applicationContext as SigtbTerrainApp).espace.envoyer()
        if (bilan.aReessayer) Result.retry() else Result.success()
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        // Erreur inattendue : rien n'est perdu (les saisies restent en file), l'envoi sera repris.
        Result.retry()
    }
}

/**
 * Conserve pour qu'une surveillance encore planifiee par une version precedente ne fasse pas
 * echouer WorkManager : elle ne fait plus rien et s'annule.
 */
class SurveillanceWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        Planificateur.annulerSurveillance(applicationContext)
        return Result.success()
    }
}
