import { useMemo } from 'react';
import { AlertTriangle, ArrowRight, Wrench } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Etat, PanneauEspace } from './communs';
import { nombre, useLecture, type FiltresEspace } from './donnees';

// Espace « Flotte et maintenance » de la tour de controle (D-286) : causes
// d'immobilisation en heures d'arret sur la periode (immobilisations non
// annulees, bornees a la periode) et equipements qui demandent une action
// (etat calcule par v_vehicules, immobilisation ouverte la plus ancienne).

const CAUSES: Record<string, { libelle: string; couleur: string }> = {
  panne: { libelle: 'Panne', couleur: '#d84b55' },
  maintenance_planifiee: { libelle: 'Maintenance planifiée', couleur: '#2563eb' },
  pneumatique: { libelle: 'Pneumatique', couleur: '#7966c7' },
  accident: { libelle: 'Accident', couleur: '#b91c1c' },
  attente_piece: { libelle: 'Attente de pièce', couleur: '#d9942a' },
  autre: { libelle: 'Autre', couleur: '#64748b' },
};
const ETATS_ACTION: Record<string, string> = { immobilise: 'Immobilisé', en_maintenance: 'En maintenance', suspendu: 'Suspendu' };

interface Immo { id: string; vehicle_id: string; debut: string; fin: string | null; cause: string; imputation: string; statut: string; description: string }
interface Vehicule { id: string; registration: string; statut_operationnel: string; site_id: string | null }

const lireImmos = (f: FiltresEspace) => {
  let q = supabase.from('immobilisations').select('id, vehicle_id, debut, fin, cause, imputation, statut, description')
    .neq('statut', 'annulee').lte('debut', `${f.fin}T23:59:59Z`).or(`fin.is.null,fin.gte.${f.debut}T00:00:00Z`).limit(5000);
  if (f.engin) q = q.eq('vehicle_id', f.engin);
  return q;
};

export const CausesImmobilisation = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Immo>(() => lireImmos(f), [f.debut, f.fin, f.engin, f.relu]);
  const causes = useMemo(() => {
    const borneDebut = new Date(`${f.debut}T00:00:00Z`).getTime();
    const borneFin = Math.min(Date.now(), new Date(`${f.fin}T23:59:59Z`).getTime());
    const m = new Map<string, { heures: number; nombre: number }>();
    for (const x of l.lignes ?? []) {
      const d = Math.max(borneDebut, new Date(x.debut).getTime());
      const e = Math.min(borneFin, x.fin ? new Date(x.fin).getTime() : borneFin);
      const h = Math.max(0, (e - d) / 3600000);
      const c = m.get(x.cause) ?? { heures: 0, nombre: 0 };
      c.heures += h; c.nombre += 1;
      m.set(x.cause, c);
    }
    return [...m.entries()].map(([cause, v]) => ({ cause, ...v })).sort((a, b) => b.heures - a.heures);
  }, [l.lignes, f.debut, f.fin]);
  const total = causes.reduce((s, c) => s + c.heures, 0);
  return (
    <PanneauEspace titre="Causes d'immobilisation" sousTitre="Heures d'arrêt qualifiées, bornées à la période" icone={<Wrench className="h-5 w-5" />}
      action={<a href="#/immobilisations" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Immobilisations <ArrowRight className="h-4 w-4" /></a>}
      source="immobilisations non annulées (déclaration FIMM validée) ; durée = recouvrement avec la période, jusqu'à maintenant si ouverte" heure={l.heure}>
      {f.site && <p className="mb-2 text-xs text-attention-texte">Filtre site non appliqué : une immobilisation porte sur un engin, pas sur un site.</p>}
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : causes }} vide={{ message: "Aucune immobilisation sur la période" }}>
        {(cs) => (
          <table className="w-full text-sm" aria-label="Causes d'immobilisation">
            <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3"><th className="py-2">Cause</th><th className="py-2 text-right">Arrêts</th><th className="py-2 text-right">Durée</th><th className="py-2 pl-3">Part</th></tr></thead>
            <tbody>
              {cs.map((c) => {
                const pct = total > 0 ? (c.heures / total) * 100 : 0;
                return (
                  <tr key={c.cause} className="border-b border-bordure/60">
                    <td className="py-2">{CAUSES[c.cause]?.libelle ?? c.cause}</td>
                    <td className="py-2 text-right tabular-nums">{c.nombre}</td>
                    <td className="py-2 text-right font-semibold tabular-nums">{nombre(c.heures, 1)} h</td>
                    <td className="py-2 pl-3"><div className="flex items-center gap-2"><div className="h-1.5 w-24 overflow-hidden rounded-full bg-surface-2"><div className="h-full rounded-full" style={{ width: `${pct}%`, backgroundColor: CAUSES[c.cause]?.couleur ?? '#64748b' }} /></div><span className="text-xs tabular-nums text-texte-2">{nombre(pct, 1)} %</span></div></td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const EquipementsAction = ({ f }: { f: FiltresEspace }) => {
  const v = useLecture<Vehicule>(() => {
    let q = supabase.from('v_vehicules').select('id, registration, statut_operationnel, site_id').in('statut_operationnel', Object.keys(ETATS_ACTION)).limit(500);
    if (f.site) q = q.eq('site_id', f.site);
    if (f.engin) q = q.eq('id', f.engin);
    return q;
  }, [f.site, f.engin, f.relu]);
  const o = useLecture<Immo>(() => supabase.from('immobilisations').select('id, vehicle_id, debut, fin, cause, imputation, statut, description').eq('statut', 'ouverte').order('debut').limit(1000), [f.relu]);
  const ouvertes = useMemo(() => {
    const m = new Map<string, Immo>();
    for (const x of o.lignes ?? []) if (!m.has(x.vehicle_id)) m.set(x.vehicle_id, x);
    return m;
  }, [o.lignes]);
  const depuis = (d: string) => {
    const h = (Date.now() - new Date(d).getTime()) / 3600000;
    return h < 48 ? `${nombre(h)} h` : `${nombre(h / 24)} j`;
  };
  return (
    <PanneauEspace titre="Équipements nécessitant une action" sousTitre="État calculé à l'instant ; motif : immobilisation ouverte" icone={<AlertTriangle className="h-5 w-5" />}
      source="v_vehicules (état opérationnel calculé) et immobilisations ouvertes" heure={v.heure}>
      <Etat l={v} vide={{ message: 'Aucun engin immobilisé, en maintenance ou suspendu', detail: 'État présent du parc, hors réformés.' }}>
        {(ls) => (
          <div className="overflow-x-auto">
            <table className="w-full whitespace-nowrap text-sm" aria-label="Équipements nécessitant une action">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
                <th className="py-2 pr-3">Équipement</th><th className="py-2 pr-3">État calculé</th><th className="py-2 pr-3">Motif</th><th className="py-2 pr-3">Depuis</th><th className="py-2 pr-3">Imputation</th><th className="py-2">Action attendue</th>
              </tr></thead>
              <tbody>
                {ls.map((x) => {
                  const im = ouvertes.get(x.id);
                  return (
                    <tr key={x.id} className="border-b border-bordure/60">
                      <td className="py-2 pr-3 font-semibold text-texte">{x.registration}</td>
                      <td className="py-2 pr-3"><span className={`rounded-full px-2 py-0.5 text-xs font-semibold ${x.statut_operationnel === 'immobilise' ? 'bg-danger-doux text-danger-texte' : 'bg-attention-doux text-attention-texte'}`}>{ETATS_ACTION[x.statut_operationnel] ?? x.statut_operationnel}</span></td>
                      <td className="max-w-[16rem] truncate py-2 pr-3 text-texte-2" title={im?.description}>{im ? `${CAUSES[im.cause]?.libelle ?? im.cause} : ${im.description}` : 'Sans immobilisation ouverte'}</td>
                      <td className="py-2 pr-3 tabular-nums text-texte-2">{im ? depuis(im.debut) : '—'}</td>
                      <td className="py-2 pr-3 text-texte-2">{im ? (im.imputation === 'loueur' ? 'Loueur' : im.imputation === 'exploitant' ? 'Exploitant' : 'À déterminer') : '—'}</td>
                      <td className="py-2"><a href={im ? `#/immobilisations` : `#/vehicles`} className="text-sm font-semibold text-lien hover:underline">{im ? 'Suivre la reprise' : 'Vérifier le statut'}</a></td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};
