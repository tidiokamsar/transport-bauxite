import { useCallback, useEffect, useMemo, useState } from 'react';
import { CircleMarker, Polyline, Tooltip } from 'react-leaflet';
import { Download, History, Search } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { buildCSV } from '../../lib/exports';
import { CarteCommune } from '../Carte/CarteCommune';
import { COULEURS_DEFAUT, formaterDuree, formaterHeure, urlTuiles, LIBELLES_QUALITE } from '../Carte/carte';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { Verite } from '../ui/Verite';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { TexteErreur } from '../ui/Etats';

// Historique des trajets (D-158, lot 6) : segments reconstitues par le
// serveur (trajets_camion, trajet_positions, arrets_camion) sur les seules
// positions qualifiees ; un trou au-dela du seuil coupe le trajet (jamais
// d'interpolation). Distance estimee par PostGIS, marquee « estimée GPS »,
// jamais facturable (D-033, D-150). Relecture au curseur temporel, export CSV.
// Droits D-151 : sans lecture des positions, la reponse est vide.

interface Vehicule { id: string; registration: string }
interface Point {
  position_id: number; capture_le: string; recu_le: string; latitude: number; longitude: number; vitesse_kmh: number | null;
  cap_deg: number | null; precision_m: number | null; qualite: string; segment: number; arret: number | null;
}
interface Segment {
  segment: number; debut: string; fin: string; duree_s: number; nb_positions: number; distance_estimee_m: number;
  nature_distance: string; vitesse_max_kmh: number | null; nb_arrets: number; duree_arrets_s: number;
}
interface Arret { arret: number; segment: number; debut: string; fin: string; duree_s: number; latitude: number; longitude: number; nb_positions: number }

const CHAMP = 'mt-1 w-full rounded border border-bordure-forte px-3 py-2';
const TEINTES_SEGMENTS = ['#2563eb', '#16a34a', '#9333ea', '#ea580c', '#0891b2', '#be123c'];
const versLocal = (d: Date) => { const x = new Date(d); x.setMinutes(x.getMinutes() - x.getTimezoneOffset()); return x.toISOString().slice(0, 16); };
const km = (m: number) => `${(m / 1000).toLocaleString('fr-FR', { maximumFractionDigits: 2 })} km`;

export const RouteHistoryView = () => {
  const [vehicules, setVehicules] = useState<Vehicule[]>([]);
  const [camion, setCamion] = useState('');
  const [debut, setDebut] = useState(versLocal(new Date(Date.now() - 24 * 3600 * 1000)));
  const [fin, setFin] = useState(versLocal(new Date()));
  const [points, setPoints] = useState<Point[] | null>(null);
  const [segments, setSegments] = useState<Segment[]>([]);
  const [arrets, setArrets] = useState<Arret[]>([]);
  const [curseur, setCurseur] = useState(0);
  const [erreur, setErreur] = useState('');
  const [busy, setBusy] = useState(false);
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [tuilesServeur, setTuilesServeur] = useState<string | null>(null);

  useEffect(() => {
    (async () => {
      const [v, p] = await Promise.all([
        supabase.from('vehicles').select('id, registration').neq('status', 'sold').order('registration'),
        supabase.rpc('gps_parametres'),
      ]);
      setVehicules((v.data ?? []) as Vehicule[]);
      setTuilesServeur((p.data as { tuiles_url?: string | null } | null)?.tuiles_url ?? null);
      if (v.error) setErreur(v.error.message);
    })();
  }, []);

  const charger = useCallback(async () => {
    if (!camion || !debut || !fin) return;
    setBusy(true); setErreur('');
    const args = { p_vehicle: camion, p_debut: new Date(debut).toISOString(), p_fin: new Date(fin).toISOString() };
    const [p, s, a] = await Promise.all([
      supabase.rpc('trajet_positions', args), supabase.rpc('trajets_camion', args), supabase.rpc('arrets_camion', args),
    ]);
    setBusy(false);
    const err = p.error ?? s.error ?? a.error;
    if (err) { setErreur(err.message); setPoints(null); return; }
    setPoints((p.data ?? []) as Point[]);
    setSegments((s.data ?? []) as Segment[]);
    setArrets((a.data ?? []) as Arret[]);
    setCurseur(0);
    setLuLe(new Date());
  }, [camion, debut, fin]);

  const parSegment = useMemo(() => {
    const m = new Map<number, [number, number][]>();
    for (const p of points ?? []) m.set(p.segment, [...(m.get(p.segment) ?? []), [p.latitude, p.longitude]]);
    return [...m.entries()];
  }, [points]);
  const cadrage = useMemo(() => (points ?? []).map((p) => [p.latitude, p.longitude] as [number, number]), [points]);
  const courant = points?.[curseur] ?? null;
  const total = segments.reduce((s, x) => s + Number(x.distance_estimee_m), 0);
  const immat = vehicules.find((v) => v.id === camion)?.registration ?? '';

  const exporter = () => {
    if (!points?.length) return;
    const csv = buildCSV(points.map((p) => ({
      camion: immat, segment: p.segment, arret: p.arret ?? '', capture: p.capture_le, reception: p.recu_le, latitude: p.latitude, longitude: p.longitude,
      vitesse_kmh: p.vitesse_kmh ?? '', cap_deg: p.cap_deg ?? '', precision_m: p.precision_m ?? '', qualite: p.qualite,
    })));
    const lien = document.createElement('a');
    lien.href = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }));
    lien.download = `trajet-${immat || camion}-${debut.slice(0, 10)}.csv`;
    lien.click();
    URL.revokeObjectURL(lien.href);
  };

  return (
    <div className="space-y-4">
      <header>
        <h1 className="flex items-center gap-2 text-2xl font-bold text-texte"><History className="h-6 w-6" /> Historique des trajets</h1>
        <p className="text-sm text-texte-3">
          Trajets reconstitués par le serveur sur les positions qualifiées. Un trou de transmission coupe le trajet : rien n’est interpolé.
          La distance est une estimation GPS, jamais une base de facturation.
        </p>
      </header>

      <Panneau>
        <div role="form" aria-label="Recherche de trajet" className="grid gap-3 sm:grid-cols-4">
          <label className="text-sm">Camion *<select value={camion} onChange={(e) => setCamion(e.target.value)} className={CHAMP}>
            <option value="">Choisir</option>{vehicules.map((v) => <option key={v.id} value={v.id}>{v.registration}</option>)}</select></label>
          <label className="text-sm">Du *<input type="datetime-local" value={debut} onChange={(e) => setDebut(e.target.value)} className={CHAMP} /></label>
          <label className="text-sm">Au *<input type="datetime-local" value={fin} onChange={(e) => setFin(e.target.value)} className={CHAMP} /></label>
          <div className="flex items-end gap-2">
            <button type="button" disabled={busy || !camion} onClick={charger} className="inline-flex items-center gap-1 rounded-lg bg-action px-4 py-2 text-sm font-bold text-action-texte disabled:opacity-50">
              <Search className="h-4 w-4" /> Afficher</button>
            <button type="button" disabled={!points?.length} onClick={exporter} className="inline-flex items-center gap-1 rounded-lg border border-bordure-forte px-3 py-2 text-sm disabled:opacity-50">
              <Download className="h-4 w-4" /> CSV</button>
          </div>
        </div>
      </Panneau>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}

      {points === null ? <SansDonnees message="Choisissez un camion et une période" /> : points.length === 0 ? (
        <SansDonnees message="Sans données" detail="Aucune position qualifiée sur la période, ou positions non visibles pour votre rôle (D-151)." />
      ) : (
        <>
          <div className="grid gap-4 xl:grid-cols-3">
            <div className="h-[460px] xl:col-span-2">
              <CarteCommune positions={[]} couleurs={COULEURS_DEFAUT} tuilesUrl={urlTuiles(tuilesServeur, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined)}
                cadrage={cadrage} centre={courant ? [courant.latitude, courant.longitude] : null}>
                {parSegment.map(([seg, pts]) => <Polyline key={seg} positions={pts} pathOptions={{ color: TEINTES_SEGMENTS[(seg - 1) % TEINTES_SEGMENTS.length], weight: 4 }} />)}
                {arrets.map((a) => (
                  <CircleMarker key={a.arret} center={[a.latitude, a.longitude]} radius={7} pathOptions={{ color: '#ea580c', fillOpacity: 0.7 }}>
                    <Tooltip>Arrêt {a.arret} · {formaterDuree(a.duree_s)} · {formaterHeure(a.debut)}</Tooltip>
                  </CircleMarker>
                ))}
                {courant && <CircleMarker center={[courant.latitude, courant.longitude]} radius={9} pathOptions={{ color: '#111827', fillColor: '#facc15', fillOpacity: 1 }} />}
              </CarteCommune>
            </div>
            <Panneau titre="Relecture">
              <label className="block text-sm">Position {curseur + 1} / {points.length}
                <input aria-label="Curseur temporel" type="range" min={0} max={points.length - 1} value={curseur} onChange={(e) => setCurseur(Number(e.target.value))} className="mt-2 w-full" />
              </label>
              {courant && (
                <dl className="mt-3 grid grid-cols-2 gap-x-3 gap-y-1 text-sm">
                  <dt className="text-texte-3">Capture</dt><dd>{formaterHeure(courant.capture_le)}</dd>
                  <dt className="text-texte-3">Réception</dt><dd>{formaterHeure(courant.recu_le)}</dd>
                  <dt className="text-texte-3">Vitesse</dt><dd>{courant.vitesse_kmh === null ? 'non fournie' : `${courant.vitesse_kmh} km/h`}</dd>
                  <dt className="text-texte-3">Précision</dt><dd>{courant.precision_m === null ? 'non fournie' : `${courant.precision_m} m`}</dd>
                  <dt className="text-texte-3">Qualité</dt><dd>{LIBELLES_QUALITE[courant.qualite] ?? courant.qualite}</dd>
                  <dt className="text-texte-3">Segment</dt><dd>{courant.segment}{courant.arret ? ` · arrêt ${courant.arret}` : ''}</dd>
                </dl>
              )}
              <p className="mt-4 text-sm">Distance totale estimée GPS : <Verite niveau="estime" source="positions_gps"><b>{km(total)}</b></Verite></p>
            </Panneau>
          </div>

          <Panneau titre={`Segments (${segments.length})`}>
            <div className="overflow-x-auto"><table className={TABLEAU}>
              <thead><tr className="border-b text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Segment</th><th className={ENTETE_COLONNE}>Début</th><th className={ENTETE_COLONNE}>Fin</th><th className={ENTETE_COLONNE}>Durée</th>
                <th className={ENTETE_COLONNE}>Positions</th><th className={ENTETE_COLONNE}>Distance estimée GPS</th><th className={ENTETE_COLONNE}>Vitesse max fournie</th><th className={ENTETE_COLONNE}>Arrêts</th>
              </tr></thead>
              <tbody>{segments.map((s) => (
                <tr key={s.segment} className={LIGNE_TABLEAU}>
                  <td className={CELLULE}><span className="mr-2 inline-block h-2 w-4 rounded" style={{ background: TEINTES_SEGMENTS[(s.segment - 1) % TEINTES_SEGMENTS.length] }} />{s.segment}</td>
                  <td className={`${CELLULE} text-xs`}>{formaterHeure(s.debut)}</td><td className={`${CELLULE} text-xs`}>{formaterHeure(s.fin)}</td>
                  <td className={CELLULE}>{formaterDuree(s.duree_s)}</td><td className={CELLULE}>{s.nb_positions}</td>
                  <td className={CELLULE}><Verite niveau="estime" source="positions_gps">{km(Number(s.distance_estimee_m))}</Verite></td>
                  <td className={CELLULE}>{s.vitesse_max_kmh === null ? 'non fournie' : `${s.vitesse_max_kmh} km/h`}</td>
                  <td className={CELLULE}>{s.nb_arrets} ({formaterDuree(s.duree_arrets_s)})</td>
                </tr>))}
              </tbody>
            </table></div>
            <Provenance source="trajets_camion, trajet_positions, arrets_camion (positions_gps qualifiées ; seuils gps_trajet_coupure_minutes, gps_arret_minimum_minutes, gps_arret_kmh)" heure={luLe} />
          </Panneau>
        </>
      )}
    </div>
  );
};
