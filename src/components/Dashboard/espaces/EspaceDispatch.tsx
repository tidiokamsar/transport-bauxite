import { useMemo } from 'react';
import { ArrowRight, Route, Truck } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Etat, PanneauEspace } from './communs';
import { useLecture, type FiltresEspace } from './donnees';

// Espace « Dispatch et ressources » de la tour de controle (D-286) :
// equilibrage des files (rotations en cours par phase et par site de
// depart, a l'instant) et ressources (etat operationnel calcule des engins,
// eligibilite a l'affectation). Le systeme recommande, l'humain decide :
// toute affectation se fait dans Dispatch (decider_affectation).

const PHASES: { id: string; libelle: string; court: string; etats: string[]; couleur: string }[] = [
  { id: 'file', libelle: 'File au chargement', court: 'File', etats: ['AT_LOADING'], couleur: '#d9942a' },
  { id: 'chargement', libelle: 'En chargement', court: 'Chargement', etats: ['LOADING'], couleur: '#2563eb' },
  { id: 'pesee', libelle: 'Chargé, pesée départ', court: 'Pesée', etats: ['LOADED', 'WEIGHED_OUT'], couleur: '#7966c7' },
  { id: 'transit', libelle: 'En transit', court: 'Transit', etats: ['IN_TRANSIT'], couleur: '#0f9d8a' },
  { id: 'dechargement', libelle: 'Au déchargement', court: 'Déchargement', etats: ['AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'], couleur: '#16a34a' },
];
const EN_COURS = PHASES.flatMap((p) => p.etats);
const phaseDe = (etat: string) => PHASES.find((p) => p.etats.includes(etat))?.id ?? 'autre';

const ETATS_ENGIN: { id: string; libelle: string; couleur: string; eligible: boolean; motif: string }[] = [
  { id: 'disponible', libelle: 'Disponible', couleur: '#16a34a', eligible: true, motif: 'Affectable' },
  { id: 'en_mission', libelle: 'En mission', couleur: '#2563eb', eligible: false, motif: 'Rotation en cours' },
  { id: 'en_maintenance', libelle: 'En maintenance', couleur: '#d9942a', eligible: false, motif: 'Intervention ouverte' },
  { id: 'immobilise', libelle: 'Immobilisé', couleur: '#d84b55', eligible: false, motif: 'Immobilisation ouverte' },
  { id: 'suspendu', libelle: 'Suspendu', couleur: '#64748b', eligible: false, motif: 'Statut administratif' },
];

interface Voyage { id: string; etat: string; departure_site_id: string | null }
interface Site { id: string; name: string }
interface Engin { id: string; statut_operationnel: string }

export const FilesRotation = ({ f }: { f: FiltresEspace }) => {
  const v = useLecture<Voyage>(() => {
    let q = supabase.from('trips').select('id, etat, departure_site_id').in('etat', EN_COURS).limit(3000);
    if (f.site) q = q.or(`departure_site_id.eq.${f.site},arrival_site_id.eq.${f.site}`);
    if (f.engin) q = q.eq('vehicle_id', f.engin);
    return q;
  }, [f.site, f.engin, f.relu]);
  const s = useLecture<Site>(() => supabase.from('sites').select('id, name'), [f.relu]);
  const noms = useMemo(() => new Map((s.lignes ?? []).map((x) => [x.id, x.name])), [s.lignes]);
  const parPhase = useMemo(() => {
    const m = new Map<string, number>();
    for (const x of v.lignes ?? []) m.set(phaseDe(x.etat), (m.get(phaseDe(x.etat)) ?? 0) + 1);
    return m;
  }, [v.lignes]);
  const parSite = useMemo(() => {
    const m = new Map<string, Map<string, number>>();
    for (const x of v.lignes ?? []) {
      const cle = x.departure_site_id ?? '';
      const l = m.get(cle) ?? new Map<string, number>();
      l.set(phaseDe(x.etat), (l.get(phaseDe(x.etat)) ?? 0) + 1);
      m.set(cle, l);
    }
    return [...m.entries()].sort((a, b) => (noms.get(a[0]) ?? '').localeCompare(noms.get(b[0]) ?? ''));
  }, [v.lignes, noms]);
  return (
    <PanneauEspace titre="Équilibrage des files" sousTitre="Rotations en cours par phase, à l'instant" icone={<Route className="h-5 w-5" />}
      action={<a href="#/dispatch" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Dispatch <ArrowRight className="h-4 w-4" /></a>}
      source="trips en cours (état du cycle, D-089) ; instantané, la période ne s'applique pas" heure={v.heure}>
      <Etat l={v} vide={{ message: 'Aucune rotation en cours', detail: 'Les rotations naissent au Dispatch et avancent par les saisies du cycle.' }}>
        {() => (
          <div className="space-y-4">
            <ol className="grid grid-cols-2 gap-2 sm:grid-cols-5">
              {PHASES.map((p) => (
                <li key={p.id} className="rounded-xl border border-bordure bg-surface-2 p-3">
                  <span className="flex items-center gap-1.5 text-xs text-texte-2"><span className="h-2 w-2 rounded-full" style={{ backgroundColor: p.couleur }} aria-hidden="true" />{p.libelle}</span>
                  <b className="mt-1 block text-2xl tabular-nums text-texte">{parPhase.get(p.id) ?? 0}</b>
                </li>
              ))}
            </ol>
            <div className="overflow-x-auto">
              <table className="w-full whitespace-nowrap text-sm" aria-label="Rotations en cours par site de départ">
                <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
                  <th className="py-2 pr-3">Site de départ</th>{PHASES.map((p) => <th key={p.id} className="py-2 pr-3 text-right" title={p.libelle}>{p.court}</th>)}
                </tr></thead>
                <tbody>
                  {parSite.map(([site, l]) => (
                    <tr key={site} className="border-b border-bordure/60">
                      <td className="py-2 pr-3 font-semibold text-texte">{site ? noms.get(site) ?? 'Site hors liste' : 'Sans site de départ'}</td>
                      {PHASES.map((p) => <td key={p.id} className="py-2 pr-3 text-right tabular-nums">{l.get(p.id) ?? 0}</td>)}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p className="text-xs text-texte-3">Une file longue au chargement avec peu d'engins en transit signale un goulot au chargement ; l'arbitrage se fait au Dispatch.</p>
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const RessourcesEngins = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Engin>(() => {
    let q = supabase.from('v_vehicules').select('id, statut_operationnel').neq('statut_operationnel', 'reforme').limit(2000);
    if (f.site) q = q.eq('site_id', f.site);
    if (f.engin) q = q.eq('id', f.engin);
    return q;
  }, [f.site, f.engin, f.relu]);
  const comptes = useMemo(() => {
    const m = new Map<string, number>();
    for (const x of l.lignes ?? []) m.set(x.statut_operationnel, (m.get(x.statut_operationnel) ?? 0) + 1);
    return m;
  }, [l.lignes]);
  const total = (l.lignes ?? []).length;
  return (
    <PanneauEspace titre="Ressources et éligibilité" sousTitre="État calculé des engins, hors réformés" icone={<Truck className="h-5 w-5" />}
      action={<a href="#/vehicles" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Engins <ArrowRight className="h-4 w-4" /></a>}
      source="v_vehicules (état opérationnel calculé) ; instantané" heure={l.heure}>
      <Etat l={l} vide={{ message: 'Aucun engin déclaré' }}>
        {() => (
          <div className="space-y-3">
            <div className="flex h-3 overflow-hidden rounded-full bg-surface-2" role="img" aria-label="Répartition des engins par état">
              {ETATS_ENGIN.map((e) => (comptes.get(e.id) ? <div key={e.id} style={{ width: `${((comptes.get(e.id) ?? 0) / total) * 100}%`, backgroundColor: e.couleur }} title={`${e.libelle} : ${comptes.get(e.id)}`} /> : null))}
            </div>
            <table className="w-full text-sm" aria-label="Engins par état">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3"><th className="py-2">État</th><th className="py-2 text-right">Engins</th><th className="py-2 pl-3">Affectation</th></tr></thead>
              <tbody>
                {ETATS_ENGIN.map((e) => (
                  <tr key={e.id} className="border-b border-bordure/60">
                    <td className="py-2"><span className="inline-flex items-center gap-1.5"><span className="h-2 w-2 rounded-full" style={{ backgroundColor: e.couleur }} aria-hidden="true" />{e.libelle}</span></td>
                    <td className="py-2 text-right font-semibold tabular-nums">{comptes.get(e.id) ?? 0}</td>
                    <td className={`py-2 pl-3 text-xs ${e.eligible ? 'font-semibold text-succes-texte' : 'text-texte-3'}`}>{e.eligible ? 'Éligible' : `Non éligible : ${e.motif.toLowerCase()}`}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="text-xs text-texte-3">Le Dispatch vérifie aussi, au moment de l'affectation, le contrôle avant départ et l'aptitude du chauffeur ; un refus est motivé par le serveur.</p>
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};
