package gn.sigtb.terrain.ui

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import gn.sigtb.terrain.ui.agent.AgentsViewModel
import gn.sigtb.terrain.ui.agent.ApplicationAgents

/**
 * Activite unique. Elle porte ce qui exige une activite : lecteur de code QR des services
 * Google, ecrans systeme (autorisation d'installation, navigateur). R6 (D-283) : l'application
 * est celle des agents ; plus de permission de localisation ni de service de collecte.
 */
class MainActivity : ComponentActivity() {

    private val vm: AgentsViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val actions = ActionsSysteme(
            scannerBrut = { rappel ->
                val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
                GmsBarcodeScanning.getClient(this, options).startScan()
                    .addOnSuccessListener { b -> rappel(b.rawValue) }
                    .addOnFailureListener { rappel(null) }
                    .addOnCanceledListener { rappel(null) }
            },
            ouvrirLien = { adresse ->
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(adresse)).addCategory(Intent.CATEGORY_BROWSABLE))
                } catch (e: Exception) {
                    vm.signalerErreur("Aucun navigateur pour ouvrir $adresse")
                }
            },
            ouvrirAutorisationInstallation = {
                val i = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                try { startActivity(i) } catch (e: Exception) { startActivity(Intent(Settings.ACTION_SECURITY_SETTINGS)) }
            },
        )
        setContent { ApplicationAgents(vm, actions) }
    }
}

/** Actions systeme exposees aux ecrans Compose. */
class ActionsSysteme(
    /** Lecteur de QR des services Google ; rend le texte brut lu (null si annule ou en echec). */
    val scannerBrut: ((String?) -> Unit) -> Unit,
    /** Ouvre une adresse dans le navigateur (secours de la mise a jour, D-210). */
    val ouvrirLien: (String) -> Unit = {},
    /** Page Android « Installer des applications inconnues » de SIGTB Terrain (mise a jour integree, D-221). */
    val ouvrirAutorisationInstallation: () -> Unit = {},
)
