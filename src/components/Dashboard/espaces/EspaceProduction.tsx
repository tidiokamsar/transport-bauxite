import { useMemo } from 'react';
import { ArrowRight, Layers, Scale } from 'lucide-react';
import { useSite } from '../../../contexts/SiteContext';
import { Etat, PanneauEspace } from './communs';
import { ETATS_LIVRES, lireTonnageVoyages, nombre, useLecture, type FiltresEspace, type TonnageVoyage } from './donnees';

// Espace « Production et CBG » de la tour de controle (D-286) : chaine de
// verite du tonnage (chaque voyage livre a son niveau le plus avance, de la
// declaration terrain a la ligne de reconciliation retenue) et production
// par destination. Les niveaux ne s'additionnent jamais entre eux : chaque
// barre compte les voyages et les tonnes de son seul niveau.

const NIVEAUX: { cle: string; libelle: string; couleur: string; teste: (s: string) => boolean }[] = [
  { cle: 'retenu', libelle: 'Retenu (réconciliation facturable)', couleur: '#16a34a', teste: (s) => s.startsWith('retenu') },
  { cle: 'accepte', libelle: 'Accepté sur le voyage', couleur: '#0f9d8a', teste: (s) => s.startsWith('tonnage accepte') },
  { cle: 'rapproche', libelle: 'Relevé CBG rapproché, non réconcilié', couleur: '#2563eb', teste: (s) => s.startsWith('provisoire : releve officiel') },
  { cle: 'ticket', libelle: 'Ticket CBG saisi, non rapproché', couleur: '#7966c7', teste: (s) => s.startsWith('provisoire : ticket') },
  { cle: 'pesee', libelle: 'Pesée d\'arrivée saisie', couleur: '#d9942a', teste: (s) => s.startsWith('provisoire : pesee') },
  { cle: 'declare', libelle: 'Déclaré terrain KOGON', couleur: '#f59e0b', teste: (s) => s.startsWith('provisoire : releve terrain') },
  { cle: 'exclu', libelle: 'Exclu à la réconciliation', couleur: '#64748b', teste: (s) => s.startsWith('exclu') },
  { cle: 'sans', libelle: 'Sans poids', couleur: '#d84b55', teste: (s) => s === 'sans poids' },
];

const tonnes = (v: TonnageVoyage) => Number(v.tonnes_retenues ?? v.tonnes_provisoires ?? 0);

export const ChaineVerite = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<TonnageVoyage>(() => lireTonnageVoyages(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const niveaux = useMemo(() => {
    const livres = (l.lignes ?? []).filter((v) => ETATS_LIVRES.has(v.etat));
    return NIVEAUX.map((n) => {
      const vs = livres.filter((v) => n.teste(v.source_tonnage));
      return { ...n, voyages: vs.length, tonnes: vs.reduce((s, v) => s + tonnes(v), 0) };
    }).filter((n) => n.voyages > 0);
  }, [l.lignes]);
  const total = niveaux.reduce((s, n) => s + n.voyages, 0);
  return (
    <PanneauEspace titre="Chaîne de vérité du tonnage" sousTitre="Voyages livrés de la période, chacun à son niveau le plus avancé" icone={<Scale className="h-5 w-5" />}
      action={<a href="#/reconciliation" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Réconciliation <ArrowRight className="h-4 w-4" /></a>}
      source="v_tonnage_voyages (D-192) : retenu, accepté, relevé CBG, ticket, pesée, déclaré ; un voyage ne compte qu'une fois, à son niveau" heure={l.heure}>
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : niveaux }} vide={{ message: 'Aucun voyage livré sur la période' }}>
        {(ns) => (
          <>
            <div className="flex h-4 w-full overflow-hidden rounded-full" role="img" aria-label="Répartition des voyages livrés par niveau de tonnage">
              {ns.map((n) => <div key={n.cle} style={{ width: `${(n.voyages / total) * 100}%`, backgroundColor: n.couleur }} title={`${n.libelle} : ${n.voyages}`} />)}
            </div>
            <table className="mt-3 w-full text-sm" aria-label="Niveaux du tonnage">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3"><th className="py-2">Niveau</th><th className="py-2 text-right">Voyages</th><th className="py-2 text-right">Tonnes</th></tr></thead>
              <tbody>
                {ns.map((n) => (
                  <tr key={n.cle} className="border-b border-bordure/60">
                    <td className="py-2"><span className="inline-flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-sm" style={{ backgroundColor: n.couleur }} aria-hidden="true" />{n.libelle}</span></td>
                    <td className="py-2 text-right tabular-nums">{n.voyages}</td>
                    <td className="py-2 text-right font-semibold tabular-nums">{n.cle === 'sans' ? '—' : nombre(n.tonnes, 1)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="mt-2 text-xs text-texte-3">Seules les tonnes retenues sont facturables ; les autres niveaux restent provisoires et ne s'additionnent pas au retenu.</p>
          </>
        )}
      </Etat>
    </PanneauEspace>
  );
};

export const DestinationsTonnage = ({ f }: { f: FiltresEspace }) => {
  const { sites } = useSite();
  const l = useLecture<TonnageVoyage>(() => lireTonnageVoyages(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const lignes = useMemo(() => {
    const m = new Map<string, { voyages: number; retenues: number; provisoires: number; exclus: number; sans: number }>();
    for (const v of l.lignes ?? []) {
      if (!ETATS_LIVRES.has(v.etat)) continue;
      const x = m.get(v.arrival_site_id ?? '') ?? { voyages: 0, retenues: 0, provisoires: 0, exclus: 0, sans: 0 };
      x.voyages += 1;
      if (v.tonnes_retenues !== null) x.retenues += Number(v.tonnes_retenues);
      else if (v.source_tonnage.startsWith('exclu')) x.exclus += 1;
      else if (v.tonnes_provisoires !== null) x.provisoires += Number(v.tonnes_provisoires);
      else x.sans += 1;
      m.set(v.arrival_site_id ?? '', x);
    }
    return [...m.entries()].map(([id, x]) => ({ id, nom: id ? sites.find((s) => s.id === id)?.name ?? 'Site non lisible' : 'Destination non saisie', ...x }));
  }, [l.lignes, sites]);
  return (
    <PanneauEspace titre="Production par destination" sousTitre="Volumes et état du rapprochement, période choisie" icone={<Layers className="h-5 w-5" />}
      source="v_tonnage_voyages (D-192), voyages livrés par site d'arrivée" heure={l.heure}>
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : lignes }} vide={{ message: 'Aucun voyage livré sur la période' }}>
        {(ls) => (
          <div className="overflow-x-auto">
            <table className="w-full whitespace-nowrap text-sm" aria-label="Production par destination">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
                <th className="py-2 pr-3">Destination</th><th className="py-2 pr-3 text-right">Voyages</th><th className="py-2 pr-3 text-right">Provisoire (t)</th>
                <th className="py-2 pr-3 text-right">Retenu (t)</th><th className="py-2 pr-3 text-right">Exclus</th><th className="py-2 pr-3 text-right">Sans poids</th><th className="py-2">Statut</th>
              </tr></thead>
              <tbody>
                {ls.map((x) => (
                  <tr key={x.id || 'sans'} className="border-b border-bordure/60">
                    <td className="py-2 pr-3 font-semibold text-texte">{x.nom}</td>
                    <td className="py-2 pr-3 text-right tabular-nums">{x.voyages}</td>
                    <td className="py-2 pr-3 text-right tabular-nums">{nombre(x.provisoires, 1)}</td>
                    <td className="py-2 pr-3 text-right font-semibold tabular-nums">{nombre(x.retenues, 1)}</td>
                    <td className="py-2 pr-3 text-right tabular-nums">{x.exclus}</td>
                    <td className={`py-2 pr-3 text-right tabular-nums ${x.sans ? 'text-danger-texte' : ''}`}>{x.sans}</td>
                    <td className="py-2">{x.provisoires === 0 && x.sans === 0
                      ? <span className="rounded-full bg-succes-doux px-2 py-0.5 text-xs font-semibold text-succes-texte">Entièrement retenu</span>
                      : <span className="rounded-full bg-attention-doux px-2 py-0.5 text-xs font-semibold text-attention-texte">Rapprochement partiel</span>}</td>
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
