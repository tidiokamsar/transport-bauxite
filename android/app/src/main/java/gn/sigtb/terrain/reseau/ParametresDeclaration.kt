package gn.sigtb.terrain.reseau

import gn.sigtb.terrain.coeur.TypeDeclaration
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * Parametres d'une declaration pour `appareil_synchroniser` (D-159). La porte transforme chaque
 * cle `k` en argument `p_k` et refuse toute cle inconnue de la fonction (42P02) : seules les cles
 * de la signature deployee sont envoyees, et jamais une valeur absente.
 *
 * declarer_evenement_terrain(p_client_id, p_type, p_capture_le, p_description, p_phase, p_gravite,
 *   p_latitude, p_longitude, p_precision_m, p_position_capture_le, p_trip_id, p_driver_id)
 * declarer_pause(p_client_id, p_phase, p_capture_le, p_description, p_latitude, p_longitude,
 *   p_precision_m, p_position_capture_le, p_trip_id, p_driver_id)
 * declarer_arrivee(p_client_id, p_capture_le, p_description, p_latitude, p_longitude,
 *   p_precision_m, p_position_capture_le, p_trip_id, p_driver_id)
 */
object ParametresDeclaration {

    fun json(
        type: TypeDeclaration,
        clientId: String,
        captureLe: String,
        description: String?,
        latitude: Double?,
        longitude: Double?,
        positionCaptureLe: String?,
        tripId: String?,
        driverId: String?,
    ): String = buildJsonObject {
        put("client_id", clientId)
        when (type.fonction) {
            "declarer_evenement_terrain" -> put("type", type.code)
            "declarer_pause" -> put("phase", type.parametresFixes.getValue("phase"))
        }
        put("capture_le", captureLe)
        description?.let { put("description", it) }
        if (latitude != null && longitude != null) {
            put("latitude", latitude)
            put("longitude", longitude)
            positionCaptureLe?.let { put("position_capture_le", it) }
        }
        tripId?.let { put("trip_id", it) }
        driverId?.let { put("driver_id", it) }
    }.toString()
}
