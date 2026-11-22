package gn.sigtb.terrain.localisation

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import gn.sigtb.terrain.R
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.Terrain
import gn.sigtb.terrain.coeur.DecisionCollecte
import gn.sigtb.terrain.coeur.FrequenceAdaptative
import gn.sigtb.terrain.coeur.Mesure
import gn.sigtb.terrain.coeur.QualificationLocale
import gn.sigtb.terrain.coeur.Verdict
import gn.sigtb.terrain.sync.Planificateur
import gn.sigtb.terrain.ui.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Service au premier plan de type `location` (notification permanente).
 *
 * Il tourne des que le technicien l'a demarre sur une tablette enregistree, et il ne collecte
 * que si la politique D-151 l'autorise (camion en service, note d'information signee) ; sinon
 * il reste en veille, interroge la configuration et l'affiche. Fonctionne ecran verrouille et
 * application fermee dans les limites d'Android ; apres un arret force (Parametres > Forcer
 * l'arret) Android ne le relance pas : aucune collecte n'est alors promise, le trou est visible
 * cote serveur et dans le diagnostic.
 */
class ServiceCollecte : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private lateinit var terrain: Terrain
    private var source: SourceLocalisation? = null
    private val frequence = FrequenceAdaptative()
    private var intervalleActif = 0
    private var precedente: Mesure? = null
    private var boucle: Job? = null
    private var dernierDeclenchementEnvoiMs = 0L
    private var derniereSanteMs = 0L

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        terrain = (application as SigtbTerrainApp).terrain
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_ARRETER) {
            terrain.etat.maj { it.copy(serviceDemande = false) }
            arreterSource()
            ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        if (terrain.etat.courant.revoque || !terrain.etat.courant.enregistree) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (!passerAuPremierPlan()) {
            stopSelf()
            return START_NOT_STICKY
        }
        terrain.etat.maj {
            it.copy(serviceActif = true, serviceDemande = true, dernierDemarrageServiceMs = System.currentTimeMillis())
        }
        if (boucle?.isActive != true) boucle = scope.launch { boucler() }
        return START_STICKY
    }

    private fun passerAuPremierPlan(): Boolean = try {
        ServiceCompat.startForeground(
            this, NOTIFICATION_ID, notification("Demarrage du service"),
            ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
        )
        true
    } catch (e: Exception) {
        // Android 12+ : demarrage depuis l'arriere-plan refuse ; Android 14+ : permission absente.
        terrain.etat.noterErreur("Service de collecte refuse par Android : ${e.javaClass.simpleName} ${e.message.orEmpty()}")
        false
    }

    private suspend fun boucler() {
        while (scope.isActive) {
            val enLigne = Capteurs.reseau(this) != "aucun"
            if (enLigne) terrain.rafraichirConfiguration()
            if (terrain.etat.courant.revoque) { stopSelf(); return }
            appliquer(terrain.decisionCollecte())
            val now = System.currentTimeMillis()
            val collecte = source != null
            val periodeSante = if (collecte) 5 * 60_000L else 15 * 60_000L
            if (enLigne && now - derniereSanteMs > periodeSante) {
                if (terrain.envoyerSante()) derniereSanteMs = now
            }
            // Envoi direct quand le reseau est la ; WorkManager reste le filet (Doze, reprise).
            if (enLigne) terrain.envoyerPositions()
            Planificateur.envoyerBientot(this)
            delay(if (collecte) 120_000L else 60_000L)
        }
    }

    private fun appliquer(decision: DecisionCollecte) {
        frequence.appliquer(terrain.etat.courant.parametresFrequence())
        when (decision) {
            is DecisionCollecte.Autorisee -> {
                val voulu = frequence.intervalleS()
                if (source == null || voulu != intervalleActif) demarrerSource(voulu)
                terrain.etat.maj { it.copy(collecteActive = source != null, motifBlocage = if (source != null) null else it.motifBlocage) }
            }
            is DecisionCollecte.Bloquee -> {
                arreterSource()
                terrain.etat.maj { it.copy(collecteActive = false, motifBlocage = decision.motif) }
            }
        }
        majNotification()
    }

    private fun demarrerSource(intervalleS: Int) {
        if (!Capteurs.permissionPrecise(this)) {
            terrain.etat.maj { it.copy(collecteActive = false, motifBlocage = "Permission de localisation absente") }
            arreterSource()
            return
        }
        val s = source ?: FabriqueSource.creer(this).also { source = it }
        try {
            s.demarrer(intervalleS, ::recevoir)
            intervalleActif = intervalleS
            terrain.etat.maj { it.copy(intervalleS = intervalleS, fournisseurLocalisation = s.nom) }
        } catch (e: SecurityException) {
            terrain.etat.noterErreur("Localisation refusee : ${e.message.orEmpty()}")
            arreterSource()
        }
    }

    private fun arreterSource() {
        source?.arreter()
        source = null
        intervalleActif = 0
        precedente = null
    }

    private fun recevoir(m: Mesure) {
        val now = System.currentTimeMillis()
        val q = QualificationLocale.qualifier(m, precedente, now, terrain.etat.courant.parametresQualification())
        if (q.verdict != Verdict.ENREGISTRER) return
        precedente = m
        scope.launch { terrain.enregistrerMesure(m, q.drapeaux) }
        frequence.observer(m.vitesseKmh, now)
        val voulu = frequence.intervalleS()
        terrain.etat.maj { it.copy(etatDeplacement = frequence.etat.libelle) }
        if (source != null && voulu != intervalleActif) demarrerSource(voulu)
        if (now - dernierDeclenchementEnvoiMs > 30_000L) {
            dernierDeclenchementEnvoiMs = now
            Planificateur.envoyerBientot(this)
        }
    }

    private fun majNotification() {
        val s = terrain.etat.courant
        val texte = if (s.collecteActive) {
            "Collecte active" + (s.immatriculation?.let { " : camion $it" } ?: "")
        } else {
            "Collecte arretee : ${s.motifBlocage ?: "en attente"}"
        }
        ContextCompat.getSystemService(this, android.app.NotificationManager::class.java)
            ?.notify(NOTIFICATION_ID, notification(texte))
    }

    private fun notification(texte: String): Notification {
        val ouvrir = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Builder(this, SigtbTerrainApp.CANAL_COLLECTE)
            .setSmallIcon(R.drawable.ic_sigtb)
            .setContentTitle("SIGTB Terrain")
            .setContentText(texte)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(ouvrir)
            .build()
    }

    override fun onDestroy() {
        arreterSource()
        scope.cancel()
        terrain.etat.maj {
            it.copy(serviceActif = false, collecteActive = false, dernierArretServiceMs = System.currentTimeMillis())
        }
        super.onDestroy()
    }

    companion object {
        private const val NOTIFICATION_ID = 1001
        private const val ACTION_ARRETER = "gn.sigtb.terrain.ARRETER_COLLECTE"

        fun demarrer(context: Context, origine: String) {
            try {
                ContextCompat.startForegroundService(context, Intent(context, ServiceCollecte::class.java))
            } catch (e: Exception) {
                (context.applicationContext as SigtbTerrainApp).terrain.etat
                    .noterErreur("Relance du service ($origine) refusee par Android : ${e.javaClass.simpleName}")
            }
        }

        /** Arret volontaire (ecran Parametres, reserve au technicien). */
        fun arreter(context: Context) {
            try {
                context.startService(Intent(context, ServiceCollecte::class.java).setAction(ACTION_ARRETER))
            } catch (e: Exception) {
                context.stopService(Intent(context, ServiceCollecte::class.java))
            }
        }
    }
}
