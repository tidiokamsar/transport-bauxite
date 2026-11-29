import { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, RefreshCw } from 'lucide-react';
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

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-end gap-3">
        <div>
          <h1 className="text-2xl font-black text-texte">Cycles et files d'attente</h1>
          <p className="text-sm text-texte-3">Phases reconstituées à partir des états du voyage, des indices GPS, des déclarations et des tickets CBG.</p>
        </div>
        <div className="ml-auto flex flex-wrap items-end gap-2 text-sm">
          <label className="flex flex-col">Du<input type="date" value={debut} onChange={(e) => setDebut(e.target.value)} className="rounded-lg border border-bordure px-2 py-1" /></label>
          <label className="flex flex-col">Au<input type="date" value={fin} onChange={(e) => setFin(e.target.value)} className="rounded-lg border border-bordure px-2 py-1" /></label>
          <label className="flex flex-col">Par
            <select value={dimension} onChange={(e) => setDimension(e.target.value as Dimension)} className="rounded-lg border border-bordure px-2 py-1">
              {DIMENSIONS.map((d) => <option key={d.id} value={d.id}>{d.libelle}</option>)}
            </select>
          </label>
          <button onClick={charger} disabled={chargement} className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 disabled:opacity-50">
            <RefreshCw className={`h-4 w-4 ${chargement ? 'animate-spin' : ''}`} /> Actualiser
          </button>
        </div>
      </div>
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {masquees && (
        <p role="note" className="rounded-lg bg-surface-2 p-3 text-sm text-texte-2">
          Vos droits ne couvrent pas les positions GPS : les heures observées par GPS et les durées qui en dépendent sont masquées dans le détail des rotations ; les indicateurs agrégés restent affichés.
        </p>
      )}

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
        <Panneau titre="Comparaison" className="xl:col-span-7" action={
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
    </div>
  );
};
