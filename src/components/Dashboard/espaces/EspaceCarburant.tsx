import { useMemo } from 'react';
import { ArrowRight, Layers, ListOrdered } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { Etat, PanneauEspace } from './communs';
import { nombre, useLecture, type FiltresEspace } from './donnees';
import { alerteStockage, LIBELLE_MOUVEMENT, type Stock } from '../../Fuel/stocks';

// Espace « Carburant et stocks » de la tour de controle (D-286) : niveau de
// chaque stockage (solde = somme des mouvements valides, D-034) et journal
// des flux de la periode. Un mouvement en attente n'entre pas dans le stock ;
// un stockage sans inventaire d'ouverture n'a pas de niveau.

interface Mouvement {
  id: string; numero: number; type: keyof typeof LIBELLE_MOUVEMENT; variation: number; date_mouvement: string; statut: string;
  stockages_carburant: { code: string; site_id: string | null } | null;
}

export const NiveauxCuves = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Stock>(() => {
    let q = supabase.from('v_stocks_carburant').select('*').eq('actif', true).order('code');
    if (f.site) q = q.eq('site_id', f.site);
    return q;
  }, [f.site, f.relu]);
  return (
    <PanneauEspace titre="Niveaux des stockages" sousTitre="Solde validé, capacité et seuil d'alerte, à l'instant" icone={<Layers className="h-5 w-5" />}
      action={<a href="#/fuel-stocks" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Cuves <ArrowRight className="h-4 w-4" /></a>}
      source="v_stocks_carburant (somme des mouvements validés depuis l'inventaire d'ouverture)" heure={l.heure}>
      <Etat l={l} vide={{ message: 'Aucun stockage actif', detail: "Déclarez chaque cuve ou citerne, puis son inventaire d'ouverture (fiche FJC)." }}>
        {(ls) => (
          <ul className="space-y-3 text-sm">
            {ls.map((s) => {
              const a = alerteStockage(s);
              const solde = s.solde_litres === null ? null : Number(s.solde_litres);
              const pct = solde === null || !Number(s.capacite_litres) ? 0 : Math.max(0, Math.min(100, (solde / Number(s.capacite_litres)) * 100));
              const seuil = s.seuil_alerte_litres === null || !Number(s.capacite_litres) ? null : (Number(s.seuil_alerte_litres) / Number(s.capacite_litres)) * 100;
              return (
                <li key={s.id}>
                  <div className="flex items-center justify-between gap-2">
                    <span><b className="text-texte">{s.code}</b> <span className="text-texte-2">{s.libelle}</span></span>
                    <span className="tabular-nums">{solde === null ? <span className="text-texte-3">Sans inventaire</span> : <><b>{nombre(solde)}</b> / {nombre(Number(s.capacite_litres))} L</>}</span>
                  </div>
                  <div className="relative mt-1 h-2.5 overflow-hidden rounded-full bg-surface-2" aria-hidden="true">
                    <div className="h-full rounded-full" style={{ width: `${pct}%`, backgroundColor: a?.teinte === 'rouge' ? '#d84b55' : a?.teinte === 'orange' ? '#d9942a' : '#2563eb' }} />
                    {seuil !== null && <span className="absolute inset-y-0 w-0.5 bg-danger" style={{ left: `${Math.min(100, seuil)}%` }} />}
                  </div>
                  {(a || Number(s.mouvements_en_attente) > 0) && (
                    <p className="mt-0.5 text-xs text-texte-3">{a ? a.texte : ''}{a && Number(s.mouvements_en_attente) > 0 ? ' · ' : ''}{Number(s.mouvements_en_attente) > 0 ? `${s.mouvements_en_attente} mouvement(s) à valider` : ''}</p>
                  )}
                </li>
              );
            })}
          </ul>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const JournalFlux = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<Mouvement>(() => supabase.from('mouvements_carburant')
    .select('id, numero, type, variation, date_mouvement, statut, stockages_carburant(code, site_id)')
    .gte('date_mouvement', `${f.debut}T00:00:00Z`).lte('date_mouvement', `${f.fin}T23:59:59Z`)
    .order('date_mouvement', { ascending: false }).limit(5000), [f.debut, f.fin, f.relu]);
  const lignes = useMemo(() => (l.lignes ?? []).filter((m) => !f.site || m.stockages_carburant?.site_id === f.site), [l.lignes, f.site]);
  const valides = lignes.filter((m) => m.statut === 'valide');
  const entrees = valides.filter((m) => Number(m.variation) > 0).reduce((s, m) => s + Number(m.variation), 0);
  const sorties = valides.filter((m) => Number(m.variation) < 0).reduce((s, m) => s + Number(m.variation), 0);
  const attente = lignes.filter((m) => m.statut === 'a_valider');
  const statut = (s: string) => (s === 'valide' ? <span className="text-succes-texte">Validé</span> : s === 'a_valider' ? <span className="text-attention-texte">À valider</span> : <span className="text-texte-3">Rejeté</span>);
  return (
    <PanneauEspace titre="Journal des flux" sousTitre="Mouvements de stock de la période" icone={<ListOrdered className="h-5 w-5" />}
      source="mouvements_carburant (date du mouvement dans la période) ; seuls les validés entrent dans le stock" heure={l.heure}>
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : lignes }} vide={{ message: 'Aucun mouvement sur la période' }}>
        {(ls) => (
          <div className="space-y-3">
            <dl className="grid grid-cols-3 gap-2 text-sm">
              <div className="rounded-xl bg-succes-doux p-2"><dt className="text-xs text-succes-texte">Entrées validées</dt><dd className="font-bold tabular-nums">+{nombre(entrees)} L</dd></div>
              <div className="rounded-xl bg-info-doux p-2"><dt className="text-xs text-info-texte">Sorties validées</dt><dd className="font-bold tabular-nums">{nombre(sorties)} L</dd></div>
              <div className="rounded-xl bg-attention-doux p-2"><dt className="text-xs text-attention-texte">À valider (hors stock)</dt><dd className="font-bold tabular-nums">{attente.length}</dd></div>
            </dl>
            <table className="w-full whitespace-nowrap text-sm" aria-label="Derniers mouvements de stock">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3"><th className="py-2 pr-2">Date</th><th className="py-2 pr-2">Stockage</th><th className="py-2 pr-2">Type</th><th className="py-2 pr-2 text-right">Litres</th><th className="py-2">Statut</th></tr></thead>
              <tbody>
                {ls.slice(0, 8).map((m) => (
                  <tr key={m.id} className="border-b border-bordure/60">
                    <td className="py-2 pr-2 tabular-nums text-texte-2">{new Date(m.date_mouvement).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit' })}</td>
                    <td className="py-2 pr-2 font-semibold">{m.stockages_carburant?.code ?? '—'}</td>
                    <td className="py-2 pr-2 text-texte-2">{LIBELLE_MOUVEMENT[m.type] ?? m.type}</td>
                    <td className="py-2 pr-2 text-right tabular-nums">{Number(m.variation) > 0 ? '+' : ''}{nombre(Number(m.variation))}</td>
                    <td className="py-2">{statut(m.statut)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};
