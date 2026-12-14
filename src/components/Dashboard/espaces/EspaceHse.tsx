import { useMemo } from 'react';
import { ArrowRight, ClipboardCheck, ListTodo, ShieldAlert, ShieldCheck } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Etat, PanneauEspace } from './communs';
import { useLecture, type FiltresEspace } from './donnees';

// Espace « HSE et conformite » de la tour de controle (D-286) : evenements
// declares par categorie, controles HSEC realises (HSEC 1 prise de poste,
// HSEC 2 controle avant depart, HSEC 3 declarations ; HSEC 4 et 5 pas encore
// en service, lot R8), regle de securite et actions correctives ouvertes.
// Un controle non realise n'est jamais compte comme conforme.

const TYPES: Record<string, { libelle: string; couleur: string }> = {
  accident: { libelle: 'Accident', couleur: '#b91c1c' },
  presque_accident: { libelle: 'Presque-accident', couleur: '#d9942a' },
  blessure: { libelle: 'Blessure', couleur: '#d84b55' },
  environnement: { libelle: 'Environnement', couleur: '#0f9d8a' },
  materiel: { libelle: 'Matériel', couleur: '#2563eb' },
  securite: { libelle: 'Sécurité', couleur: '#7966c7' },
  autre: { libelle: 'Autre', couleur: '#64748b' },
  non_renseigne: { libelle: 'Type non renseigné', couleur: '#94a3b8' },
};

interface Incident { id: string; type: string | null; severity: string | null; statut: string; incident_time: string }
interface PrisePoste { id: string; decision: string }
interface ControleDepart { id: string; resultat: string }
interface Action { id: string; libelle: string; responsable: string; echeance: string; statut: string; incidents: { numero: string | null; type: string | null } | null }

const lireIncidents = (f: FiltresEspace) => {
  let q = supabase.from('incidents').select('id, type, severity, statut, incident_time').gte('incident_time', `${f.debut}T00:00:00Z`).lte('incident_time', `${f.fin}T23:59:59Z`).limit(5000);
  if (f.site) q = q.eq('site_id', f.site);
  if (f.engin) q = q.eq('vehicle_id', f.engin);
  return q;
};

export const EvenementsHse = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Incident>(() => lireIncidents(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const parType = useMemo(() => {
    const m = new Map<string, { total: number; ouverts: number }>();
    for (const x of l.lignes ?? []) {
      const cle = x.type ?? 'non_renseigne';
      const t = m.get(cle) ?? { total: 0, ouverts: 0 };
      t.total += 1; if (x.statut !== 'clos') t.ouverts += 1;
      m.set(cle, t);
    }
    return [...m.entries()].map(([type, v]) => ({ type, ...v })).sort((a, b) => b.total - a.total);
  }, [l.lignes]);
  const max = Math.max(1, ...parType.map((x) => x.total));
  return (
    <PanneauEspace titre="Événements HSE par catégorie" sousTitre="Événements déclarés sur la période (HSEC 3)" icone={<ShieldAlert className="h-5 w-5" />}
      action={<a href="#/incidents" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Incidents <ArrowRight className="h-4 w-4" /></a>}
      source="incidents (heure de l'événement dans la période) ; ouverts = non clos" heure={l.heure}>
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : parType }} vide={{ message: 'Aucun événement déclaré sur la période' }}>
        {(ts) => (
          <ul className="space-y-2.5 text-sm">
            {ts.map((t) => (
              <li key={t.type}>
                <div className="flex items-center justify-between gap-2"><span className="text-texte-2">{TYPES[t.type]?.libelle ?? t.type}</span>
                  <span className="tabular-nums"><b className="text-texte">{t.total}</b>{t.ouverts ? <span className="text-xs text-attention-texte"> · {t.ouverts} ouvert(s)</span> : null}</span></div>
                <div className="mt-1 h-2 overflow-hidden rounded-full bg-surface-2" aria-hidden="true"><div className="h-full rounded-full" style={{ width: `${(t.total / max) * 100}%`, backgroundColor: TYPES[t.type]?.couleur ?? '#64748b' }} /></div>
              </li>
            ))}
          </ul>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const ControlesHsec = ({ f }: { f: FiltresEspace }) => {
  const p = useLecture<PrisePoste>(() => {
    let q = supabase.from('hse_prises_poste').select('id, decision').gte('date_poste', f.debut).lte('date_poste', f.fin).is('remplace_id', null).limit(10000);
    if (f.site) q = q.eq('site_id', f.site);
    if (f.engin) q = q.eq('vehicle_id', f.engin);
    return q;
  }, [f.debut, f.fin, f.site, f.engin, f.relu]);
  const c = useLecture<ControleDepart>(() => {
    let q = supabase.from('controles_depart').select('id, resultat').gte('effectue_le', `${f.debut}T00:00:00Z`).lte('effectue_le', `${f.fin}T23:59:59Z`).limit(10000);
    if (f.engin) q = q.eq('vehicle_id', f.engin);
    return q;
  }, [f.debut, f.fin, f.engin, f.relu]);
  const i = useLecture<Incident>(() => lireIncidents(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const val = <T,>(l: { lignes: T[] | null | undefined }, texte: (ls: T[]) => string) => (l.lignes === undefined ? '…' : l.lignes === null ? 'Lecture impossible' : texte(l.lignes));
  const lignes: [string, string, string, boolean][] = [
    ['HSEC 1 · Aptitude à la prise de poste', val(p, (ls) => `${ls.length} contrôle(s), ${ls.filter((x) => x.decision === 'inapte').length} inapte(s)`), '#/prises-poste', true],
    ['HSEC 2 · Contrôle avant départ', val(c, (ls) => `${ls.length} contrôle(s), ${ls.filter((x) => x.resultat === 'non_conforme').length} non conforme(s)`), '#/controles-depart', true],
    ['HSEC 3 · Événements déclarés', val(i, (ls) => `${ls.length} déclaration(s)`), '#/incidents', true],
    ['HSEC 4 · Journal de shift', 'Pas encore en service (lot R8)', '', false],
    ['HSEC 5 · Actions et audit', 'Pas encore en service (lot R8)', '', false],
  ];
  return (
    <PanneauEspace titre="Contrôles HSEC" sousTitre="Réalisation des contrôles obligatoires, période choisie" icone={<ClipboardCheck className="h-5 w-5" />}
      source="hse_prises_poste (versions en vigueur), controles_depart, incidents" heure={p.heure}>
      <dl className="divide-y divide-bordure text-sm">
        {lignes.map(([libelle, v, vers, actif]) => (
          <div key={libelle} className="flex items-center justify-between gap-3 py-2">
            <dt className="text-texte-2">{libelle}</dt>
            <dd className={actif ? 'text-right font-semibold text-texte' : 'text-right text-texte-3'}>{actif ? <a href={vers} className="hover:underline">{v}</a> : v}</dd>
          </div>
        ))}
      </dl>
      <div className="mt-3 rounded-xl border border-attention/40 bg-attention-doux p-3 text-xs text-attention-texte">
        <b className="mb-1 flex items-center gap-1.5 text-sm"><ShieldCheck className="h-4 w-4" aria-hidden="true" />Règle de sécurité</b>
        Un contrôle obligatoire non réalisé ou un défaut critique n'est jamais assimilé à une conformité. Un blocage ne se lève que par une personne habilitée, et la levée est tracée.
      </div>
    </PanneauEspace>
  );
};

export const ActionsCorrectives = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Action>(() => supabase.from('actions_correctives').select('id, libelle, responsable, echeance, statut, incidents(numero, type)')
    .eq('statut', 'ouverte').order('echeance').limit(200), [f.relu]);
  const aujourdhui = new Date().toISOString().slice(0, 10);
  return (
    <PanneauEspace titre="Actions correctives à suivre" sousTitre="Ouvertes, par échéance ; responsable et retard" icone={<ListTodo className="h-5 w-5" />}
      action={<a href="#/incidents" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Tout voir <ArrowRight className="h-4 w-4" /></a>}
      source="actions_correctives ouvertes (instantané, toutes périodes)" heure={l.heure}>
      <Etat l={l} vide={{ message: 'Aucune action corrective ouverte' }}>
        {(ls) => (
          <div className="overflow-x-auto">
            <table className="w-full whitespace-nowrap text-sm" aria-label="Actions correctives ouvertes">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
                <th className="py-2 pr-3">Événement</th><th className="py-2 pr-3">Action</th><th className="py-2 pr-3">Responsable</th><th className="py-2 pr-3">Échéance</th><th className="py-2">Statut</th>
              </tr></thead>
              <tbody>
                {ls.slice(0, 8).map((a) => {
                  const retard = a.echeance < aujourdhui;
                  return (
                    <tr key={a.id} className="border-b border-bordure/60">
                      <td className="py-2 pr-3 font-mono text-xs text-texte-2">{a.incidents?.numero ?? '—'}{a.incidents?.type ? <span className="block font-sans text-[11px] text-texte-3">{TYPES[a.incidents.type]?.libelle ?? a.incidents.type}</span> : null}</td>
                      <td className="max-w-[18rem] truncate py-2 pr-3 text-texte" title={a.libelle}>{a.libelle}</td>
                      <td className="py-2 pr-3 text-texte-2">{a.responsable}</td>
                      <td className="py-2 pr-3 tabular-nums text-texte-2">{new Date(`${a.echeance}T00:00:00`).toLocaleDateString('fr-FR')}</td>
                      <td className="py-2">{retard ? <span className="rounded-full bg-danger-doux px-2 py-0.5 text-xs font-semibold text-danger-texte">En retard</span>
                        : <span className="rounded-full bg-info-doux px-2 py-0.5 text-xs font-semibold text-info-texte">En cours</span>}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
            {ls.length > 8 && <p className="mt-2 text-xs text-texte-3">{ls.length - 8} autre(s) action(s) ouverte(s) dans l'écran Incidents.</p>}
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};
