import { useMemo } from 'react';
import { ArrowRight, Landmark, PieChart } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Etat, PanneauEspace } from './communs';
import { nombre, useLecture, type FiltresEspace } from './donnees';

// Espace « Performance economique » de la tour de controle (D-286) :
// structure des couts enregistres et facturation CBG nette des avoirs face
// aux encaissements, sur la periode. Chaque montant reste dans sa devise
// (D-284) : jamais d'addition entre devises, jamais de devise supposee.

interface Cout { amount: number; devise: string | null; cost_categories: { name: string } | null }
interface Facture { type: 'facture' | 'avoir'; devise: string; montant_ttc: number }
interface Encaissement { montant: number; factures: { devise: string } | null }

const COULEURS = ['#2563eb', '#d9942a', '#7966c7', '#0f9d8a', '#d84b55', '#64748b', '#16a34a', '#b45309'];

export const StructureCouts = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Cout>(() => {
    let q = supabase.from('costs').select('amount, devise, cost_categories(name)').eq('statut', 'enregistre').gte('date', f.debut).lte('date', f.fin).limit(10000);
    if (f.site) q = q.eq('site_id', f.site);
    return q;
  }, [f.debut, f.fin, f.site, f.relu]);
  const parDevise = useMemo(() => {
    const m = new Map<string, Map<string, number>>();
    for (const c of l.lignes ?? []) {
      const d = c.devise ?? 'devise non renseignée';
      const cats = m.get(d) ?? new Map<string, number>();
      const cat = c.cost_categories?.name ?? 'Sans catégorie';
      cats.set(cat, (cats.get(cat) ?? 0) + Number(c.amount));
      m.set(d, cats);
    }
    return [...m.entries()].map(([devise, cats]) => ({ devise, total: [...cats.values()].reduce((s, x) => s + x, 0), cats: [...cats.entries()].sort((a, b) => b[1] - a[1]) }));
  }, [l.lignes]);
  return (
    <PanneauEspace titre="Structure des coûts" sousTitre="Dépenses enregistrées, par devise puis par catégorie" icone={<PieChart className="h-5 w-5" />}
      action={<a href="#/costs" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Coûts <ArrowRight className="h-4 w-4" /></a>}
      source="costs non annulés (date dans la période) ; montants saisis TTC" heure={l.heure}>
      {f.engin && <p className="mb-2 text-xs text-attention-texte">Filtre engin non appliqué : la structure porte sur toutes les dépenses du périmètre.</p>}
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : parDevise }} vide={{ message: 'Aucune dépense enregistrée sur la période' }}>
        {(ds) => (
          <div className="space-y-4">
            {ds.map((d) => (
              <div key={d.devise}>
                <p className="mb-1.5 flex items-baseline justify-between text-sm"><b className="text-texte">{d.devise}</b><span className="tabular-nums text-texte-2">Total {nombre(d.total)} {d.devise.length === 3 ? d.devise : ''}</span></p>
                <div className="flex h-3 overflow-hidden rounded-full bg-surface-2" aria-hidden="true">
                  {d.cats.map(([cat, v], i) => <div key={cat} style={{ width: `${d.total > 0 ? (v / d.total) * 100 : 0}%`, backgroundColor: COULEURS[i % COULEURS.length] }} title={`${cat} : ${nombre(v)}`} />)}
                </div>
                <ul className="mt-2 grid gap-1 text-xs sm:grid-cols-2">
                  {d.cats.map(([cat, v], i) => (
                    <li key={cat} className="flex items-center justify-between gap-2">
                      <span className="inline-flex items-center gap-1.5 text-texte-2"><span className="h-2 w-2 rounded-sm" style={{ backgroundColor: COULEURS[i % COULEURS.length] }} aria-hidden="true" />{cat}</span>
                      <span className="tabular-nums">{nombre(v)} · {d.total > 0 ? nombre((v / d.total) * 100, 1) : '0'} %</span>
                    </li>
                  ))}
                </ul>
              </div>
            ))}
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const FacturationEncaissement = ({ f }: { f: FiltresEspace }) => {
  const fa = useLecture<Facture>(() => supabase.from('factures').select('type, devise, montant_ttc').eq('statut', 'emise')
    .gte('date_emission', f.debut).lte('date_emission', f.fin).limit(5000), [f.debut, f.fin, f.relu]);
  const en = useLecture<Encaissement>(() => supabase.from('encaissements').select('montant, factures(devise)')
    .gte('date_encaissement', f.debut).lte('date_encaissement', f.fin).limit(5000), [f.debut, f.fin, f.relu]);
  const lignes = useMemo(() => {
    if (!fa.lignes || !en.lignes) return null;
    const m = new Map<string, { factures: number; avoirs: number; encaisse: number }>();
    const prendre = (d: string) => m.get(d) ?? { factures: 0, avoirs: 0, encaisse: 0 };
    for (const x of fa.lignes) {
      const v = prendre(x.devise);
      if (x.type === 'avoir') v.avoirs += Math.abs(Number(x.montant_ttc)); else v.factures += Number(x.montant_ttc);
      m.set(x.devise, v);
    }
    for (const x of en.lignes) {
      const d = x.factures?.devise ?? 'devise inconnue';
      const v = prendre(d); v.encaisse += Number(x.montant); m.set(d, v);
    }
    return [...m.entries()].map(([devise, v]) => ({ devise, ...v }));
  }, [fa.lignes, en.lignes]);
  const etat = { lignes: fa.lignes === undefined || en.lignes === undefined ? undefined : fa.lignes === null || en.lignes === null ? null : lignes, erreur: fa.erreur || en.erreur, heure: fa.heure };
  return (
    <PanneauEspace titre="Facturation CBG et encaissements" sousTitre="Factures émises nettes des avoirs, encaissements reçus, par devise" icone={<Landmark className="h-5 w-5" />}
      action={<a href="#/invoices" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Facturation <ArrowRight className="h-4 w-4" /></a>}
      source="factures émises (date d'émission) et encaissements (date d'encaissement) de la période ; TTC" heure={fa.heure}>
      {(f.site || f.engin) && <p className="mb-2 text-xs text-attention-texte">Filtres site et engin non appliqués : une facture porte sur un contrat et une période.</p>}
      <Etat l={etat} vide={{ message: 'Aucune facture émise ni encaissement sur la période', detail: 'Une facture naît d\'une réconciliation clôturée, signée par la direction puis émise.' }}>
        {(ls) => (
          <table className="w-full whitespace-nowrap text-sm" aria-label="Facturation et encaissements par devise">
            <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
              <th className="py-2 pr-3">Devise</th><th className="py-2 pr-3 text-right">Factures émises</th><th className="py-2 pr-3 text-right">Avoirs</th><th className="py-2 pr-3 text-right">Net facturé</th><th className="py-2 text-right">Encaissé</th>
            </tr></thead>
            <tbody>
              {ls.map((x) => (
                <tr key={x.devise} className="border-b border-bordure/60">
                  <td className="py-2 pr-3 font-semibold">{x.devise}</td>
                  <td className="py-2 pr-3 text-right tabular-nums">{nombre(x.factures)}</td>
                  <td className="py-2 pr-3 text-right tabular-nums text-texte-2">{x.avoirs ? `−${nombre(x.avoirs)}` : '0'}</td>
                  <td className="py-2 pr-3 text-right font-bold tabular-nums">{nombre(x.factures - x.avoirs)}</td>
                  <td className="py-2 text-right tabular-nums text-succes-texte">{nombre(x.encaisse)}</td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      </Etat>
      <p className="mt-2 text-xs text-texte-3">Les encaissements de la période peuvent régler des factures d'une période antérieure : l'écart n'est pas un impayé.</p>
    </PanneauEspace>
  );
};
