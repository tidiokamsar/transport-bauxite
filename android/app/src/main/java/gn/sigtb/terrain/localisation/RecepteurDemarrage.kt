package gn.sigtb.terrain.localisation

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import gn.sigtb.terrain.SigtbTerrainApp
import gn.sigtb.terrain.sync.Planificateur

/**
 * Relance apres redemarrage de la tablette ou mise a jour de l'application, si le service
 * avait ete demarre. Rien n'est relance apres un arret force : Android ne livre plus
 * d'evenement a l'application tant qu'elle n'a pas ete rouverte.
 */
class RecepteurDemarrage : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val terrain = (context.applicationContext as SigtbTerrainApp).terrain
        val s = terrain.etat.courant
        if (!s.enregistree) return
        Planificateur.installerSurveillance(context)
        if (s.serviceDemande && !s.revoque) ServiceCollecte.demarrer(context, origine = intent.action ?: "demarrage")
    }
}
