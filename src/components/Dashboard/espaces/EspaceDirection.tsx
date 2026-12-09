import { useMemo } from 'react';
import { ArrowRight, Gauge, MapPin, Target } from 'lucide-react';
import { supabase } from '../../../lib/supabase';
import { useSite } from '../../../contexts/SiteContext';
import { Donut } from '../Graphiques';
import { BarreAtteinte, Etat, PanneauEspace } from './communs';
import { ETATS_LIVRES, lireTonnageVoyages, nombre, useLecture, type FiltresEspace, type TonnageVoyage } from './donnees';

// Espace « Direction generale » de la tour de controle (maquette Control
// Tower, D-286), en plus du resume executif, de la courbe, de la situation
// des engins et des priorites communs a la vue : production par
// destination (tonnes retenues et provisoires, jamais additionnees),
// instantane de l'activite, et « ou se forme l'ecart » par site de depart
// (rapport_production : objectif actif ou bilan clos, livre, voyages).

const PALETTE = ['#2563eb', '#0f9d8a', '#d9942a', '#7966c7', '#d84b55', '#64748b'];
const EN_COURS = ['AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'];

interface LigneProduction {
  date_plan: string; site_id: string; site: string | null; statut: string; tonnes_cible: number | null; tonnes_livrees: number | null;
  ecart: number | null; voyages_livres: number | null; voyages_sans_poids: number | null;
}

export const ProductionParDestination = ({ f }: { f: FiltresEspace }) => {
  const { sites } = useSite();
  const l = useLecture<TonnageVoyage>(() => lireTonnageVoyages(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const parDest = useMemo(() => {
    const m = new Map<string, { retenues: number; provisoires: number; voyages: number; sansPoids: number }>();
    for (const v of l.lignes ?? []) {
      if (!ETATS_LIVRES.has(v.etat)) continue;
      const k = v.arrival_site_id ?? '';
      const x = m.get(k) ?? { retenues: 0, provisoires: 0, voyages: 0, sansPoids: 0 };
      x.voyages += 1;
      if (v.tonnes_retenues !== null) x.retenues += Number(v.tonnes_retenues);
      else if (v.tonnes_provisoires !== null) x.provisoires += Number(v.tonnes_provisoires);
      else x.sansPoids += 1;
      m.set(k, x);
    }
    return [...m.entries()].map(([id, x]) => ({ id, nom: id ? sites.find((s) => s.id === id)?.name ?? 'Site non lisible' : 'Destination non saisie', ...x }))
      .sort((a, b) => b.retenues + b.provisoires - (a.retenues + a.provisoires));
  }, [l.lignes, sites]);
  const totalRetenu = parDest.reduce((s, x) => s + x.retenues, 0);
  const totalProv = parDest.reduce((s, x) => s + x.provisoires, 0);
  const surRetenu = totalRetenu > 0;
  return (
    <PanneauEspace titre="Production par destination" sousTitre={surRetenu ? 'Tonnes retenues (réconciliation facturable), période choisie' : 'Tonnes provisoires (aucune tonne retenue sur la période)'}
      icone={<MapPin className="h-5 w-5" />} source="v_tonnage_voyages (source unique du tonnage, D-192), voyages livrés par site d'arrivée" heure={l.heure}>
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : parDest }} vide={{ message: 'Aucun voyage livré sur la période' }}>
        {(lignes) => (
          <div className="flex flex-col items-center gap-4 sm:flex-row">
            <Donut total={Math.round(surRetenu ? totalRetenu : totalProv)} libelleTotal={surRetenu ? 't retenues' : 't provisoires'}
              segments={lignes.map((x, i) => ({ libelle: x.nom, valeur: surRetenu ? x.retenues : x.provisoires, couleur: PALETTE[i % PALETTE.length] }))} />
            <ul className="w-full space-y-2 text-sm">
              {lignes.map((x, i) => (
                <li key={x.id || 'sans'} className="flex items-start justify-between gap-2">
                  <span className="inline-flex items-center gap-2 text-texte-2"><span className="h-2.5 w-2.5 rounded-sm" style={{ backgroundColor: PALETTE[i % PALETTE.length] }} aria-hidden="true" />{x.nom}</span>
                  <span className="text-right">
                    <b className="tabular-nums text-texte">{nombre(surRetenu ? x.retenues : x.provisoires)} t</b>
                    <span className="block text-[11px] text-texte-3">{x.voyages} voyage(s){surRetenu && x.provisoires > 0 ? ` · ${nombre(x.provisoires)} t provisoires hors total` : ''}{x.sansPoids ? ` · ${x.sansPoids} sans poids` : ''}</span>
                  </span>
                </li>
              ))}
            </ul>
          </div>
        )}
      </Etat>
    </PanneauEspace>
  );
};

/** Instantane de l'activite : rotations en cours, tickets a rapprocher, voyages sans poids, actions HSE en retard. */
export const InstantaneActivite = ({ f }: { f: FiltresEspace }) => {
  const enCours = useLecture<{ id: string }>(() => {
    let q = supabase.from('trips').select('id').in('etat', EN_COURS).limit(2000);
    if (f.site) q = q.or(`departure_site_id.eq.${f.site},arrival_site_id.eq.${f.site}`);
    if (f.engin) q = q.eq('vehicle_id', f.engin);
    return q;
  }, [f.site, f.engin, f.relu]);
  const tonnage = useLecture<TonnageVoyage>(() => lireTonnageVoyages(f), [f.debut, f.fin, f.site, f.engin, f.relu]);
  const hse = useLecture<{ id: string }>(() => supabase.from('v_actions_correctives_en_retard').select('id').limit(2000), [f.relu]);
  const livres = (tonnage.lignes ?? []).filter((v) => ETATS_LIVRES.has(v.etat));
  const lignes: [string, number | null | undefined, string, string][] = [
    ['Rotations en cours (instantané)', enCours.lignes === undefined ? undefined : enCours.lignes?.length ?? null, '#/trips', 'trips, états entre chargement et pesée d\'arrivée'],
    ['Tickets CBG saisis, non rapprochés', tonnage.lignes === undefined ? undefined : tonnage.lignes === null ? null : livres.filter((v) => v.source_tonnage.startsWith('provisoire : ticket CBG')).length, '#/tickets-cbg', 'v_tonnage_voyages, période'],
    ['Voyages livrés sans poids', tonnage.lignes === undefined ? undefined : tonnage.lignes === null ? null : livres.filter((v) => v.source_tonnage === 'sans poids').length, '#/tickets-cbg', 'v_tonnage_voyages, période'],
    ['Actions HSE en retard', hse.lignes === undefined ? undefined : hse.lignes?.length ?? null, '#/incidents', 'v_actions_correctives_en_retard'],
  ];
  return (
    <PanneauEspace titre="Instantané de l'activité" sousTitre="Ce qui demande une action maintenant" icone={<Gauge className="h-5 w-5" />}
      source="trips (instantané), v_tonnage_voyages (période), v_actions_correctives_en_retard" heure={enCours.heure}>
      <dl className="divide-y divide-bordure text-sm">
        {lignes.map(([libelle, v, vers, src]) => (
          <div key={libelle} className="flex items-center justify-between gap-2 py-2">
            <dt className="text-texte-2">{libelle}<span className="block text-[11px] text-texte-3">{src}</span></dt>
            <dd>{v === undefined ? <span className="text-texte-3">…</span> : v === null ? <span className="text-texte-3">Sans données</span>
              : <a href={vers} className={`font-bold tabular-nums ${v > 0 && libelle !== 'Rotations en cours (instantané)' ? 'text-danger-texte' : 'text-texte'} hover:underline`}>{v}</a>}</dd>
          </div>
        ))}
      </dl>
    </PanneauEspace>
  );
};

/** Ou se forme l'ecart : objectif et livre par site de depart, sur la periode. */
export const OuSeFormeEcart = ({ f }: { f: FiltresEspace }) => {
  const l = useLecture<LigneProduction>(() => supabase.rpc('rapport_production', { p_debut: f.debut, p_fin: f.fin, p_site: f.site || null }), [f.debut, f.fin, f.site, f.relu]);
  const parSite = useMemo(() => {
    const m = new Map<string, { nom: string; cible: number; livre: number; voyages: number; sansPoids: number; joursSansObjectif: number; clos: number; jours: number }>();
    for (const x of l.lignes ?? []) {
      const s = m.get(x.site_id) ?? { nom: x.site ?? 'Site', cible: 0, livre: 0, voyages: 0, sansPoids: 0, joursSansObjectif: 0, clos: 0, jours: 0 };
      s.jours += 1;
      if (x.tonnes_cible === null) s.joursSansObjectif += 1; else s.cible += Number(x.tonnes_cible);
      s.livre += Number(x.tonnes_livrees ?? 0);
      s.voyages += Number(x.voyages_livres ?? 0);
      s.sansPoids += Number(x.voyages_sans_poids ?? 0);
      if (x.statut === 'close') s.clos += 1;
      m.set(x.site_id, s);
    }
    return [...m.entries()].map(([id, s]) => ({ id, ...s, pct: s.cible > 0 ? (s.livre / s.cible) * 100 : null }));
  }, [l.lignes]);
  return (
    <PanneauEspace titre="Où se forme l'écart ?" sousTitre="Objectif et livré par site de départ (front de chargement), période choisie" icone={<Target className="h-5 w-5" />}
      action={<a href="#/planification" className="inline-flex items-center gap-1 text-sm font-semibold text-lien hover:underline">Planification <ArrowRight className="h-4 w-4" /></a>}
      source="rapport_production : objectif actif ou bilan figé à la clôture ; livré = voyages livrés pesés (provisoire tant que non clos)" heure={l.heure}>
      {f.engin && <p className="mb-2 text-xs text-attention-texte">Filtre engin non applicable : l'objectif est fixé par site et par jour.</p>}
      <Etat l={{ ...l, lignes: l.lignes === undefined || l.lignes === null ? l.lignes : parSite }} vide={{ message: 'Ni objectif ni voyage livré sur la période', detail: 'Définir les objectifs du jour dans Planification.' }}>
        {(lignes) => (
          <div className="overflow-x-auto">
            <table className="w-full whitespace-nowrap text-sm" aria-label="Écart par site de départ">
              <thead><tr className="border-b border-bordure text-left text-xs uppercase tracking-wide text-texte-3">
                <th className="py-2 pr-3">Site de départ</th><th className="py-2 pr-3 text-right">Objectif (t)</th><th className="py-2 pr-3 text-right">Livré (t)</th>
                <th className="py-2 pr-3">Atteinte</th><th className="py-2 pr-3 text-right">Voyages</th><th className="py-2 pr-3 text-right">Écart (t)</th><th className="py-2">Situation</th>
              </tr></thead>
              <tbody>
                {lignes.map((s) => {
                  const ecart = s.cible > 0 ? s.livre - s.cible : null;
                  return (
                    <tr key={s.id} className="border-b border-bordure/60">
                      <td className="py-2 pr-3 font-semibold text-texte">{s.nom}<span className="block text-[11px] font-normal text-texte-3">{s.clos}/{s.jours} jour(s) clos{s.joursSansObjectif ? ` · ${s.joursSansObjectif} sans objectif` : ''}</span></td>
                      <td className="py-2 pr-3 text-right tabular-nums">{s.cible > 0 ? nombre(s.cible) : '—'}</td>
                      <td className="py-2 pr-3 text-right tabular-nums">{nombre(s.livre)}</td>
                      <td className="py-2 pr-3"><div className="flex items-center gap-2"><BarreAtteinte pct={s.pct} /><span className="text-xs tabular-nums text-texte-2">{s.pct === null ? '—' : `${nombre(s.pct, 1)} %`}</span></div></td>
                      <td className="py-2 pr-3 text-right tabular-nums">{s.voyages}{s.sansPoids ? <span className="block text-[11px] text-attention-texte">{s.sansPoids} sans poids</span> : null}</td>
                      <td className={`py-2 pr-3 text-right font-semibold tabular-nums ${ecart === null ? 'text-texte-3' : ecart >= 0 ? 'text-succes-texte' : 'text-danger-texte'}`}>{ecart === null ? '—' : `${ecart > 0 ? '+' : ''}${nombre(ecart)}`}</td>
                      <td className="py-2">{s.pct === null ? <span className="rounded-full bg-surface-2 px-2 py-0.5 text-xs text-texte-2">Sans objectif</span>
                        : s.pct >= 100 ? <span className="rounded-full bg-succes-doux px-2 py-0.5 text-xs font-semibold text-succes-texte">Objectif atteint</span>
                          : s.pct >= 90 ? <span className="rounded-full bg-attention-doux px-2 py-0.5 text-xs font-semibold text-attention-texte">À surveiller</span>
                            : <span className="rounded-full bg-danger-doux px-2 py-0.5 text-xs font-semibold text-danger-texte">Sous objectif</span>}</td>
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
