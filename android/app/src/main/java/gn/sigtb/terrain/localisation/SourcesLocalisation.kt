package gn.sigtb.terrain.localisation

import android.annotation.SuppressLint
import android.content.Context
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Looper
import android.os.SystemClock
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.location.LocationCallback
import com.google.android.gms.location.LocationRequest
import com.google.android.gms.location.LocationResult
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import gn.sigtb.terrain.coeur.Mesure
import gn.sigtb.terrain.coeur.QualificationLocale

/** Source de positions brutes. La permission est verifiee par l'appelant. */
interface SourceLocalisation {
    val nom: String
    fun demarrer(intervalleS: Int, recepteur: (Mesure) -> Unit)
    fun arreter()
}

object FabriqueSource {
    /** Fused Location Provider si les services Google sont presents, sinon LocationManager. */
    fun creer(context: Context): SourceLocalisation {
        val gms = try {
            GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(context) == ConnectionResult.SUCCESS
        } catch (e: Exception) {
            false
        }
        return if (gms) SourceFused(context) else SourceLocationManager(context)
    }
}

internal fun Location.versMesure(fournisseur: String): Mesure {
    val ageNs = SystemClock.elapsedRealtimeNanos() - elapsedRealtimeNanos
    @Suppress("DEPRECATION")
    val simulee = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) isMock else isFromMockProvider
    return Mesure(
        latitude = latitude,
        longitude = longitude,
        precisionM = if (hasAccuracy()) accuracy else null,
        vitesseKmh = if (hasSpeed()) QualificationLocale.msVersKmh(speed) else null,
        capDeg = if (hasBearing()) bearing else null,
        altitudeM = if (hasAltitude()) altitude else null,
        captureMs = time,
        ageFixMs = if (elapsedRealtimeNanos > 0) ageNs / 1_000_000 else null,
        fournisseur = provider ?: fournisseur,
        simulee = simulee,
    )
}

class SourceFused(context: Context) : SourceLocalisation {
    override val nom = "fused"
    private val client = LocationServices.getFusedLocationProviderClient(context)
    private var rappel: LocationCallback? = null

    @SuppressLint("MissingPermission")
    override fun demarrer(intervalleS: Int, recepteur: (Mesure) -> Unit) {
        arreter()
        val requete = LocationRequest.Builder(Priority.PRIORITY_HIGH_ACCURACY, intervalleS * 1000L)
            .setMinUpdateIntervalMillis(intervalleS * 1000L)
            .setWaitForAccurateLocation(false)
            .build()
        val cb = object : LocationCallback() {
            override fun onLocationResult(resultat: LocationResult) {
                resultat.locations.forEach { recepteur(it.versMesure("fused")) }
            }
        }
        rappel = cb
        client.requestLocationUpdates(requete, cb, Looper.getMainLooper())
    }

    override fun arreter() {
        rappel?.let { client.removeLocationUpdates(it) }
        rappel = null
    }
}

/** Repli sans services Google : GPS materiel, sinon reseau. */
class SourceLocationManager(context: Context) : SourceLocalisation {
    override val nom = "location_manager"
    private val lm = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var ecouteur: LocationListener? = null

    @SuppressLint("MissingPermission")
    override fun demarrer(intervalleS: Int, recepteur: (Mesure) -> Unit) {
        arreter()
        val fournisseur = when {
            lm.isProviderEnabled(LocationManager.GPS_PROVIDER) -> LocationManager.GPS_PROVIDER
            lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER) -> LocationManager.NETWORK_PROVIDER
            else -> LocationManager.GPS_PROVIDER
        }
        // Objet complet, pas de lambda : sur Android 10 (API 29), onStatusChanged,
        // onProviderEnabled et onProviderDisabled n'ont pas encore d'implementation par defaut.
        val l = object : LocationListener {
            override fun onLocationChanged(loc: Location) = recepteur(loc.versMesure(fournisseur))
            override fun onProviderEnabled(provider: String) = Unit
            override fun onProviderDisabled(provider: String) = Unit
            @Deprecated("API 29")
            @Suppress("OVERRIDE_DEPRECATION")
            override fun onStatusChanged(provider: String?, status: Int, extras: android.os.Bundle?) = Unit
        }
        ecouteur = l
        lm.requestLocationUpdates(fournisseur, intervalleS * 1000L, 0f, l, Looper.getMainLooper())
    }

    override fun arreter() {
        ecouteur?.let { lm.removeUpdates(it) }
        ecouteur = null
    }
}
