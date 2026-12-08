import { useState, useEffect } from 'react';
import { supabase } from '../../lib/supabase';
import { COLONNES_BOITIER, estTerminalGps, libelleQualitePosition } from './boitiers';
import {
  Radio, Droplet, MapPin, Activity, AlertTriangle,
  Signal, RefreshCw, Clock
} from 'lucide-react';

// Lignes lues (colonnes utilisees par l'ecran ; D-252 : plus de any).
interface Boitier { id: string; device_id: string; device_type: string | null; type_appareil: string; manufacturer: string | null; model: string | null; updated_at: string; derniere_communication: string | null }
interface LectureCarburant { device_id: string; fuel_level_liters: number | null; fuel_level_percentage: number | null; tank_capacity_liters: number | null; reading_timestamp: string }
// R5 (D-282) : positions lues dans positions_gps (source unique D-156), plus dans iot_gps_readings (debranchee).
// Revue R5 (m5) : derniere position lue boitier par boitier (une limite
// globale cachait les moins actifs) ; une position simulee est signalee.
interface LectureGps { appareil_id: string; latitude: number; longitude: number; vitesse_kmh: number | null; capture_le: string; qualite: string; motifs_qualite: string[] | null }

const LIBELLE_ETAT: Record<string, string> = { online: 'en ligne', warning: 'en retard', offline: 'hors ligne' };

export const IoTDashboardView = () => {
  const [devices, setDevices] = useState<Boitier[]>([]);
  const [fuelReadings, setFuelReadings] = useState<LectureCarburant[]>([]);
  const [gpsReadings, setGpsReadings] = useState<LectureGps[]>([]);
  const [loading, setLoading] = useState(true);
  const [autoRefresh, setAutoRefresh] = useState(true);
  const [erreur, setErreur] = useState<string | null>(null);
  const [luLe, setLuLe] = useState<Date | null>(null);

  useEffect(() => {
    fetchData();

    if (autoRefresh) {
      const interval = setInterval(fetchData, 30000); // 30 secondes
      return () => clearInterval(interval);
    }
  }, [autoRefresh]);

  const fetchData = async () => {
    try {
      setLoading(true);

      const [devicesRes, fuelRes] = await Promise.all([
        supabase.from('iot_devices').select(`${COLONNES_BOITIER}, type_appareil, derniere_communication`).eq('status', 'active'),
        supabase.from('iot_fuel_readings').select(`*, iot_devices(${COLONNES_BOITIER})`).order('reading_timestamp', { ascending: false }).limit(50),
      ]);
      if (devicesRes.error) throw devicesRes.error;
      const boitiers = (devicesRes.data || []) as unknown as Boitier[];
      const positions = await Promise.all(boitiers.filter(estTerminalGps).map((b) =>
        supabase.from('positions_gps').select('appareil_id, latitude, longitude, vitesse_kmh, capture_le, qualite, motifs_qualite')
          .eq('appareil_id', b.id).not('capture_le', 'is', null).order('capture_le', { ascending: false, nullsFirst: false }).limit(1)));
      // Contre-verification R5 (constat 5) : un refus ou une panne n'est
      // jamais affiche comme une absence de position.
      const erreurs = [fuelRes.error, ...positions.map((r) => r.error)].filter(Boolean);

      setDevices(boitiers);
      setFuelReadings((fuelRes.data || []) as unknown as LectureCarburant[]);
      setGpsReadings(positions.flatMap((r) => (r.data || []) as unknown as LectureGps[]));
      setErreur(erreurs.length > 0
        ? `Lecture incomplete : ${erreurs.length} requete(s) en erreur (${erreurs[0]?.message ?? 'erreur inconnue'}). Les valeurs absentes ne signifient pas « sans donnees ».`
        : null);
      setLuLe(new Date());
    } catch (error) {
      setErreur(`Lecture impossible : ${error instanceof Error ? error.message : (error as { message?: string })?.message ?? 'erreur inconnue'}.`);
    } finally {
      setLoading(false);
    }
  };

  // Etat calcule sur la derniere communication du boitier (jamais sur la
  // date de modification de sa fiche) ; sans communication : hors ligne.
  const getDeviceStatus = (device: Boitier) => {
    if (!device.derniere_communication) return { status: 'offline', color: 'red' };
    const minutesAgo = (new Date().getTime() - new Date(device.derniere_communication).getTime()) / 60000;

    if (minutesAgo > 30) return { status: 'offline', color: 'red' };
    if (minutesAgo > 10) return { status: 'warning', color: 'orange' };
    return { status: 'online', color: 'green' };
  };

  const gpsDevices = devices.filter(estTerminalGps);
  const fuelDevices = devices.filter(d => d.device_type === 'fuel_sensor');

  if (loading && devices.length === 0) {
    return (
      <div className="flex items-center justify-center h-64">
        <div className="animate-spin rounded-full h-12 w-12 border-b-2 border-slate-900"></div>
      </div>
    );
  }

  return (
    <div className="space-y-6">
      {erreur && (
        <div role="alert" className="rounded-lg border border-red-200 bg-red-50 px-4 py-3 text-sm text-red-800">{erreur}</div>
      )}
      <div className="flex items-center justify-between">
        <div>
          <h1 className="text-3xl font-bold text-texte">Monitoring IoT</h1>
          <p className="text-texte-2 mt-1">
            Capteurs GPS et carburant : dernières valeurs reçues, relues toutes les 30 secondes si l'actualisation est cochée
            {luLe ? ` (lecture de ${luLe.toLocaleTimeString('fr-FR')})` : ''}.
          </p>
        </div>
        <div className="flex gap-3">
          <label className="flex items-center gap-2 px-4 py-2 border border-bordure-forte rounded-lg cursor-pointer hover:bg-surface-2">
            <input
              type="checkbox"
              checked={autoRefresh}
              onChange={(e) => setAutoRefresh(e.target.checked)}
              className="rounded"
            />
            <span className="text-sm font-medium text-texte-2">Auto-refresh 30s</span>
          </label>
          <button
            onClick={fetchData}
            className="flex items-center gap-2 px-4 py-2 border border-bordure-forte rounded-lg hover:bg-surface-2"
          >
            <RefreshCw className={`w-5 h-5 ${loading ? 'animate-spin' : ''}`} />
          </button>
        </div>
      </div>

      <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-6">
        <div className="bg-gradient-to-br from-blue-500 to-blue-700 rounded-xl shadow-sm p-6 text-white">
          <div className="flex items-center justify-between mb-2">
            <p className="text-sm text-blue-100">Dispositifs actifs</p>
            <Radio className="w-8 h-8 text-blue-300" />
          </div>
          <p className="text-3xl font-bold">{devices.length}</p>
          <p className="text-xs text-blue-200 mt-1">
            {gpsDevices.length} GPS + {fuelDevices.length} Fuel
          </p>
        </div>

        <div className="bg-gradient-to-br from-green-500 to-green-700 rounded-xl shadow-sm p-6 text-white">
          <div className="flex items-center justify-between mb-2">
            <p className="text-sm text-green-100">GPS en ligne</p>
            <MapPin className="w-8 h-8 text-green-300" />
          </div>
          <p className="text-3xl font-bold">
            {gpsDevices.filter(d => getDeviceStatus(d).status === 'online').length}
          </p>
          <p className="text-xs text-green-200 mt-1">sur {gpsDevices.length} trackers</p>
        </div>

        <div className="bg-action rounded-xl shadow-sm p-6 text-white">
          <div className="flex items-center justify-between mb-2">
            <p className="text-sm text-orange-100">Capteurs fuel</p>
            <Droplet className="w-8 h-8 text-orange-300" />
          </div>
          <p className="text-3xl font-bold">
            {fuelDevices.filter(d => getDeviceStatus(d).status === 'online').length}
          </p>
          <p className="text-xs text-orange-200 mt-1">sur {fuelDevices.length} capteurs</p>
        </div>

        <div className="bg-gradient-to-br from-red-500 to-red-700 rounded-xl shadow-sm p-6 text-white">
          <div className="flex items-center justify-between mb-2">
            <p className="text-sm text-red-100">Alertes actives</p>
            <AlertTriangle className="w-8 h-8 text-red-300" />
          </div>
          <p className="text-3xl font-bold">
            {devices.filter(d => getDeviceStatus(d).status === 'offline').length}
          </p>
          <p className="text-xs text-red-200 mt-1">hors ligne</p>
        </div>
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6">
        <div className="bg-surface rounded-xl shadow-sm border border-bordure p-6">
          <h3 className="text-lg font-semibold text-texte mb-4 flex items-center gap-2">
            <MapPin className="w-5 h-5 text-info-texte" />
            Trackers GPS
          </h3>
          <div className="space-y-3">
            {gpsDevices.length === 0 ? (
              <p className="text-sm text-texte-3 text-center py-8">Aucun tracker GPS configuré</p>
            ) : (
              gpsDevices.map((device) => {
                const status = getDeviceStatus(device);
                const latestGps = gpsReadings.find(r => r.appareil_id === device.id);

                return (
                  <div key={device.id} className="flex items-start gap-4 p-4 bg-surface-2 rounded-lg">
                    <div className={`p-3 rounded-lg ${
                      status.color === 'green' ? 'bg-succes-doux' :
                      status.color === 'orange' ? 'bg-action-doux' :
                      'bg-danger-doux'
                    }`}>
                      <Signal className={`w-5 h-5 ${
                        status.color === 'green' ? 'text-succes-texte' :
                        status.color === 'orange' ? 'text-lien' :
                        'text-danger-texte'
                      }`} />
                    </div>
                    <div className="flex-1">
                      <div className="flex items-start justify-between mb-2">
                        <div>
                          <p className="font-medium text-texte">{device.device_id}</p>
                          <p className="text-sm text-texte-2">{device.manufacturer} {device.model}</p>
                        </div>
                        <span className={`px-2 py-1 text-xs font-medium rounded-full ${
                          status.color === 'green' ? 'bg-succes-doux text-succes-texte' :
                          status.color === 'orange' ? 'bg-action-doux text-action-doux-texte' :
                          'bg-danger-doux text-danger-texte'
                        }`}>
                          {LIBELLE_ETAT[status.status] ?? status.status}
                        </span>
                      </div>
                      {latestGps && (
                        <div className="grid grid-cols-2 gap-2 text-sm">
                          <div>
                            <p className="text-texte-3">Position</p>
                            <p className="font-medium text-texte">
                              {`${latestGps.latitude.toFixed(5)}, ${latestGps.longitude.toFixed(5)}`}
                            </p>
                          </div>
                          <div>
                            <p className="text-texte-3">Vitesse</p>
                            <p className="font-medium text-texte">{latestGps.vitesse_kmh === null ? 'Non transmise' : `${latestGps.vitesse_kmh} km/h`}</p>
                          </div>
                          <div>
                            <p className="text-texte-3">Qualité</p>
                            <p className="font-medium text-texte">{libelleQualitePosition(latestGps)}</p>
                          </div>
                          <div>
                            <p className="text-texte-3">Heure de capture</p>
                            <p className="font-medium text-texte">
                              {new Date(latestGps.capture_le).toLocaleString('fr-FR')}
                            </p>
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                );
              })
            )}
          </div>
        </div>

        <div className="bg-surface rounded-xl shadow-sm border border-bordure p-6">
          <h3 className="text-lg font-semibold text-texte mb-4 flex items-center gap-2">
            <Droplet className="w-5 h-5 text-lien" />
            Capteurs Carburant
          </h3>
          <div className="space-y-3">
            {fuelDevices.length === 0 ? (
              <p className="text-sm text-texte-3 text-center py-8">Aucun capteur carburant configuré</p>
            ) : (
              fuelDevices.map((device) => {
                const status = getDeviceStatus(device);
                const latestFuel = fuelReadings.find(r => r.device_id === device.device_id);

                return (
                  <div key={device.id} className="flex items-start gap-4 p-4 bg-surface-2 rounded-lg">
                    <div className={`p-3 rounded-lg ${
                      status.color === 'green' ? 'bg-succes-doux' :
                      status.color === 'orange' ? 'bg-action-doux' :
                      'bg-danger-doux'
                    }`}>
                      <Activity className={`w-5 h-5 ${
                        status.color === 'green' ? 'text-succes-texte' :
                        status.color === 'orange' ? 'text-lien' :
                        'text-danger-texte'
                      }`} />
                    </div>
                    <div className="flex-1">
                      <div className="flex items-start justify-between mb-2">
                        <div>
                          <p className="font-medium text-texte">{device.device_id}</p>
                          <p className="text-sm text-texte-2">{device.manufacturer} {device.model}</p>
                        </div>
                        <span className={`px-2 py-1 text-xs font-medium rounded-full ${
                          status.color === 'green' ? 'bg-succes-doux text-succes-texte' :
                          status.color === 'orange' ? 'bg-action-doux text-action-doux-texte' :
                          'bg-danger-doux text-danger-texte'
                        }`}>
                          {LIBELLE_ETAT[status.status] ?? status.status}
                        </span>
                      </div>
                      {latestFuel && (
                        <div className="space-y-3">
                          <div>
                            <div className="flex items-center justify-between text-sm mb-1">
                              <span className="text-texte-2">Niveau carburant</span>
                              <span className="font-semibold text-texte">
                                {latestFuel.fuel_level_percentage?.toFixed(1) || 0}%
                              </span>
                            </div>
                            <div className="w-full h-2 bg-bordure rounded-full overflow-hidden">
                              <div
                                className={`h-full ${
                                  (latestFuel.fuel_level_percentage || 0) > 50 ? 'bg-green-500' :
                                  (latestFuel.fuel_level_percentage || 0) > 20 ? 'bg-orange-500' :
                                  'bg-red-500'
                                }`}
                                style={{ width: `${latestFuel.fuel_level_percentage || 0}%` }}
                              ></div>
                            </div>
                          </div>
                          <div className="grid grid-cols-2 gap-2 text-sm">
                            <div>
                              <p className="text-texte-3">Niveau</p>
                              <p className="font-medium text-texte">
                                {latestFuel.fuel_level_liters?.toFixed(1) || 0}L
                              </p>
                            </div>
                            <div>
                              <p className="text-texte-3">Capacité</p>
                              <p className="font-medium text-texte">
                                {latestFuel.tank_capacity_liters || 400}L
                              </p>
                            </div>
                          </div>
                          <div className="text-xs text-texte-3">
                            <Clock className="w-3 h-3 inline mr-1" />
                            {new Date(latestFuel.reading_timestamp).toLocaleString('fr-FR')}
                          </div>
                        </div>
                      )}
                    </div>
                  </div>
                );
              })
            )}
          </div>
        </div>
      </div>

      <div className="rounded-xl border border-bordure bg-surface-2 p-6 text-sm text-texte-2">
        <h3 className="text-base font-semibold text-texte mb-2">Lecture des valeurs</h3>
        <p>
          Chaque position porte son heure de capture et sa qualité ; l'état d'un boîtier est calculé sur sa dernière
          communication. Aucun niveau de batterie ni de signal GSM n'est reçu : ils ne sont pas affichés.
        </p>
      </div>
    </div>
  );
};
