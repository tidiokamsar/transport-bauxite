package gn.sigtb.terrain.ui

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.core.content.FileProvider
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import gn.sigtb.terrain.PhotoPrete
import gn.sigtb.terrain.Photos
import gn.sigtb.terrain.coeur.Codes
import java.io.File

/**
 * Activite unique. Elle porte ce qui exige une activite : demandes de permissions, appareil
 * photo du systeme, lecteur de code QR des services Google, ecrans systeme (batterie).
 */
class MainActivity : ComponentActivity() {

    private val vm: TerrainViewModel by viewModels()

    private var photoEnCours: File? = null
    private var surPhoto: ((PhotoPrete?) -> Unit)? = null

    private val demandeLocalisation = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { }
    private val demandeArrierePlan = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }
    private val demandeNotifications = registerForActivityResult(ActivityResultContracts.RequestPermission()) { }
    private val prisePhoto = registerForActivityResult(ActivityResultContracts.TakePicture()) { ok ->
        val brut = photoEnCours
        photoEnCours = null
        val rappel = surPhoto
        surPhoto = null
        val photo = if (ok && brut != null) {
            Photos.compresser(this, brut)
        } else {
            brut?.delete()
            null
        }
        rappel?.invoke(photo)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val actions = ActionsSysteme(
            demanderLocalisation = {
                demandeLocalisation.launch(arrayOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION))
            },
            demanderArrierePlan = {
                // Android 11+ : le systeme ouvre la page « Toujours autoriser » ; la precise doit etre accordee avant.
                demandeArrierePlan.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
            },
            demanderNotifications = {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    demandeNotifications.launch(Manifest.permission.POST_NOTIFICATIONS)
                }
            },
            demanderBatterie = {
                val i = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName"))
                try { startActivity(i) } catch (e: Exception) { startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS)) }
            },
            ouvrirReglagesApplication = {
                startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
            },
            ouvrirReglagesLocalisation = {
                startActivity(Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS))
            },
            scannerCode = { rappel ->
                val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
                GmsBarcodeScanning.getClient(this, options).startScan()
                    .addOnSuccessListener { b -> rappel(Codes.invitation(b.rawValue)) }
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
            prendrePhoto = { rappel ->
                val f = Photos.nouveauFichierBrut(this)
                photoEnCours = f
                surPhoto = rappel
                prisePhoto.launch(FileProvider.getUriForFile(this, "$packageName.fichiers", f))
            },
        )
        setContent { ApplicationTerrain(vm, actions) }
    }
}

/** Actions systeme exposees aux ecrans Compose. */
class ActionsSysteme(
    val demanderLocalisation: () -> Unit,
    val demanderArrierePlan: () -> Unit,
    val demanderNotifications: () -> Unit,
    val demanderBatterie: () -> Unit,
    val ouvrirReglagesApplication: () -> Unit,
    val ouvrirReglagesLocalisation: () -> Unit,
    val scannerCode: ((String?) -> Unit) -> Unit,
    val prendrePhoto: ((PhotoPrete?) -> Unit) -> Unit,
    /** Ouvre une adresse dans le navigateur du telephone (telechargement de l'APK, D-210). */
    val ouvrirLien: (String) -> Unit = {},
    /** Page Android « Installer des applications inconnues » de SIGTB Terrain (mise a jour integree, D-221). */
    val ouvrirAutorisationInstallation: () -> Unit = {},
)
