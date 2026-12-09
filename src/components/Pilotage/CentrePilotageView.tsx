import { useCallback, useEffect, useMemo, useState } from 'react';
import { AlertTriangle, BarChart3, CalendarDays, Download, LayoutDashboard, MapPin, PieChart, Printer, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV, imprimerTableau } from '../../lib/exports';
import { Panneau, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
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
import { TitreModule } from '../ui/TitreModule';
import { CarteIndicateur } from '../ui/CarteIndicateur';
import { Courbes } from '../ui/Courbes';
import { Donut } from '../Dashboard/Graphiques';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { PRIORITES_CENTRE, type Dossier } from '../Decisions/centreControle';
import { adresseCanonique } from '../ui/routeur';

// Centre de pilotage (D-057, D-068) : indicateurs de reference calcules par
// le serveur, chacun avec sa source, sa periode, sa fiabilite et son heure de
// calcul. Filtres site, shift, vehicule et partenaire ; comparaison de deux
// periodes avec ecart et prudence. Un indicateur sans donnees l'affiche ;
// aucun chiffre n'est estime. Filtres conserves dans l'adresse (D-223).

interface Lib { id: string; libelle: string }

const nombre = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 });
const valeurTexte = (i: Indicateur | null) => (!i || i.valeur === null ? 'Sans données' : `${nombre.format(i.valeur)} ${i.unite}`);
const CHAMP = 'ml-1 rounded-lg border border-bordure bg-surface px-2 py-1.5 text-sm text-texte';
const FILTRE = 'rounded-lg border border-bordure bg-surface px-3 py-2 text-sm text-texte shadow-sm';
const BOUTON = 'flex items-center gap-1.5 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm font-semibold text-texte shadow-sm hover:border-action/50 disabled:opacity-50';
const COULEURS_FLOTTE: Record<string, string> = {
  disponible: '#16a34a', en_mission: '#2563eb', en_maintenance: '#f59e0b', immobilise: '#dc2626', suspendu: '#78716c',
};
interface PerfSite { site: string; nom: string; voyages: number; retenues: number | null; provisoires: number | null; objectif: number | null }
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
  const [serieJours, setSerieJours] = useState<{ jour: string; retenu: number | null; objectif: number | null }[]>([]);
  const [perfSites, setPerfSites] = useState<PerfSite[] | null>(null);
  const [alertes, setAlertes] = useState<Dossier[] | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    setErreur('');
    const filtres = { p_site: site || null, p_shift: shift || null, p_vehicule: vehicule || null, p_partenaire: partenaire || null };
    setFlotte(null);
    let parc = supabase.from('v_vehicules').select('statut_operationnel', { count: 'exact' }).neq('statut_operationnel', 'reforme');
    if (site) parc = parc.eq('site_id', site);
    if (vehicule) parc = parc.eq('id', vehicule);
    setSerieJours([]);
    setPerfSites(null);
    setAlertes(null);
    let alertesQ = supabase.from('v_file_controle').select('*').in('etat', ['a_qualifier', 'ouvert', 'acquitte', 'affecte', 'en_intervention'])
      .order('priorite_rang').order('ouvert_le', { ascending: false }).limit(5);
    if (site) alertesQ = alertesQ.eq('site_id', site);
    let plans = supabase.from('objectifs_production').select('date_plan, tonnes_cible, site_id', { count: 'exact' })
      .eq('statut', 'actif').gte('date_plan', debut).lte('date_plan', fin);
    if (site) plans = plans.eq('site_id', site);
    plans = shift ? plans.eq('shift_id', shift) : plans.is('shift_id', null);
    const [b, a, v, prod, plan, al] = await Promise.all([
      supabase.rpc('indicateurs_pilotage', { p_debut: debut, p_fin: fin, ...filtres }),
      comparer ? supabase.rpc('indicateurs_pilotage', { p_debut: debutA, p_fin: finA, ...filtres }) : Promise.resolve({ data: null, error: null }),
      shift || partenaire || comparer ? Promise.resolve({ data: null, error: null }) : parc,
      partenaire || vehicule || comparer ? Promise.resolve({ lignes: null, erreur: '' })
        : lireTonnage(debut, fin, site, [shift ? 'poste' : 'total']),
      partenaire || vehicule || comparer ? Promise.resolve(null) : plans,
      alertesQ,
    ]);
    setAlertes(al.error ? null : ((al.data ?? []) as Dossier[]));
    setHeure(new Date());
    const e = b.error ?? a.error;
    if (e) setErreur(e.message);
    setIndicateurs(b.error ? [] : ((b.data ?? []) as Indicateur[]));
    setReference(comparer && !a.error ? ((a.data ?? []) as Indicateur[]) : null);
    setFlotte(v.error || !v.data || !('count' in v) || v.count !== v.data.length
      ? null : v.data.map((e) => e.statut_operationnel as string));
    const planLisible = !!plan?.data && plan.count === plan.data.length;
    const objectifJour = new Map<string, number>();
    const objectifSite = new Map<string, number>();
    if (planLisible) {
      for (const ligne of plan!.data!) {
        objectifJour.set(ligne.date_plan, (objectifJour.get(ligne.date_plan) ?? 0) + Number(ligne.tonnes_cible));
        if (ligne.site_id) objectifSite.set(ligne.site_id, (objectifSite.get(ligne.site_id) ?? 0) + Number(ligne.tonnes_cible));
      }
    }
    // Courbe objectif / retenu jour par jour : une valeur absente reste absente (null).
    const lignesProd = (prod.lignes ?? []).filter((l) => !shift || l.cle === shift);
    const retenuJour = new Map(cumuler(lignesProd, (l) => l.jour, (l) => l.jour)
      .map((j) => [j.cle, j.retenuLisible ? j.retenues : null] as const));
    const jours: string[] = [];
    for (let d = new Date(`${debut}T00:00:00Z`); jourIso(new Date(d.getTime() + d.getTimezoneOffset() * 60000)) <= fin && jours.length < 370; d.setUTCDate(d.getUTCDate() + 1)) {
      jours.push(d.toISOString().slice(0, 10));
    }
    setSerieJours(prod.lignes === null && !planLisible ? [] : jours.map((j) => ({
      jour: j, retenu: retenuJour.get(j) ?? null, objectif: planLisible ? (objectifJour.get(j) ?? null) : null,
    })));
    // Performance par site : sommes des lignes deja agregees par le serveur.
    if (prod.lignes) {
      const parSite = cumuler(lignesProd, (l) => l.departure_site_id ?? '', () => '');
      setPerfSites(parSite.map((c) => ({
        site: c.cle, nom: '', voyages: c.voyages, retenues: c.retenuLisible ? c.retenues : null, provisoires: c.provisoires,
        objectif: planLisible && !shift ? (objectifSite.get(c.cle) ?? null) : null,
      })));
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
  const parCode = new Map((indicateurs ?? []).map((i) => [i.code, i]));
  const kpi = (code: string) => parCode.get(code) ?? null;
  const periodeTexte = `${jourFr(debut).slice(0, 5)} au ${jourFr(fin)}`;
  const qualite = indicateurs ? [
    { nom: 'Mesuré', point: 'bg-succes-point', nombre: indicateurs.filter((i) => i.valeur !== null && i.fiabilite === 'mesure').length },
    { nom: 'À confirmer', point: 'bg-attention-point', nombre: indicateurs.filter((i) => i.valeur !== null && i.fiabilite === 'partielle').length },
    { nom: 'Non calculable', point: 'bg-texte-3', nombre: indicateurs.filter((i) => i.valeur === null && !horsAcces(i)).length },
    { nom: 'Non accessible', point: 'bg-bordure-forte', nombre: indicateurs.filter(horsAcces).length },
  ] : [];
  const flotteTotal = flotte?.length ?? 0;
  const disponibles = flotte ? flotte.filter((c) => c === 'disponible').length : null;
  const carteKpi = (code: string, extra: Partial<Parameters<typeof CarteIndicateur>[0]> = {}) => {
    const i = kpi(code);
    return (
      <CarteIndicateur key={code} libelle={i?.libelle ?? code} valeur={i && i.valeur !== null ? nombre.format(i.valeur) : null}
        unite={i?.unite === 'voyages' || i?.unite === 'engins' ? undefined : i?.unite} periode={i?.nature === 'instantane' ? 'maintenant' : periodeTexte}
        source={i?.source ?? 'indicateurs_pilotage'} heure={calcule ? new Date(calcule) : null}
        fiabilite={i ? (i.fiabilite === 'mesure' ? 'valide' : i.fiabilite === 'partielle' ? 'provisoire' : 'absent') : undefined}
        libelleFiabilite={i ? FIABILITE[i.fiabilite].texte : undefined} detail={i?.detail ?? undefined} testId={`carte-${code}`} {...extra} />
    );
  };
  const imprimer = () => { if (!imprimerTableau(lignes ? 'Comparaison de périodes' : 'Centre de pilotage', mentions, lignesSortie())) setErreur('Fenêtre d\'impression bloquée par le navigateur.'); };

  const nomSite = (id: string) => (id ? sites.find((x) => x.id === id)?.libelle ?? 'Site non lisible' : 'Sans site de départ');

  return <div className="space-y-5">
    <header className="flex flex-wrap items-start justify-between gap-4">
      <div className="min-w-0 max-w-3xl flex-1"><TitreModule titre="Centre de pilotage" icone={<LayoutDashboard />} sousTitre={<>Vue consolidée des opérations, de la production et de la performance, chaque valeur avec sa source, sa période et son heure de calcul.</>} />
        <AideEcran vue="centre-pilotage" className="mt-2" /></div>
      {qualite.length > 0 && <div className="rounded-2xl border border-bordure bg-surface px-4 py-3 shadow-carte" data-testid="qualite-information">
        <p className="text-xs font-semibold text-texte-2">Qualité de l'information :</p>
        <ul className="mt-1.5 flex flex-wrap gap-x-4 gap-y-1 text-xs text-texte-2">
          {qualite.map((q) => <li key={q.nom} className="inline-flex items-center gap-1.5"><span className={`h-2.5 w-2.5 rounded-full ${q.point}`} aria-hidden="true" />{q.nom} <b className="text-texte">{q.nombre}</b></li>)}
        </ul>
      </div>}
    </header>
    <div className="flex flex-wrap items-center gap-2 rounded-2xl border border-bordure bg-surface p-3 shadow-carte">
      <label className="flex items-center gap-1 text-sm"><MapPin className="h-4 w-4 text-action" aria-hidden="true" />
        <select aria-label="Site" value={site} onChange={(e) => setSite(e.target.value)} className={FILTRE}><option value="">Site : tous les sites</option>{sites.map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select></label>
      <label className="flex items-center gap-1 text-sm"><CalendarDays className="h-4 w-4 text-action" aria-hidden="true" />Du<input type="date" aria-label="Début de période" value={debut} onChange={(e) => setDebut(e.target.value)} className={CHAMP} /></label>
      <label className="text-sm">au<input type="date" aria-label="Fin de période" value={fin} onChange={(e) => setFin(e.target.value)} className={CHAMP} /></label>
      <select aria-label="Shift" value={shift} onChange={(e) => setShift(e.target.value)} className={FILTRE}><option value="">Shift : tous les shifts</option>{shifts.map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select>
      <select aria-label="Véhicule" value={vehicule} onChange={(e) => setVehicule(e.target.value)} className={FILTRE}><option value="">Véhicule : tous</option>{engins.map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select>
      <select aria-label="Partenaire" value={partenaire} onChange={(e) => setPartenaire(e.target.value)} className={FILTRE}><option value="">Partenaire : tous</option>{partenaires.map((x) => <option key={x} value={x}>{x}</option>)}</select>
      <label className="flex items-center gap-1.5 text-sm text-texte-2"><input type="checkbox" checked={comparer} onChange={(e) => setComparer(e.target.checked)} /> Comparer</label>
      <div className="ml-auto flex flex-wrap gap-2">
        <button type="button" onClick={charger} className={BOUTON}><RefreshCw className="h-4 w-4" /> Actualiser</button>
        <button type="button" disabled={!indicateurs?.length} onClick={exporter} className={BOUTON}><Download className="h-4 w-4" /> Exporter</button>
        <button type="button" disabled={!indicateurs?.length} onClick={imprimer} className={BOUTON}><Printer className="h-4 w-4" /> Imprimer</button>
      </div>
      {comparer && <div className="flex w-full flex-wrap items-center gap-2 border-t border-bordure pt-2 text-sm">
        <label>Période de référence (A) du<input type="date" aria-label="Début de la période A" value={debutA} onChange={(e) => setDebutA(e.target.value)} className={CHAMP} /></label>
        <label>au<input type="date" aria-label="Fin de la période A" value={finA} onChange={(e) => setFinA(e.target.value)} className={CHAMP} /></label>
      </div>}
    </div>
    {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
    {sitesLus && sites.length === 0 && <ReferentielVide>{SANS_SITE} Les indicateurs se calculent ensuite sur les voyages, pleins et immobilisations saisis.</ReferentielVide>}
    {erreurFiltres && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurFiltres}</TexteErreur></p>}
    {calcule && <p className="text-xs text-texte-3">Calculé le {new Date(calcule).toLocaleString('fr-FR')} · {mentions[0]} · filtres : {filtresTexte}.</p>}
    {(shift || vehicule || partenaire) && <p className="text-xs text-attention-texte">Un indicateur sans la dimension filtrée (shift, véhicule ou partenaire) est rendu « sans données » avec son motif, jamais avec une valeur non filtrée.</p>}

    {indicateurs === null ? <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-6">{Array.from({ length: 6 }, (_, k) => <div key={k} className="h-36 animate-pulse rounded-2xl bg-surface-2" />)}</div>
      : !comparer && indicateurs.length > 0 && <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3 2xl:grid-cols-6" data-testid="cartes-pilotage">
      {carteKpi('voyages_livres', { teinte: 'bleu' })}
      {carteKpi('tonnes_acceptees', { teinte: 'violet' })}
      {carteKpi('realisation', { teinte: 'vert' })}
      <CarteIndicateur libelle="Engins disponibles" valeur={disponibles === null ? null : `${disponibles} / ${flotteTotal}`} periode="maintenant" teinte="bleu"
        source="v_vehicules (statut opérationnel, hors réformés)" heure={heure} fiabilite={disponibles === null ? undefined : 'valide'} libelleFiabilite="Mesuré"
        detail={shift || partenaire ? 'Sans objet avec un filtre shift ou partenaire' : undefined} testId="carte-engins-disponibles" />
      {carteKpi('livres_sans_ticket', { teinte: 'rouge', accent: (kpi('livres_sans_ticket')?.valeur ?? 0) > 0 ? 'danger' : 'aucun' })}
      {carteKpi('immobilisations_ouvertes', { teinte: 'ambre' })}
    </div>}

    {!comparer && <div className="grid gap-4 xl:grid-cols-5">
      <Panneau className="xl:col-span-3" icone={<BarChart3 />} titre="Production : objectif et tonnage retenu">
        {serieJours.length === 0 || serieJours.every((j) => j.retenu === null && j.objectif === null)
          ? <SansDonnees message="Données insuffisantes" detail="La courbe apparaît dès qu'un objectif est planifié ou qu'un tonnage est retenu sur la période." />
          : <Courbes titreAccessible="Objectif et tonnage retenu par jour" unite="t" abscisses={serieJours.map((j) => jourFr(j.jour).slice(0, 5))}
            series={[{ nom: 'Objectif (t)', couleur: '#2563eb', valeurs: serieJours.map((j) => j.objectif) },
              { nom: 'Tonnage retenu (t)', couleur: '#ec6b1b', valeurs: serieJours.map((j) => j.retenu) }]} />}
        <p className="mt-2 text-xs text-texte-3">Source : objectifs_production actifs ; v_production_tonnage (retenu seulement, le provisoire n'est pas tracé) · {periodeTexte}</p>
      </Panneau>
      <Panneau className="xl:col-span-2" icone={<PieChart />} titre="Situation opérationnelle des engins">
        {shift || partenaire ? <SansDonnees message="Sans objet" detail="La situation des engins ne se filtre ni par shift ni par partenaire." />
          : !flotte?.length ? <SansDonnees message="Données insuffisantes" detail="Aucun engin lisible dans le périmètre." /> : (
          <div className="flex flex-wrap items-center gap-5">
            <Donut total={flotteTotal} libelleTotal="engins" segments={Object.keys(STATUTS_FLOTTE).map((k) => ({
              libelle: STATUTS_FLOTTE[k as keyof typeof STATUTS_FLOTTE], valeur: flotte.filter((c) => c === k).length, couleur: COULEURS_FLOTTE[k] }))} />
            <ul className="min-w-48 flex-1 space-y-2.5 text-sm">
              {Object.entries(STATUTS_FLOTTE).map(([k, libelle]) => {
                const n = flotte.filter((c) => c === k).length;
                return <li key={k}>
                  <div className="flex items-center justify-between gap-2">
                    <span className="inline-flex items-center gap-2"><span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: COULEURS_FLOTTE[k] }} aria-hidden="true" />{libelle}</span>
                    <b>{n} ({nombre.format(Math.round((n / flotteTotal) * 1000) / 10)} %)</b>
                  </div>
                  <div className="mt-1 h-2 overflow-hidden rounded-full bg-surface-2" aria-hidden="true"><div className="h-full rounded-full" style={{ width: `${(n / flotteTotal) * 100}%`, backgroundColor: COULEURS_FLOTTE[k] }} /></div>
                </li>;
              })}
            </ul>
          </div>)}
        <p className="mt-2 text-xs text-texte-3">Source : v_vehicules · état à {heure ? heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}</p>
      </Panneau>
    </div>}

    {!comparer && <div className="grid gap-4 xl:grid-cols-2">
      <Panneau icone={<MapPin />} titre="Performance par site">
        {perfSites === null ? <SansDonnees message="Données insuffisantes" detail={vehicule || partenaire ? 'Sans objet avec un filtre véhicule ou partenaire.' : 'Tonnage illisible sur la période.'} />
          : perfSites.length === 0 ? <SansDonnees message="Aucun voyage livré sur la période" /> : (
          <div className="overflow-x-auto"><table className={TABLEAU} aria-label="Performance par site">
            <thead><tr><th className={ENTETE_COLONNE}>Site</th><th className={`${ENTETE_COLONNE} text-right`}>Voyages</th><th className={`${ENTETE_COLONNE} text-right`}>Tonnage retenu (t)</th><th className={`${ENTETE_COLONNE} text-right`}>Réalisation</th><th className={`${ENTETE_COLONNE} text-right`}>Écart (t)</th></tr></thead>
            <tbody>{perfSites.map((p) => {
              const taux = p.objectif && p.retenues !== null ? (p.retenues / p.objectif) * 100 : null;
              const ecart = p.objectif !== null && p.retenues !== null ? p.retenues - p.objectif : null;
              return <tr key={p.site} className={LIGNE_TABLEAU}>
                <td className={`${CELLULE} font-semibold`}><MapPin className="mr-1 inline h-4 w-4 text-action" aria-hidden="true" />{nomSite(p.site)}</td>
                <td className={`${CELLULE} text-right tabular-nums`}>{p.voyages}</td>
                <td className={`${CELLULE} text-right tabular-nums`}>{p.retenues === null ? <span className="text-texte-3">Sans données</span> : nombre.format(p.retenues)}</td>
                <td className={`${CELLULE} text-right`}>{taux === null ? <span className="text-texte-3">—</span>
                  : <span className={`rounded-full px-2 py-0.5 text-xs font-bold ${taux >= 95 ? 'bg-succes-doux text-succes-texte' : 'bg-attention-doux text-attention-texte'}`}>{nombre.format(Math.round(taux * 10) / 10)} %</span>}</td>
                <td className={`${CELLULE} text-right tabular-nums font-semibold ${ecart === null ? '' : ecart >= 0 ? 'text-succes-texte' : 'text-danger-texte'}`}>{ecart === null ? '—' : `${ecart > 0 ? '+' : ''}${nombre.format(Math.round(ecart * 10) / 10)}`}</td>
              </tr>;
            })}</tbody>
          </table></div>)}
        <p className="mt-2 text-xs text-texte-3">Source : v_production_tonnage par site de départ ; objectifs_production actifs de journée · {periodeTexte}</p>
      </Panneau>
      <Panneau icone={<AlertTriangle />} titre="Alertes nécessitant une décision" action={<a href={adresseCanonique('#/alerts')} className="text-sm font-semibold text-lien hover:underline">Voir tout</a>}>
        {alertes === null ? <SansDonnees message="File de contrôle illisible" detail="Droit de lecture du centre des décisions requis." />
          : alertes.length === 0 ? <SansDonnees message="Aucune alerte ouverte" /> : (
          <div className="overflow-x-auto"><table className={TABLEAU} aria-label="Alertes nécessitant une décision">
            <thead><tr><th className={ENTETE_COLONNE}>Alerte</th><th className={ENTETE_COLONNE}>Gravité</th><th className={ENTETE_COLONNE}>Assigné à</th><th className={ENTETE_COLONNE}>Depuis</th></tr></thead>
            <tbody>{alertes.map((d) => <tr key={d.id} className={LIGNE_TABLEAU}>
              <td className={CELLULE}><a className="font-semibold text-texte hover:underline" href={adresseCanonique(`#/alerts/${d.id}`)}>{d.titre}</a>
                {(d.trip_reference || d.immatriculation) && <span className="block text-xs text-texte-3">{[d.trip_reference, d.immatriculation].filter(Boolean).join(' · ')}</span>}</td>
              <td className={CELLULE}><Puce teinte={PRIORITES_CENTRE[d.priorite].teinte}>{PRIORITES_CENTRE[d.priorite].libelle}</Puce></td>
              <td className={CELLULE}>{d.affecte_nom ?? <span className="text-texte-3">Non affectée</span>}</td>
              <td className={`${CELLULE} whitespace-nowrap text-texte-2`}>{new Date(d.ouvert_le).toLocaleString('fr-FR', { day: '2-digit', month: 'short', hour: '2-digit', minute: '2-digit' })}</td>
            </tr>)}</tbody>
          </table></div>)}
        <p className="mt-2 text-xs text-texte-3">Source : v_file_controle (dossiers ouverts, par priorité) · lu à {heure ? heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}</p>
      </Panneau>
    </div>}

    {indicateurs === null ? null : lignes ? <Panneau titre="Comparaison de périodes">
      <div className="overflow-x-auto"><table className="w-full text-sm" aria-label="Comparaison de périodes">
        <thead><tr className="border-b border-bordure text-left text-texte-3"><th className="py-2">Indicateur</th><th>A ({debutA} au {finA})</th><th>B ({debut} au {fin})</th><th>Écart B - A</th><th>Lecture</th></tr></thead>
        <tbody>{lignes.map((l) => <tr key={l.code} className="border-b border-bordure align-top" data-testid={`cmp-${l.code}`}>
          <td className="py-2"><b>{l.libelle}</b><span className="block text-xs text-texte-3">{l.domaine} · <OrigineChiffre source={l.source} /></span></td>
          <td>{valeurTexte(l.a)}{l.a && <span className="block"><Puce teinte={FIABILITE[l.a.fiabilite].teinte}>{FIABILITE[l.a.fiabilite].texte}</Puce></span>}</td>
          <td>{valeurTexte(l.b)}{l.b && <span className="block"><Puce teinte={FIABILITE[l.b.fiabilite].teinte}>{FIABILITE[l.b.fiabilite].texte}</Puce></span>}</td>
          <td>{l.ecart === null ? '—' : `${l.ecart > 0 ? '+' : ''}${nombre.format(l.ecart)} ${l.unite}${l.ecartPct === null ? '' : ` (${l.ecartPct > 0 ? '+' : ''}${nombre.format(l.ecartPct)} %)`}`}</td>
          <td><Puce teinte={PRUDENCE[l.prudence].teinte}>{PRUDENCE[l.prudence].texte}</Puce>{l.motifs.map((m) => <span key={m} className="block text-xs text-texte-3">{m}</span>)}</td>
        </tr>)}</tbody>
      </table></div>
    </Panneau> : indicateurs.length === 0 ? <Panneau><SansDonnees message="Aucun indicateur" detail={erreur ? 'Le calcul a échoué : voir le message ci-dessus.' : "Le serveur n'a renvoyé aucun indicateur pour cette période."} /></Panneau> : <>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-lg font-bold text-texte">Tous les indicateurs de référence</h2>
        <label className="text-sm text-texte-2">Domaine
          <select value={espace} onChange={(e) => setEspace(e.target.value)} className={CHAMP}>
            <option value="">Tous les domaines</option>
            {domaines.map((d) => <option key={d} value={d}>{d}</option>)}
          </select>
        </label>
      </div>
      {domaines.filter((d) => !espace || !domaines.includes(espace) || d === espace).map((d) => <Panneau key={d} titre={d}>
      <div className="grid gap-3 sm:grid-cols-2 xl:grid-cols-3">{indicateurs.filter((i) => i.domaine === d && i.valeur !== null).map((i) => <div key={i.code} className="rounded-xl border border-bordure bg-surface-2/40 p-3" data-testid={`kpi-${i.code}`}>
        <div className="flex items-start justify-between gap-2"><span className="text-sm font-semibold text-texte-2">{i.libelle}</span><Puce teinte={FIABILITE[i.fiabilite].teinte}>{FIABILITE[i.fiabilite].texte}</Puce></div>
        <p className="mt-1 text-2xl font-extrabold text-texte">{valeurTexte(i)}</p>
        {i.detail && <p className="text-xs text-attention-texte">{i.detail}</p>}
        {TONNAGE_NON_DEFINITIF[i.code] && <p className="mt-1 text-xs text-attention-texte"><Puce teinte="orange">Non définitif</Puce> {TONNAGE_NON_DEFINITIF[i.code]}</p>}
        <p className="mt-1 text-xs text-texte-3"><OrigineChiffre source={i.source} />{i.nature === 'instantane' ? ' · valeur à l\'heure du calcul' : ''}</p>
        <button onClick={() => setDetail(i)} className="mt-2 rounded-lg border border-bordure bg-surface px-2 py-1 text-xs font-semibold text-texte-2">Détail et traçabilité</button>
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
    </Panneau>)}</>}
    <ChaineIntegree debut={debut} fin={fin} site={site} />
    <Panneau titre="Tonnage provisoire et retenu"><TonnageProvisoireRetenu debut={debut} fin={fin} site={site} /></Panneau>
    {detail && <TraceabiliteIndicateur code={detail.code} libelle={detail.libelle} debut={debut} fin={fin} site={site} onFermer={() => setDetail(null)} />}
  </div>;
};
