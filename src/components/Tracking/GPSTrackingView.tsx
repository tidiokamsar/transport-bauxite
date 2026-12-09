import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { MapPinned, RefreshCw, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { CarteCommune } from '../Carte/CarteCommune';
import {
  COULEURS_DEFAUT, LIBELLES_ETAT_GPS, LIBELLES_FRAICHEUR, LIBELLES_QUALITE, LIBELLES_STATUT_FLOTTE, fusionnerCouleurs, formaterAge, formaterCap, formaterHeure,
  libelleEtatOperationnel, urlTuiles, type CouleursCarte, type EtatGps, type PositionCamion,
} from '../Carte/carte';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { routeDetail, routeListe } from '../ui/routeur';

// Suivi GPS (D-156, CDC 7) : derniere position par camion lue dans
// v_dernieres_positions (droits D-151 : exploitation, direction,
// administrateur ; perimetre du camion). Age et fraicheur sur l'heure de
// CAPTURE, seuils du serveur ; une position au-dela du seuil n'est jamais
// presentee comme actuelle. Aucune valeur inventee : cap, vitesse ou
// precision absents sont affiches comme tels. Rafraichissement periodique
// (Realtime retire, D-016 ; A11), cadence du serveur.

const ETATS: EtatGps[] = ['mouvement', 'arret', 'ancienne', 'non_qualifiee', 'anomalie'];
const TEINTE_FRAICHEUR = { recente: 'vert', ancienne: 'orange', hors_ligne: 'gris' } as const;

interface Parametres {
  fraicheur_recente_s: number;
  fraicheur_hors_ligne_s: number;
  rafraichissement_s: number;
  tuiles_url: string | null;
  couleurs: Record<string, unknown>;
}

const nombre = (v: number | null, unite: string, decimales = 0) => (v === null || v === undefined ? 'non fournie' : `${Number(v).toFixed(decimales)} ${unite}`);

export const GPSTrackingView = () => {
  const [positions, setPositions] = useState<PositionCamion[] | null>(null);
  const [parametres, setParametres] = useState<Parametres | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);
  const [selection, setSelection] = useState<string | null>(null);
  const [filtre, setFiltre] = useState<EtatGps | 'tous'>('tous');
  const [auto, setAuto] = useState(true);

  const charger = useCallback(async () => {
    const [p, v] = await Promise.all([
      supabase.rpc('gps_parametres'),
      supabase.from('v_dernieres_positions').select('*').order('immatriculation'),
    ]);
    if (p.error || v.error) {
      setErreur((p.error ?? v.error)?.message ?? 'Lecture impossible');
      return;
    }
    setErreur('');
    setParametres(p.data as Parametres);
    setPositions((v.data ?? []) as PositionCamion[]);
    setLuLe(new Date());
  }, []);

  useEffect(() => { charger(); }, [charger]);
  const cadence = Math.max(10, parametres?.rafraichissement_s ?? 30);
  useEffect(() => {
    if (!auto) return undefined;
    const t = setInterval(charger, cadence * 1000);
    return () => clearInterval(t);
  }, [auto, cadence, charger]);

  const couleurs: CouleursCarte = useMemo(() => (parametres ? fusionnerCouleurs(parametres.couleurs) : COULEURS_DEFAUT), [parametres]);
  const tuiles = urlTuiles(parametres?.tuiles_url, import.meta.env.VITE_CARTE_TUILES_URL as string | undefined);
  const visibles = (positions ?? []).filter((p) => filtre === 'tous' || p.etat_gps === filtre);
  const choisi = (positions ?? []).find((p) => p.vehicle_id === selection) ?? null;
  const compte = (e: EtatGps) => (positions ?? []).filter((p) => p.etat_gps === e).length;

  return (
    <div className="space-y-4">
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="flex items-center gap-2 text-2xl font-bold text-texte"><MapPinned className="h-6 w-6" /> Suivi GPS</h1>
          <p className="text-sm text-texte-3">
            Dernière position connue de chaque camion. « Récente » : capturée il y a moins de {parametres?.fraicheur_recente_s ?? '…'} s ;
            au-delà de {parametres?.fraicheur_hors_ligne_s ?? '…'} s, le terminal est considéré hors ligne.
          </p>
        </div>
        <div className="flex items-center gap-2">
          <label className="flex items-center gap-2 text-sm text-texte-2">
            <input type="checkbox" checked={auto} onChange={(e) => setAuto(e.target.checked)} /> Relire toutes les {cadence} s
          </label>
          <button type="button" onClick={charger} className="inline-flex items-center gap-1 rounded-lg border border-bordure-forte px-3 py-1.5 text-sm hover:bg-surface-2">
            <RefreshCw className="h-4 w-4" /> Relire
          </button>
        </div>
      </header>

      {erreur && <div className="rounded-xl border border-danger-point/30 bg-danger-doux p-3 text-sm text-danger-texte">Lecture impossible : {erreur}</div>}

      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={() => setFiltre('tous')}
          className={`rounded-full border px-3 py-1 text-sm ${filtre === 'tous' ? 'border-action bg-action text-action-texte' : 'border-bordure-forte'}`}>
          Tous ({positions?.length ?? 0})
        </button>
        {ETATS.map((e) => (
          <button key={e} type="button" onClick={() => setFiltre(e)} title={LIBELLES_ETAT_GPS[e]}
            className={`inline-flex items-center gap-2 rounded-full border px-3 py-1 text-sm ${filtre === e ? 'border-stone-800' : 'border-bordure-forte'}`}>
            <span className="h-3 w-3 rounded-full" style={{ backgroundColor: couleurs[e] }} />
            {LIBELLES_ETAT_GPS[e]} ({compte(e)})
          </button>
        ))}
      </div>

      <div className="grid gap-4 lg:grid-cols-3">
        <div className="h-[520px] lg:col-span-2">
          {positions === null && !erreur ? (
            <div className="flex h-full items-center justify-center rounded-xl border border-bordure text-sm text-texte-3">Chargement…</div>
          ) : (
            <div className="relative h-full">
              <CarteCommune positions={visibles} couleurs={couleurs} tuilesUrl={tuiles} selection={selection} onSelection={setSelection} zonesValidees />
              {positions && positions.length === 0 && (
                <div className="pointer-events-none absolute inset-x-3 bottom-3 z-[400] rounded-lg bg-surface/90 p-3 shadow">
                  <SansDonnees message="Sans données" detail="Aucune position reçue : aucune tablette ou aucun boîtier en service, ou aucun camion visible dans vos sites autorisés." />
                </div>
              )}
            </div>
          )}
        </div>
        <Panneau titre={choisi ? choisi.immatriculation : 'Camions'}
          action={choisi && <button type="button" onClick={() => setSelection(null)} aria-label="Fermer la fiche"><X className="h-4 w-4" /></button>}>
          {choisi ? <FicheCamion p={choisi} couleurs={couleurs} /> : (
            <ul className="max-h-[440px] divide-y divide-bordure overflow-y-auto text-sm">
              {visibles.length === 0 && <li className="py-3 text-texte-3">Sans données</li>}
              {visibles.map((p) => (
                <li key={p.vehicle_id}>
                  <button type="button" onClick={() => setSelection(p.vehicle_id)} className="flex w-full items-center justify-between gap-2 py-2 text-left hover:bg-surface-2">
                    <span className="flex items-center gap-2">
                      <span className="h-3 w-3 rounded-full" style={{ backgroundColor: couleurs[p.etat_gps] }} />
                      <span className="font-medium">{p.immatriculation}</span>
                    </span>
                    <span className="text-xs text-texte-3">{formaterAge(p.age_s)}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </Panneau>
      </div>
      <Provenance source="v_dernieres_positions (positions_gps, heure de capture), seuils gps_fraicheur_*" heure={luLe} />
    </div>
  );
};

const Ligne = ({ libelle, children }: { libelle: string; children: ReactNode }) => (
  <div className="flex justify-between gap-3 py-1"><dt className="text-texte-3">{libelle}</dt><dd className="text-right font-medium text-texte">{children}</dd></div>
);

// Fiche contextuelle (CDC 7.2).
const FicheCamion = ({ p, couleurs }: { p: PositionCamion; couleurs: CouleursCarte }) => (
  <div className="space-y-3 text-sm">
    <div className="flex flex-wrap items-center gap-2">
      <span className="inline-flex items-center gap-1 rounded-full px-2 py-0.5 text-xs text-white" style={{ backgroundColor: couleurs[p.etat_gps] }}>
        {LIBELLES_ETAT_GPS[p.etat_gps]}
      </span>
      <Puce teinte={TEINTE_FRAICHEUR[p.fraicheur]}>{LIBELLES_FRAICHEUR[p.fraicheur]} · {formaterAge(p.age_s)}</Puce>
    </div>
    {!p.est_actuelle && (
      <p className="rounded-lg bg-surface-2 p-2 text-xs text-texte-2">Dernière position connue, pas une position actuelle.</p>
    )}
    <dl className="divide-y divide-bordure">
      <Ligne libelle="Chauffeur">{p.chauffeur_nom ?? 'aucun service ouvert'}</Ligne>
      <Ligne libelle="Shift">{p.poste_libelle ?? '—'}{p.service_en_cours === false && p.service_id ? ' (service clos)' : ''}</Ligne>
      <Ligne libelle="Site">{p.site_nom ?? '—'}</Ligne>
      <Ligne libelle="Rotation">{p.trip_reference ? `${p.trip_reference} (${p.trip_etat})` : 'aucune en cours'}</Ligne>
      <Ligne libelle="Vitesse">{nombre(p.vitesse_kmh, 'km/h', 1)}</Ligne>
      <Ligne libelle="Cap">{formaterCap(p.cap_deg)}</Ligne>
      <Ligne libelle="Précision">{nombre(p.precision_m, 'm', 1)}</Ligne>
      <Ligne libelle="Capturée le">{formaterHeure(p.capture_le)}</Ligne>
      <Ligne libelle="Reçue le">{formaterHeure(p.recu_le)}</Ligne>
      <Ligne libelle="Qualité">{LIBELLES_QUALITE[p.qualite] ?? p.qualite}{p.motifs_qualite.length ? ` (${p.motifs_qualite.join(', ')})` : ''}</Ligne>
      <Ligne libelle="Source">{p.source}{p.appareil_identifiant ? ` · ${p.appareil_identifiant}` : ''}</Ligne>
      <Ligne libelle="Terminal">
        {p.appareil_statut ?? '—'}
        {p.appareil_batterie !== null ? ` · batterie ${p.appareil_batterie} %` : ''}
        {p.appareil_derniere_communication ? ` · vu ${formaterHeure(p.appareil_derniere_communication)}` : ''}
      </Ligne>
      {/* D-277 : etat calcule par le serveur ; le statut administratif de la flotte est une autre information. */}
      <Ligne libelle="État opérationnel">{libelleEtatOperationnel(p.etat_operationnel)}</Ligne>
      <Ligne libelle="Statut flotte">{p.statut_flotte ? LIBELLES_STATUT_FLOTTE[p.statut_flotte] ?? p.statut_flotte : 'non renseigné'}</Ligne>
    </dl>
    <div className="flex flex-wrap gap-2 text-xs">
      <a className="rounded-lg border border-bordure-forte px-2 py-1 hover:bg-surface-2" href={routeDetail('vehicles', p.vehicle_id)}>Fiche camion</a>
      {p.trip_id && <a className="rounded-lg border border-bordure-forte px-2 py-1 hover:bg-surface-2" href={routeDetail('trips', p.trip_id)}>Voyage</a>}
      <a className="rounded-lg border border-bordure-forte px-2 py-1 hover:bg-surface-2" href={routeListe('route-history')}>Historique GPS</a>
      <a className="rounded-lg border border-bordure-forte px-2 py-1 hover:bg-surface-2" href={routeListe('incidents')}>Incidents</a>
      <a className="rounded-lg border border-bordure-forte px-2 py-1 hover:bg-surface-2" href={routeListe('maintenance')}>Maintenance</a>
    </div>
  </div>
);
