package gn.sigtb.terrain

import android.app.Application
import gn.sigtb.terrain.agent.CacheReferentielsPrefs
import gn.sigtb.terrain.agent.EspaceAgents
import gn.sigtb.terrain.coeur.MiseAJourIntegree
import gn.sigtb.terrain.donnees.BaseTerrain
import gn.sigtb.terrain.maj.Installateur
import gn.sigtb.terrain.donnees.DepotEtat
import gn.sigtb.terrain.reseau.ApiAgentHttp
import gn.sigtb.terrain.reseau.ApiTerrainHttp
import gn.sigtb.terrain.securite.CoffreAgents
import gn.sigtb.terrain.securite.CoffreSecrets
import gn.sigtb.terrain.sync.Planificateur

/** Conteneur manuel des dependances (pas de framework d'injection). */
class SigtbTerrainApp : Application() {

    lateinit var terrain: Terrain
        private set

    lateinit var installateur: Installateur
        private set

    /** Espace des agents (R6, D-283) : connexion par compte, saisies par auteur. */
    lateinit var espace: EspaceAgents
        private set

    override fun onCreate() {
        super.onCreate()
        val api = ApiTerrainHttp(
            baseUrl = BuildConfig.SIGTB_URL,
            cleAnon = BuildConfig.SIGTB_ANON_KEY,
            versionApp = BuildConfig.VERSION_NAME,
        )
        val coffre = CoffreSecrets(this)
        terrain = Terrain(this, DepotEtat(this), coffre, BaseTerrain.ouvrir(this), api)
        espace = EspaceAgents(
            agents = terrain.base.agents(),
            saisies = terrain.base.saisiesAgent(),
            coffre = CoffreAgents(coffre),
            api = ApiAgentHttp(baseUrl = BuildConfig.SIGTB_URL, cleAnon = BuildConfig.SIGTB_ANON_KEY, versionApp = BuildConfig.VERSION_NAME),
            engins = CacheReferentielsPrefs(this),
        )
        installateur = Installateur(this, terrain.etat)
        // Au demarrage du processus, le service n'est pas encore relance : l'etat est remis a jour par lui.
        terrain.etat.maj { it.copy(serviceActif = false, collecteActive = false) }
        // Apres une mise a jour : APK telechargees et proposition devenues sans objet.
        installateur.nettoyer(BuildConfig.VERSION_NAME)
        terrain.etat.maj { e ->
            val perimee = e.majFiche?.let { (MiseAJourIntegree.comparer(it.version, BuildConfig.VERSION_NAME) ?: 0) <= 0 } == true
            if (perimee) e.copy(majFiche = null, majAdresse = null, majMessage = "Application a jour (version ${BuildConfig.VERSION_NAME})") else e
        }
        // R6 : la surveillance du mode camion est annulee ; la file des agents est relancee.
        Planificateur.annulerSurveillance(this)
        Planificateur.envoyerBientot(this)
    }

    companion object {
        const val CANAL_COLLECTE = "sigtb_collecte"
    }
}
