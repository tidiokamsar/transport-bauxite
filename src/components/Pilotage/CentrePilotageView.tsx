import { useCallback, useEffect, useMemo, useState } from 'react';
import { Download, Printer, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV, imprimerTableau } from '../../lib/exports';
import { Panneau, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { BarresTableauDeBord } from '../ui/BarresTableauDeBord';
import { SANS_SITE } from '../ui/referentiels';
import { naviguer, useRoute } from '../ui/routeur';
import {
  comparerIndicateurs, FIABILITE, jourIso, lignesExport, lignesExportComparaison, PRUDENCE, TONNAGE_NON_DEFINITIF, type Indicateur,
} from './pilotage';
import { TonnageProvisoireRetenu } from './TonnageProvisoireRetenu';
import { ChaineIntegree, TraceabiliteIndicateur } from './ChaineIntegree';
import { OrigineChiffre } from '../ui/InfoBulle';
import { AideEcran } from '../ui/AideEcran';
import { TexteErreur } from '../ui/Etats';
import { cumuler, jourFr, lireTonnage } from './tonnage';

// Centre de pilotage (D-057, D-068) : indicateurs de reference calcules par
// le serveur, chacun avec sa source, sa periode, sa fiabilite et son heure de
// calcul. Filtres site, shift, vehicule et partenaire ; comparaison de deux
// periodes avec ecart et prudence. Un indicateur sans donnees l'affiche ;
// aucun chiffre n'est estime. Filtres conserves dans l'adresse (D-223).

interface Lib { id: string; libelle: string }

const nombre = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 });
const valeurTexte = (i: Indicateur | null) => (!i || i.valeur === null ? 'Sans données' : `${nombre.format(i.valeur)} ${i.unite}`);
const CHAMP = 'ml-1 rounded border border-stone-300 px-2 py-1';
const horsAcces = (i: Indicateur) => i.valeur === null && i.detail === 'Non visible avec vos droits de lecture';
const STATUTS_FLOTTE = {
  disponible: 'Disponibles', en_mission: 'En mission', en_maintenance: 'En maintenance',
  immobilise: 'Immobilisés', suspendu: 'Suspendus',
};

export const CentrePilotageView = () => {
  // Filtres dans l'adresse (D-223 proposee) : partageables, conserves au
  // retour sur l'ecran ; une valeur illisible est ignoree (defaut).
  const route = useRoute();
  const q = route.requete;
  const defauts = useMemo(() => {
    const d = new Date(); const premier = new Date(d.getFullYear(), d.getMonth(), 1);
    return { debut: jourIso(premier), fin: jourIso(d),
      debutA: jourIso(new Date(d.getFullYear(), d.getMonth() - 1, 1)), finA: jourIso(new Date(d.getFullYear(), d.getMonth(), 0)) };
  }, []);
  const jour = (v: string | undefined, defaut: string) => (v && /^\d{4}-\d{2}-\d{2}$/.test(v) ? v : defaut);
  const debut = jour(q.du, defauts.debut);
  const fin = jour(q.au, defauts.fin);
  const comparer = q.comparer === '1';
  const debutA = jour(q.adu, defauts.debutA);
  const finA = jour(q.aau, defauts.finA);
  const site = q.site ?? '';
  const shift = q.shift ?? '';
  const vehicule = q.engin ?? '';
  const partenaire = q.partenaire ?? '';
  const ecrire = (m: Record<string, string>) => naviguer({ vue: route.vue, mode: 'liste', requete: {
    ...q, du: debut, au: fin, comparer: comparer ? '1' : '', adu: comparer ? debutA : '', aau: comparer ? finA : '',
    site, shift, engin: vehicule, partenaire, ...m } }, { remplacer: true });
  const setDebut = (v: string) => ecrire({ du: v });
  const setFin = (v: string) => ecrire({ au: v });
  const setComparer = (v: boolean) => ecrire({ comparer: v ? '1' : '', adu: v ? debutA : '', aau: v ? finA : '' });
  const setDebutA = (v: string) => ecrire({ adu: v });
  const setFinA = (v: string) => ecrire({ aau: v });
  const setSite = (v: string) => ecrire({ site: v });
  const setShift = (v: string) => ecrire({ shift: v });
  const setVehicule = (v: string) => ecrire({ engin: v });
  const setPartenaire = (v: string) => ecrire({ partenaire: v });
  const [sites, setSites] = useState<Lib[]>([]);
  const [sitesLus, setSitesLus] = useState(false);
  const [shifts, setShifts] = useState<Lib[]>([]);
  const [engins, setEngins] = useState<Lib[]>([]);
  const [partenaires, setPartenaires] = useState<string[]>([]);
  const [indicateurs, setIndicateurs] = useState<Indicateur[] | null>(null);
  const [reference, setReference] = useState<Indicateur[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [erreurFiltres, setErreurFiltres] = useState('');
  const [espace, setEspace] = useState('');
  const [detail, setDetail] = useState<Indicateur | null>(null);
  const [flotte, setFlotte] = useState<string[] | null>(null);
  const [production, setProduction] = useState<{ libelle: string; valeur: number }[]>([]);
  const [objectifs, setObjectifs] = useState<{ libelle: string; valeur: number }[]>([]);

  const charger = useCallback(async () => {
    setErreur('');
    const filtres = { p_site: site || null, p_shift: shift || null, p_vehicule: vehicule || null, p_partenaire: partenaire || null };
    setFlotte(null);
    let parc = supabase.from('v_vehicules').select('statut_operationnel', { count: 'exact' }).neq('statut_operationnel', 'reforme');
    if (site) parc = parc.eq('site_id', site);
    if (vehicule) parc = parc.eq('id', vehicule);
    setProduction([]);
    setObjectifs([]);
    let plans = supabase.from('objectifs_production').select('date_plan, tonnes_cible', { count: 'exact' })
      .eq('statut', 'actif').gte('date_plan', debut).lte('date_plan', fin);
    if (site) plans = plans.eq('site_id', site);
    plans = shift ? plans.eq('shift_id', shift) : plans.is('shift_id', null);
    const [b, a, v, prod, plan] = await Promise.all([
      supabase.rpc('indicateurs_pilotage', { p_debut: debut, p_fin: fin, ...filtres }),
      comparer ? supabase.rpc('indicateurs_pilotage', { p_debut: debutA, p_fin: finA, ...filtres }) : Promise.resolve({ data: null, error: null }),
      shift || partenaire || comparer ? Promise.resolve({ data: null, error: null }) : parc,
      partenaire || vehicule || comparer ? Promise.resolve({ lignes: null, erreur: '' })
        : lireTonnage(debut, fin, site, [shift ? 'poste' : 'total']),
      partenaire || vehicule || comparer ? Promise.resolve(null) : plans,
    ]);
    const e = b.error ?? a.error;
    if (e) setErreur(e.message);
    setIndicateurs(b.error ? [] : ((b.data ?? []) as Indicateur[]));
    setReference(comparer && !a.error ? ((a.data ?? []) as Indicateur[]) : null);
    setFlotte(v.error || !v.data || !('count' in v) || v.count !== v.data.length
      ? null : v.data.map((e) => e.statut_operationnel as string));
    const periodes = cumuler((prod.lignes ?? []).filter((l) => !shift || l.cle === shift), (l) => l.jour, (l) => jourFr(l.jour));
    setProduction(periodes.flatMap((j) => j.retenuLisible && j.retenues !== null ? [{ libelle: j.libelle, valeur: j.retenues }] : []));
    if (plan?.data && plan.count === plan.data.length) {
      const parJour = new Map<string, number>();
      for (const ligne of plan.data) {
        parJour.set(ligne.date_plan, (parJour.get(ligne.date_plan) ?? 0) + Number(ligne.tonnes_cible));
      }
      setObjectifs([...parJour].sort(([a], [b]) => a.localeCompare(b)).map(([date, valeur]) => ({ libelle: jourFr(date), valeur })));
    }
  }, [debut, fin, debutA, finA, comparer, site, shift, vehicule, partenaire]);
  useEffect(() => { charger(); }, [charger]);
  useEffect(() => {
    Promise.all([
      supabase.from('sites').select('id, name').order('name'),
      supabase.from('work_shifts').select('id, display_name').order('display_name'),
      supabase.from('vehicles').select('id, registration, transporteur, proprietaire, exploitant').order('registration'),
    ]).then(([s, w, v]) => {
      // Filtres incomplets signales, jamais ignores (revue D-068, constat 10).
      const erreurFiltres = s.error ?? w.error ?? v.error;
      if (erreurFiltres) setErreurFiltres(`Filtres incomplets : ${erreurFiltres.message}`);
      setSites((s.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
      setSitesLus(!s.error);
      setShifts((w.data ?? []).map((x) => ({ id: x.id as string, libelle: (x.display_name as string) ?? 'Shift' })));
      const liste = (v.data ?? []) as { id: string; registration: string; transporteur: string | null; proprietaire: string | null; exploitant: string | null }[];
      setEngins(liste.map((x) => ({ id: x.id, libelle: x.registration })));
      setPartenaires([...new Set(liste.flatMap((x) => [x.transporteur, x.proprietaire, x.exploitant]).filter((x): x is string => !!x?.trim()).map((x) => x.trim()))].sort());
    });
  }, []);

  const domaines = useMemo(() => [...new Set((indicateurs ?? []).map((i) => i.domaine))], [indicateurs]);
  const lignes = useMemo(() => (reference && indicateurs ? comparerIndicateurs(reference, indicateurs, jourIso(new Date())) : null), [reference, indicateurs]);
  const calcule = indicateurs?.[0]?.calcule_le;
  const filtresTexte = [
    site && `site ${sites.find((s) => s.id === site)?.libelle ?? site}`, shift && `shift ${shifts.find((s) => s.id === shift)?.libelle ?? shift}`,
    vehicule && `véhicule ${engins.find((s) => s.id === vehicule)?.libelle ?? vehicule}`, partenaire && `partenaire ${partenaire}`,
  ].filter(Boolean).join(', ') || 'tout le périmètre lisible';
  const mentions = [
    lignes ? `Période A du ${debutA} au ${finA} ; période B du ${debut} au ${fin}` : `Période du ${debut} au ${fin}`,
    `Filtres : ${filtresTexte}`, `Source : indicateurs_pilotage (serveur) ; calculé le ${calcule ? new Date(calcule).toLocaleString('fr-FR') : 'sans données'}`,
  ];
  const lignesSortie = () => (lignes ? lignesExportComparaison(lignes) : lignesExport(indicateurs ?? []));
  const exporter = () => exportToCSV(lignesSortie(), lignes ? `comparaison_${debutA}_${finA}_${debut}_${fin}` : `pilotage_${debut}_${fin}`);
  const imprimer = () => { if (!imprimerTableau(lignes ? 'Comparaison de périodes' : 'Centre de pilotage', mentions, lignesSortie())) setErreur('Fenêtre d\'impression bloquée par le navigateur.'); };

  return <div className="space-y-5">
    <header className="flex flex-wrap items-end justify-between gap-3">
      <div><h2 className="text-2xl font-black text-stone-900">Centre de pilotage</h2>
        <p className="text-sm text-stone-500">Indicateurs de référence : chaque valeur indique sa source, sa période, sa fiabilité et son heure de calcul.</p>
        <AideEcran vue="centre-pilotage" className="mt-2" /></div>
      <div className="flex flex-wrap items-end gap-2 text-sm">
        <label>Du<input type="date" aria-label="Début de période" value={debut} onChange={(e) => setDebut(e.target.value)} className={CHAMP} /></label>
        <label>au<input type="date" aria-label="Fin de période" value={fin} onChange={(e) => setFin(e.target.value)} className={CHAMP} /></label>
        <label className="flex items-center gap-1"><input type="checkbox" checked={comparer} onChange={(e) => setComparer(e.target.checked)} /> Comparer</label>
        <button onClick={charger} className="flex items-center gap-1 rounded-lg border border-stone-200 bg-white px-3 py-1.5"><RefreshCw className="h-4 w-4" /> Actualiser</button>
        <button disabled={!indicateurs?.length} onClick={exporter} className="flex items-center gap-1 rounded-lg border border-stone-200 bg-white px-3 py-1.5 disabled:opacity-50"><Download className="h-4 w-4" /> Exporter</button>
        <button disabled={!indicateurs?.length} onClick={imprimer} className="flex items-center gap-1 rounded-lg border border-stone-200 bg-white px-3 py-1.5 disabled:opacity-50"><Printer className="h-4 w-4" /> Imprimer</button>
      </div>
    </header>
    <div className="flex flex-wrap items-end gap-2 text-sm">
      {comparer && <>
        <label>Période de référence (A) du<input type="date" aria-label="Début de la période A" value={debutA} onChange={(e) => setDebutA(e.target.value)} className={CHAMP} /></label>
        <label>au<input type="date" aria-label="Fin de la période A" value={finA} onChange={(e) => setFinA(e.target.value)} className={CHAMP} /></label>
      </>}
      <select aria-label="Site" value={site} onChange={(e) => setSite(e.target.value)} className="rounded border border-stone-300 px-2 py-1"><option value="">Tous les sites visibles</option>{sites.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select>
      <select aria-label="Shift" value={shift} onChange={(e) => setShift(e.target.value)} className="rounded border border-stone-300 px-2 py-1"><option value="">Tous les shifts</option>{shifts.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select>
      <select aria-label="Véhicule" value={vehicule} onChange={(e) => setVehicule(e.target.value)} className="rounded border border-stone-300 px-2 py-1"><option value="">Tous les véhicules</option>{engins.map((s) => <option key={s.id} value={s.id}>{s.libelle}</option>)}</select>
      <select aria-label="Partenaire" value={partenaire} onChange={(e) => setPartenaire(e.target.value)} className="rounded border border-stone-300 px-2 py-1"><option value="">Tous les partenaires</option>{partenaires.map((p) => <option key={p} value={p}>{p}</option>)}</select>
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
    {sitesLus && sites.length === 0 && <ReferentielVide>{SANS_SITE} Les indicateurs se calculent ensuite sur les voyages, pleins et immobilisations saisis.</ReferentielVide>}
    {erreurFiltres && <p role="alert" className="rounded-lg bg-red-50 p-3 text-sm text-red-700"><TexteErreur>{erreurFiltres}</TexteErreur></p>}
    {calcule && <p className="text-xs text-stone-500">Calculé le {new Date(calcule).toLocaleString('fr-FR')} · {mentions[0]} · filtres : {filtresTexte}.</p>}
    {(shift || vehicule || partenaire) && <p className="text-xs text-orange-800">Un indicateur sans la dimension filtrée (shift, véhicule ou partenaire) est rendu « sans données » avec son motif, jamais avec une valeur non filtrée.</p>}

    {indicateurs && indicateurs.length > 0 && <Panneau titre="Synthèse de direction">
      <dl className="grid gap-3 sm:grid-cols-4">
        {[{ nom: 'Mesurés', nombre: indicateurs.filter((i) => i.valeur !== null && i.fiabilite === 'mesure').length },
          { nom: 'À confirmer', nombre: indicateurs.filter((i) => i.valeur !== null && i.fiabilite === 'partielle').length },
          { nom: 'Non calculables', nombre: indicateurs.filter((i) => i.valeur === null && !horsAcces(i)).length },
          { nom: 'Non accessibles', nombre: indicateurs.filter(horsAcces).length }]
          .map(({ nom, nombre: total }) => <div key={nom} className="rounded-lg border border-bordure p-3">
            <dt className="text-sm text-texte-3">{nom}</dt><dd className="text-2xl font-black text-texte">{total}</dd>
          </div>)}
      </dl>
      <p className="mt-2 text-sm text-texte-3">Les compteurs décrivent la qualité des indicateurs sur la période et le périmètre sélectionnés.</p>
      {!comparer && <label className="mt-3 block text-sm">Espace détaillé
        <select value={espace} onChange={(e) => setEspace(e.target.value)} className={CHAMP}>
          <option value="">Tous les domaines</option>
          {domaines.map((d) => <option key={d} value={d}>{d}</option>)}
        </select>
      </label>}
    </Panneau>}
    {!comparer && <div className="grid gap-3 xl:grid-cols-2">
    <BarresTableauDeBord titre="Production retenue par jour" unite="t" valeurs={production} />
    <BarresTableauDeBord titre="Objectifs de production par jour" unite="t" valeurs={objectifs} />
    {!shift && !partenaire && <BarresTableauDeBord titre="Situation opérationnelle actuelle des engins" anneau
      valeurs={flotte?.length ? Object.entries(STATUTS_FLOTTE).map(([statut, libelle]) => ({
        libelle, valeur: flotte.filter((code) => code === statut).length,
      })) : []} />}
    </div>}
    {indicateurs === null ? <p>Chargement…</p> : lignes ? <Panneau titre="Comparaison de périodes">
      <div className="overflow-x-auto"><table className="w-full text-sm" aria-label="Comparaison de périodes">
        <thead><tr className="border-b border-stone-200 text-left text-stone-500"><th className="py-2">Indicateur</th><th>A ({debutA} au {finA})</th><th>B ({debut} au {fin})</th><th>Écart B - A</th><th>Lecture</th></tr></thead>
        <tbody>{lignes.map((l) => <tr key={l.code} className="border-b border-stone-100 align-top" data-testid={`cmp-${l.code}`}>
          <td className="py-2"><b>{l.libelle}</b><span className="block text-xs text-stone-500">{l.domaine} · <OrigineChiffre source={l.source} /></span></td>
          <td>{valeurTexte(l.a)}{l.a && <span className="block"><Puce teinte={FIABILITE[l.a.fiabilite].teinte}>{FIABILITE[l.a.fiabilite].texte}</Puce></span>}</td>
          <td>{valeurTexte(l.b)}{l.b && <span className="block"><Puce teinte={FIABILITE[l.b.fiabilite].teinte}>{FIABILITE[l.b.fiabilite].texte}</Puce></span>}</td>
          <td>{l.ecart === null ? '—' : `${l.ecart > 0 ? '+' : ''}${nombre.format(l.ecart)} ${l.unite}${l.ecartPct === null ? '' : ` (${l.ecartPct > 0 ? '+' : ''}${nombre.format(l.ecartPct)} %)`}`}</td>
          <td><Puce teinte={PRUDENCE[l.prudence].teinte}>{PRUDENCE[l.prudence].texte}</Puce>{l.motifs.map((m) => <span key={m} className="block text-xs text-stone-500">{m}</span>)}</td>
        </tr>)}</tbody>
      </table></div>
    </Panneau> : indicateurs.length === 0 ? <Panneau><SansDonnees message="Aucun indicateur" detail={erreur ? 'Le calcul a échoué : voir le message ci-dessus.' : "Le serveur n'a renvoyé aucun indicateur pour cette période."} /></Panneau> : domaines.filter((d) => !espace || !domaines.includes(espace) || d === espace).map((d) => <Panneau key={d} titre={d}>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{indicateurs.filter((i) => i.domaine === d && i.valeur !== null).map((i) => <div key={i.code} className="rounded-lg border border-stone-200 p-3" data-testid={`kpi-${i.code}`}>
        <div className="flex items-start justify-between gap-2"><span className="text-sm font-semibold text-stone-700">{i.libelle}</span><Puce teinte={FIABILITE[i.fiabilite].teinte}>{FIABILITE[i.fiabilite].texte}</Puce></div>
        <p className="mt-1 text-2xl font-black text-stone-900">{valeurTexte(i)}</p>
        {i.detail && <p className="text-xs text-orange-800">{i.detail}</p>}
        {TONNAGE_NON_DEFINITIF[i.code] && <p className="mt-1 text-xs text-amber-800"><Puce teinte="orange">Non définitif</Puce> {TONNAGE_NON_DEFINITIF[i.code]}</p>}
        <p className="mt-1 text-xs text-stone-500"><OrigineChiffre source={i.source} />{i.nature === 'instantane' ? ' · valeur à l\'heure du calcul' : ''}</p>
        <button onClick={() => setDetail(i)} className="mt-2 rounded-lg border border-stone-200 bg-white px-2 py-1 text-xs font-semibold text-stone-700">Détail et traçabilité</button>
      </div>)}</div>
      {indicateurs.some((i) => i.domaine === d && i.valeur === null) && <details className="mt-3 rounded-lg border border-bordure px-3 py-2">
        <summary className="cursor-pointer text-sm font-semibold">Indicateurs indisponibles dans ce domaine</summary>
        <ul className="mt-2 space-y-2 text-sm">
          {indicateurs.filter((i) => i.domaine === d && i.valeur === null).map((i) => <li key={i.code} data-testid={`kpi-${i.code}`}>
            <b>{i.libelle}</b> · {FIABILITE[i.fiabilite].texte} · {i.detail || 'Non calculable avec les données disponibles.'}
            <button type="button" className="ml-2 text-lien underline" onClick={() => setDetail(i)}>Détail et traçabilité</button>
          </li>)}
        </ul>
      </details>}
    </Panneau>)}
    <Panneau titre="Tonnage provisoire et retenu"><TonnageProvisoireRetenu debut={debut} fin={fin} site={site} /></Panneau>
    {detail && <TraceabiliteIndicateur code={detail.code} libelle={detail.libelle} debut={debut} fin={fin} site={site} onFermer={() => setDetail(null)} />}
    <ChaineIntegree debut={debut} fin={fin} site={site} />
  </div>;
};
