package gn.sigtb.terrain

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import gn.sigtb.terrain.donnees.BaseTerrain
import gn.sigtb.terrain.donnees.DepotEtat
import gn.sigtb.terrain.reseau.ApiTerrainHttp
import gn.sigtb.terrain.securite.CoffreSecrets
import gn.sigtb.terrain.sync.Planificateur

/** Conteneur manuel des dependances (pas de framework d'injection). */
class SigtbTerrainApp : Application() {

    lateinit var terrain: Terrain
        private set

    override fun onCreate() {
        super.onCreate()
        val api = ApiTerrainHttp(
            baseUrl = BuildConfig.SIGTB_URL,
            cleAnon = BuildConfig.SIGTB_ANON_KEY,
            versionApp = BuildConfig.VERSION_NAME,
        )
        terrain = Terrain(this, DepotEtat(this), CoffreSecrets(this), BaseTerrain.ouvrir(this), api)
        // Au demarrage du processus, le service n'est pas encore relance : l'etat est remis a jour par lui.
        terrain.etat.maj { it.copy(serviceActif = false, collecteActive = false) }
        creerCanal()
        if (terrain.etat.courant.enregistree && !terrain.etat.courant.revoque) {
            Planificateur.installerSurveillance(this)
            Planificateur.envoyerBientot(this)
        }
    }

    private fun creerCanal() {
        val canal = NotificationChannel(CANAL_COLLECTE, getString(R.string.canal_collecte), NotificationManager.IMPORTANCE_LOW)
        canal.description = getString(R.string.canal_collecte_description)
        canal.setShowBadge(false)
        getSystemService(NotificationManager::class.java).createNotificationChannel(canal)
    }

    companion object {
        const val CANAL_COLLECTE = "sigtb_collecte"
    }
}
