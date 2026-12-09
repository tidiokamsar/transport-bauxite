import { useCallback, useEffect, useMemo, useState } from 'react';
import { ArrowRight, BarChart3, Download, History, Hourglass, PieChart, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV } from '../../lib/exports';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import {
  DIMENSIONS, LIBELLES_NATURE, PHASES_ROTATION, formaterDureeCycle, formaterValeur, lignesExportIndicateurs,
  lignesExportRotations, phaseDe, serieIndicateur, type Dimension, type IndicateurCycle, type RotationCycle,
} from './cycles';
import { BadgeVerite, Verite } from '../ui/Verite';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TexteErreur } from '../ui/Etats';
import { TitreModule } from '../ui/TitreModule';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { Donut } from '../Dashboard/Graphiques';
import { OngletsVue } from '../Layout/OngletsVue';

// Cycles et files d'attente (lot 12, D-162, CDC directeur 5.8) : indicateurs
// calcules cote serveur (`indicateurs_cycles`) a partir des phases
// reconstituees de chaque rotation (`cycles_rotations`). Chaque indicateur
// affiche definition, formule, source, unite, periode, fiabilite (part des
// rotations couvertes) et heure de calcul ; une phase sans source est
// « inconnue », jamais estimee. Graphique en SVG, sans dependance.

const TEINTE_NATURE: Record<string, TeintePuce> = {
  observee_gps: 'vert', declaree: 'bleu', validee: 'bleu', detectee: 'violet', ticket_cbg: 'bleu', calculee: 'orange', inconnue: 'gris', masquee: 'gris',
};

const ymd = (d: Date) => d.toISOString().slice(0, 10);
const CHAMP = 'rounded-lg border border-bordure bg-surface px-3 py-2 text-sm text-texte shadow-sm';
const BOUTON = 'flex items-center gap-1.5 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-texte shadow-sm hover:border-action/50 disabled:opacity-50';
const COULEURS_PHASES = ['#9a3412', '#c2410c', '#ea580c', '#f97316', '#fb923c', '#fdba74', '#fed7aa', '#a8a29e'];
const jourCourt = (j: string) => j.split('-').reverse().slice(0, 2).join('/');

const Barres = ({ serie, unite }: { serie: ReturnType<typeof serieIndicateur>; unite: string }) => {
  if (serie.length === 0) return <SansDonnees detail="Aucune valeur mesurée pour cet indicateur sur la période." />;
  const max = Math.max(...serie.map((s) => s.valeur)) || 1;
  const hauteur = 26;
  return (
    <svg role="img" aria-label="Moyenne par valeur de la dimension" viewBox={`0 0 600 ${serie.length * hauteur + 4}`} className="w-full">
      {serie.map((s, i) => {
        const largeur = Math.max(2, (s.valeur / max) * 330);
        return (
          <g key={s.libelle} transform={`translate(0 ${i * hauteur})`}>
            <text x="0" y="17" fontSize="12" fill="#44403c">{s.libelle.length > 26 ? `${s.libelle.slice(0, 25)}…` : s.libelle}</text>
            <rect x="180" y="5" width={largeur} height="16" rx="3" fill="#ea580c" fillOpacity={s.fiabilite !== null && s.fiabilite < 50 ? 0.4 : 0.85} />
            <text x={186 + largeur} y="17" fontSize="12" fill="#1c1917">
              {formaterValeur(s.valeur, unite)} · {s.couvertes}/{s.rotations} rot. ({s.fiabilite ?? '—'} %)
            </text>
          </g>
        );
      })}
    </svg>
  );
};

export const CyclesView = () => {
  const { siteId } = useSite();
  const [debut, setDebut] = useState(() => ymd(new Date(Date.now() - 6 * 86400_000)));
  const [fin, setFin] = useState(() => ymd(new Date()));
  const [dimension, setDimension] = useState<Dimension>('global');
  const [indicateur, setIndicateur] = useState('temps_cycle');
  const [indicateurs, setIndicateurs] = useState<IndicateurCycle[] | null>(null);
  const [rotations, setRotations] = useState<RotationCycle[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [chargement, setChargement] = useState(false);

  const charger = useCallback(async () => {
    setChargement(true);
    const [i, r] = await Promise.all([
      supabase.rpc('indicateurs_cycles', { p_debut: debut, p_fin: fin, p_dimension: dimension, p_site: siteId || null }),
      supabase.rpc('cycles_rotations', { p_debut: debut, p_fin: fin, p_site: siteId || null }),
    ]);
    setChargement(false);
    const err = i.error ?? r.error;
    if (err) { setErreur(err.message); return; }
    setErreur('');
    setIndicateurs((i.data ?? []) as IndicateurCycle[]);
    setRotations((r.data ?? []) as RotationCycle[]);
  }, [debut, fin, dimension, siteId]);
  useEffect(() => { charger(); }, [charger]);

  const catalogue = useMemo(() => {
    const vus = new Map<string, IndicateurCycle>();
    for (const l of indicateurs ?? []) if (!vus.has(l.indicateur)) vus.set(l.indicateur, l);
    return [...vus.values()].sort((a, b) => a.ordre - b.ordre);
  }, [indicateurs]);
  const cles = useMemo(() => {
    const vus = new Map<string, string>();
    for (const l of indicateurs ?? []) if (!vus.has(l.cle)) vus.set(l.cle, l.libelle ?? l.cle);
    return [...vus.entries()];
  }, [indicateurs]);
  const valeur = (cle: string, code: string) => (indicateurs ?? []).find((l) => l.cle === cle && l.indicateur === code);
  const choisi = catalogue.find((c) => c.indicateur === indicateur);
  const calculeLe = indicateurs?.[0]?.calcule_le ? new Date(indicateurs[0].calcule_le) : null;
  const masquees = (rotations ?? []).some((r) => !r.positions_visibles);

  // Vue d'ensemble (maquette D-286) : valeurs de la ligne « Ensemble » quand la dimension l'est.
  const globales = dimension === 'global' ? catalogue.map((c) => ({ c, v: valeur(cles[0]?.[0] ?? '', c.indicateur) })) : [];
  const connues = (rotations ?? []).filter((r) => r.rotation_s !== null);
  const repartition = PHASES_ROTATION.filter((p) => p.cle !== 'cycle').map((p, k) => {
    const durees = (rotations ?? []).map((r) => phaseDe(r, p.cle).s).filter((x): x is number => x !== null);
    return { libelle: p.libelle, valeur: durees.length ? durees.reduce((t, x) => t + x, 0) / durees.length / 60 : 0, n: durees.length, couleur: COULEURS_PHASES[k] };
  });
  const totalPhases = repartition.reduce((t, x) => t + x.valeur, 0);
  const derniere = [...(rotations ?? [])].sort((x, y) => (y.planned_date + y.reference).localeCompare(x.planned_date + x.reference))[0] ?? null;
  const recentes = [...(rotations ?? [])].sort((x, y) => (y.planned_date + y.reference).localeCompare(x.planned_date + x.reference)).slice(0, 8);
  const periode = `${jourCourt(debut)} au ${fin.split('-').reverse().join('/')}`;

  const vueEnsemble = () => (
    <div className="space-y-4">
      {indicateurs === null ? <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-6">{Array.from({ length: 6 }, (_, k) => <div key={k} className="h-32 animate-pulse rounded-2xl bg-surface-2" />)}</div> : (
        <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-6" data-testid="cartes-cycles">
          <CarteIndicateur libelle="Rotations engagées" valeur={rotations ? String(rotations.length) : null} periode={periode} source="cycles_rotations" heure={calculeLe}
            fiabilite={rotations ? 'calcule' : undefined} teinte="bleu" detail={rotations ? `${connues.length} au cycle complet connu` : undefined} />
          {globales.slice(0, 5).map(({ c, v }) => (
            <CarteIndicateur key={c.indicateur} libelle={c.indicateur_libelle} valeur={v?.moyenne === null || v?.moyenne === undefined ? null : formaterValeur(v.moyenne, '')}
              unite={c.unite} periode={periode} source={c.source} heure={calculeLe}
              fiabilite={v?.moyenne == null ? undefined : (v.fiabilite_pct ?? 0) >= 50 ? 'calcule' : 'provisoire'}
              libelleFiabilite={v ? `${v.couvertes}/${v.rotations} rotations (${v.fiabilite_pct ?? '—'} %)` : undefined} />
          ))}
          {dimension !== 'global' && <p className="col-span-full text-sm text-texte-3">Les cartes de synthèse se lisent avec « Par : Ensemble » ; la dimension choisie est détaillée dans l'onglet « Analyse des cycles ».</p>}
        </div>
      )}
      <div className="grid gap-4 xl:grid-cols-5">
        <Panneau className="xl:col-span-2" icone={<PieChart />} titre="Répartition du temps de cycle (moyenne)">
          {totalPhases <= 0 ? <SansDonnees message="Données insuffisantes" detail="Aucune phase mesurée sur la période." /> : (
            <div className="flex flex-wrap items-center gap-5">
              <Donut total={Math.round(totalPhases * 10) / 10} libelleTotal="min" segments={repartition.filter((r) => r.valeur > 0)} />
              <ul className="min-w-44 flex-1 space-y-1.5 text-sm">
                {repartition.map((r) => <li key={r.libelle} className="flex items-center justify-between gap-3">
                  <span className="inline-flex items-center gap-2"><span className="h-3 w-3 rounded-sm" style={{ backgroundColor: r.couleur }} aria-hidden="true" />{r.libelle}</span>
                  <span className="tabular-nums text-texte-2">{r.n === 0 ? <span className="text-texte-3">inconnue</span> : <><b className="text-texte">{formaterValeur(r.valeur, '')} min</b> ({Math.round((r.valeur / totalPhases) * 1000) / 10} %)</>}</span>
                </li>)}
              </ul>
            </div>
          )}
          <Provenance source="cycles_rotations : moyenne de chaque phase sur les rotations où elle est connue ; une phase inconnue n'est jamais estimée" heure={calculeLe} />
        </Panneau>
        <Panneau className="xl:col-span-3" icone={<History />} titre={derniere ? `Chronologie d'une rotation (${derniere.reference})` : "Chronologie d'une rotation"}>
          {!derniere ? <SansDonnees message="Aucune rotation sur la période" /> : (
            <div className="flex flex-wrap items-stretch gap-2">
              {PHASES_ROTATION.filter((p) => p.cle !== 'cycle').map((p, k, liste) => {
                const { s: d, nature } = phaseDe(derniere, p.cle);
                return <div key={p.cle} className="flex items-center gap-2">
                  <div className={`min-w-[6.5rem] rounded-xl border px-3 py-2 text-center ${d === null ? 'border-dashed border-bordure-forte bg-surface-2/50' : 'border-action/30 bg-action-doux'}`}>
                    <p className="text-xs font-semibold text-texte">{p.libelle}</p>
                    <p className={`mt-1 text-sm font-bold ${d === null ? 'text-texte-3' : 'text-texte'}`}>{formaterDureeCycle(d)}</p>
                    <p className="text-[10px] text-texte-3">{LIBELLES_NATURE[nature] ?? nature}</p>
                  </div>
                  {k < liste.length - 1 && <ArrowRight className="h-4 w-4 shrink-0 text-succes-texte" aria-hidden="true" />}
                </div>;
              })}
              <div className="rounded-xl border border-bordure bg-surface-2 px-4 py-2">
                <p className="text-xs font-semibold text-texte-2">Cycle total</p>
                <p className="text-lg font-extrabold text-texte">{formaterDureeCycle(derniere.rotation_s)}</p>
                <p className="text-[10px] text-texte-3">{derniere.immatriculation ?? 'Camion inconnu'} · {derniere.phases_connues}/8 phases connues</p>
              </div>
            </div>
          )}
          <Provenance source="cycles_rotations (rotation la plus récente de la période)" heure={calculeLe} />
        </Panneau>
      </div>
      <Panneau icone={<Hourglass />} titre="Rotations récentes">
        {rotations === null ? <p className="text-sm text-texte-3">Chargement…</p> : recentes.length === 0 ? <SansDonnees detail="Aucune rotation engagée sur la période." /> : (
          <div className="overflow-x-auto"><table className={`${TABLEAU} min-w-full`} aria-label="Rotations récentes">
            <thead><tr>
              <th className={ENTETE_COLONNE}>Rotation</th><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Site / zone</th>
              <th className={ENTETE_COLONNE}>Date</th><th className={`${ENTETE_COLONNE} text-right`}>Cycle</th>
              <th className={`${ENTETE_COLONNE} text-right`}>Attentes</th><th className={ENTETE_COLONNE}>Phases connues</th>
            </tr></thead>
            <tbody>{recentes.map((r) => {
              const att = [phaseDe(r, 'attente_chargement').s, phaseDe(r, 'attente_dechargement').s];
              const attentes = att.every((x) => x === null) ? null : att.reduce<number>((t, x) => t + (x ?? 0), 0);
              return <tr key={r.trip_id} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-semibold text-action`}>{r.reference}</td>
                <td className={CELLULE}>{r.immatriculation ?? '—'}</td>
                <td className={CELLULE}>{r.point_chargement ?? r.site_nom ?? <span className="text-texte-3">inconnu</span>}</td>
                <td className={CELLULE}>{r.planned_date.split('-').reverse().join('/')}</td>
                <td className={`${CELLULE} text-right font-bold tabular-nums`}>{formaterDureeCycle(r.rotation_s)}</td>
                <td className={`${CELLULE} text-right tabular-nums`}>{formaterDureeCycle(attentes)}</td>
                <td className={CELLULE}><Puce teinte={r.phases_connues >= 8 ? 'vert' : r.phases_connues >= 4 ? 'orange' : 'rouge'}>{r.phases_connues}/8</Puce></td>
              </tr>;
            })}</tbody>
          </table></div>
        )}
      </Panneau>
    </div>
  );

  return (
    <div className="space-y-5">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <TitreModule balise="h1" titre="Cycles et files d'attente" icone={<Hourglass />} sousTitre={<>Analyse des rotations : phases reconstituées à partir des états du voyage, des indices GPS, des déclarations et des tickets CBG.</>} />
        <div className="flex flex-wrap gap-2">
          <button type="button" onClick={charger} disabled={chargement} className={BOUTON}><RefreshCw className={`h-4 w-4 ${chargement ? 'animate-spin' : ''}`} /> Actualiser</button>
          <button type="button" disabled={!indicateurs?.length} onClick={() => exportToCSV(lignesExportIndicateurs(indicateurs ?? []), `indicateurs_cycles_${debut}_${fin}_${dimension}`)} className={BOUTON}><Download className="h-4 w-4" /> Exporter</button>
        </div>
      </header>
      <div className="flex flex-wrap items-end gap-3 rounded-2xl border border-bordure bg-surface p-3 shadow-carte text-sm">
        <label className="flex flex-col gap-1 font-medium text-texte-2">Période du<input type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className={CHAMP} /></label>
        <label className="flex flex-col gap-1 font-medium text-texte-2">au<input type="date" value={fin} onChange={(e) => setFin(e.target.value)} className={CHAMP} /></label>
        <label className="flex flex-col gap-1 font-medium text-texte-2">Par
          <select value={dimension} onChange={(e) => setDimension(e.target.value as Dimension)} className={CHAMP}>
            {DIMENSIONS.map((d) => <option key={d.id} value={d.id}>{d.libelle}</option>)}
          </select>
        </label>
        <p className="ml-auto self-center text-xs text-texte-3">Site : celui choisi dans la barre du haut.</p>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {masquees && (
        <p role="note" className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">
          Vos droits ne couvrent pas les positions GPS : les heures observées par GPS et les durées qui en dépendent sont masquées dans le détail des rotations ; les indicateurs agrégés restent affichés.
        </p>
      )}
      <OngletsVue onglets={[
        { id: 'ensemble', libelle: "Vue d'ensemble", contenu: vueEnsemble },
        { id: 'analyse', libelle: 'Analyse des cycles', contenu: () => <div className="space-y-4">
      <Panneau titre="Indicateurs de cycle" action={
        <button disabled={!indicateurs?.length} onClick={() => exportToCSV(lignesExportIndicateurs(indicateurs ?? []), `indicateurs_cycles_${debut}_${fin}_${dimension}`)}
          className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 text-sm disabled:opacity-50"><Download className="h-4 w-4" /> Exporter CSV</button>}>
        {indicateurs === null ? <p className="text-sm text-texte-3">Chargement…</p>
          : cles.length === 0 ? <SansDonnees detail="Aucune rotation engagée sur la période et les sites choisis." />
          : (
            <div className="overflow-x-auto">
              <table className={`${TABLEAU} min-w-full`}>
                <thead>
                  <tr className="border-b border-bordure text-left text-xs text-texte-3">
                    <th className={ENTETE_COLONNE}>{DIMENSIONS.find((d) => d.id === dimension)?.libelle}</th>
                    {catalogue.map((c) => <th key={c.indicateur} className={ENTETE_COLONNE} title={`${c.definition}. Formule : ${c.formule}. Source : ${c.source}`}>{c.indicateur_libelle} ({c.unite})</th>)}
                  </tr>
                </thead>
                <tbody>
                  {cles.map(([cle, libelle]) => (
                    <tr key={cle} className={LIGNE_TABLEAU}>
                      <td className={`${CELLULE} font-medium text-texte`}>{libelle}</td>
                      {catalogue.map((c) => {
                        const v = valeur(cle, c.indicateur);
                        return (
                          <td key={c.indicateur} className={CELLULE} title={v ? `Médiane ${v.mediane ?? '—'}, min ${v.minimum ?? '—'}, max ${v.maximum ?? '—'} ; GPS ${v.couvertes_gps}, déclarées ${v.couvertes_declarees}, calculées ${v.couvertes_calculees}` : ''}>
                            <span className="font-semibold">{v?.moyenne ?? '—'}</span>
                            <span className="block text-[11px] text-texte-3">{v ? `${v.couvertes}/${v.rotations} (${v.fiabilite_pct ?? '—'} %)` : ''}</span>
                          </td>
                        );
                      })}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        <p className="mt-2 text-[11px] text-texte-3">Moyenne ; sous la valeur : rotations couvertes / rotations de la période (fiabilité). Survoler un en-tête pour la définition, une cellule pour la médiane et la répartition par nature.</p>
        <Provenance source={`indicateurs_cycles, période du ${debut} au ${fin} (date prévue des rotations)`} heure={calculeLe} />
      </Panneau>

      <div className="grid grid-cols-1 gap-4 xl:grid-cols-12">
        <Panneau titre="Comparaison" icone={<BarChart3 />} className="xl:col-span-7" action={
          <select value={indicateur} onChange={(e) => setIndicateur(e.target.value)} className="rounded-lg border border-bordure px-2 py-1 text-sm">
            {catalogue.map((c) => <option key={c.indicateur} value={c.indicateur}>{c.indicateur_libelle}</option>)}
          </select>}>
          <Barres serie={serieIndicateur(indicateurs ?? [], indicateur)} unite={choisi?.unite ?? ''} />
          <p className="mt-2 text-[11px] text-texte-3">Barre pâle : fiabilité inférieure à 50 %.</p>
        </Panneau>
        <Panneau titre="Définitions" className="xl:col-span-5">
          {catalogue.length === 0 ? <SansDonnees /> : (
            <dl className="space-y-2 text-sm">
              {catalogue.map((c) => (
                <div key={c.indicateur}>
                  <dt className="font-semibold text-texte">{c.indicateur_libelle} ({c.unite})</dt>
                  <dd className="text-xs text-texte-3">{c.definition}. Formule : {c.formule}. <OrigineChiffre source={c.source} /></dd>
                </div>
              ))}
            </dl>
          )}
        </Panneau>
      </div>

        </div> },
        { id: 'rotations', libelle: 'Détail des rotations', contenu: () => <>
      <Panneau titre="Rotations" action={
        <button disabled={!rotations?.length} onClick={() => exportToCSV(lignesExportRotations(rotations ?? []), `rotations_cycles_${debut}_${fin}`)}
          className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 text-sm disabled:opacity-50"><Download className="h-4 w-4" /> Exporter CSV</button>}>
        {rotations === null ? <p className="text-sm text-texte-3">Chargement…</p>
          : rotations.length === 0 ? <SansDonnees detail="Aucune rotation engagée sur la période." />
          : (
            <div className="overflow-x-auto">
              <table className={`${TABLEAU} min-w-full`}>
                <thead>
                  <tr className="border-b border-bordure text-left text-xs text-texte-3">
                    <th className={ENTETE_COLONNE}>Rotation</th><th className={ENTETE_COLONNE}>Camion</th><th className={ENTETE_COLONNE}>Point de chargement</th>
                    {PHASES_ROTATION.map((p) => <th key={p.cle} className={ENTETE_COLONNE}>{p.libelle}</th>)}
                    <th className={ENTETE_COLONNE}>Km à vide (estimés)</th><th className={ENTETE_COLONNE}>Phases connues</th>
                  </tr>
                </thead>
                <tbody>
                  {rotations.map((r) => (
                    <tr key={r.trip_id} className={LIGNE_TABLEAU}>
                      <td className={CELLULE}><span className="font-medium">{r.reference}</span><span className="block text-[11px] text-texte-3">{r.planned_date} · {r.etat}</span></td>
                      <td className={CELLULE}>{r.immatriculation ?? '—'}</td>
                      <td className={CELLULE}>{r.point_chargement ?? <span className="text-texte-3">inconnu</span>}</td>
                      {PHASES_ROTATION.map((p) => {
                        const { s, nature } = phaseDe(r, p.cle);
                        return (
                          <td key={p.cle} className={CELLULE}>
                            <span className={s === null ? 'text-texte-3' : 'font-semibold'}>{formaterDureeCycle(s)}</span>
                            <span className="block"><Puce teinte={TEINTE_NATURE[nature] ?? 'gris'}>{LIBELLES_NATURE[nature] ?? nature}</Puce></span>
                          </td>
                        );
                      })}
                      <td className={CELLULE}>{r.km_vide === null ? <BadgeVerite niveau="absent" libelle="Inconnu" /> : <Verite niveau="estime" source="evenements_geographiques (GPS)">{`${r.km_vide} km${r.km_vide_complet ? '' : ' (trou GPS)'}`}</Verite>}</td>
                      <td className={CELLULE}>{r.phases_connues}/8</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          )}
        <Provenance source="cycles_rotations : trip_events (déclarée, validée), evenements_geographiques (observée GPS), arrivées déclarées par la tablette, tickets CBG ; km à vide estimés GPS, non facturables" heure={rotations?.[0] ? new Date(rotations[0].calcule_le) : null} />
      </Panneau>
        </> },
      ]} />
    </div>
  );
};
