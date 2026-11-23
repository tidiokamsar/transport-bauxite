import { lazy, Suspense, useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { AlertTriangle, ArrowDownRight, ArrowUpRight, CheckCircle2, Download, Fuel, Info, Mountain, Printer, Target, Truck } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { exportToCSV, imprimerTableau } from '../../lib/exports';
import { FIABILITE, TONNAGE_NON_DEFINITIF, lignesExport, type Indicateur } from '../Pilotage/pilotage';
import { TonnageProvisoireRetenu } from '../Pilotage/TonnageProvisoireRetenu';
import { PanneauCyclesFlotte } from '../Cycles/PanneauCyclesFlotte';
import { useSite } from '../../contexts/SiteContext';
import { Embleme, NOM_PRODUIT } from '../Brand/Marque';
import { Panneau, Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { BadgeVerite, TonnageVerite } from '../ui/Verite';
import { Anneau, BarresProduction, Donut } from './Graphiques';
import { chargerTonnages, type TonnageVoyage } from '../../lib/tonnage';
import type { PositionAffichee } from './CarteFlotte';
// La carte (Leaflet) est chargee seulement quand le panneau s'affiche.
const CarteFlotte = lazy(() => import('./CarteFlotte').then((m) => ({ default: m.CarteFlotte })));
import {
  bilanVoyages, debutJour, disponibilite, formatNombre, repartitionFlotte, tonnageVoyage,
  tonnesParHeure, variation, type VoyageTermine,
} from './indicateurs';
import { fenetreJournee, totalJournee, type ObjectifRealise, type ShiftHoraire } from '../Planning/plan';

// Tableau de bord, maquette du proprietaire (2026-11-09, D-018).
// Regles : chaque indicateur vient de la base et affiche sa source et son
// heure (CDC 8) ; donnee absente = « sans donnees » (regle 1) ; une
// position de plus de 15 minutes n'est pas montree en direct (CDC 15).
// Objectif du jour : planification (D-023), par site l'objectif de journee
// sinon la somme des shifts ; realisation = voyages livres partis du site
// a la date du plan (vue v_realisation_objectifs).

interface Vehicule {
  id: string;
  registration: string;
  status: string;
  site_id: string | null;
}

interface Voyage extends VoyageTermine {
  id: string;
}

interface DernierVoyage {
  id: string;
  reference: string | null;
  vehicle_id: string | null;
  departure_site_id: string | null;
  arrival_site_id: string | null;
  accepted_tonnage: number | null;
  net_weight_reception: number | null;
  tonnage_source?: number | null;
  /** Niveau du tonnage (retenu, provisoire, exclu, sans_poids), source unique D-192. */
  tonnage_nature?: string;
  status: string;
}

interface Alerte {
  id: string;
  title: string;
  message: string;
  severity: string;
  created_at: string;
}

// Source unique des positions (D-156) : v_dernieres_positions, une ligne par
// engin, fraicheur calculee par le serveur sur l'heure de capture.
interface Position {
  vehicle_id: string;
  immatriculation: string | null;
  latitude: number | null;
  longitude: number | null;
  capture_le: string | null;
  vitesse_kmh: number | null;
  fraicheur: 'recente' | 'ancienne' | 'hors_ligne';
  etat_gps: string | null;
}

const COULEUR_MOUVEMENT = '#16a34a';
const COULEUR_ARRET = '#eab308';
const COULEUR_ANCIENNE = '#a8a29e';
const COULEUR_NON_QUALIFIEE = '#dc2626';

interface Donnees {
  vehicules: Vehicule[] | null;
  voyages: Voyage[] | null;
  enCours: { vehicle_id: string | null }[] | null;
  derniers: DernierVoyage[] | null;
  /** Indicateurs du jour et de la veille calcules par le serveur (D-057, D-068). */
  kpi: Indicateur[] | null;
  kpiVeille: Indicateur[] | null;
  alertes: Alerte[] | null;
  positions: Position[] | null;
  objectifs: ObjectifRealise[] | null;
  shifts: ShiftHoraire[];
  heure: Date;
}

const STATUT_VOYAGE: Record<string, { libelle: string; teinte: TeintePuce }> = {
  planned: { libelle: 'Planifié', teinte: 'gris' },
  in_progress: { libelle: 'En cours', teinte: 'bleu' },
  completed: { libelle: 'Livré', teinte: 'vert' },
  cancelled: { libelle: 'Annulé', teinte: 'rouge' },
};

const ymd = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

const ilYa = (iso: string, maintenant: Date) => {
  const min = Math.max(0, Math.round((maintenant.getTime() - new Date(iso).getTime()) / 60_000));
  if (min < 60) return `Il y a ${min} min`;
  const h = Math.round(min / 60);
  return h < 48 ? `Il y a ${h} h` : `Il y a ${Math.round(h / 24)} j`;
};

const resultat = <T,>(r: { data: T | null; error: { message: string } | null }, source: string): T | null => {
  if (r.error) {
    console.error(`${source} :`, r.error.message);
    return null;
  }
  return r.data;
};

const Variation = ({ valeur }: { valeur: number | null }) =>
  valeur === null ? (
    <span className="text-sm text-texte-3">— vs hier</span>
  ) : (
    <span className={`flex items-center gap-1 text-sm font-semibold ${valeur >= 0 ? 'text-succes-texte' : 'text-danger-texte'}`}>
      {valeur >= 0 ? <ArrowUpRight className="h-4 w-4" /> : <ArrowDownRight className="h-4 w-4" />}
      {valeur >= 0 ? '+' : ''}
      {formatNombre(valeur, 1)} % <span className="font-normal text-texte-3">vs hier</span>
    </span>
  );

/** Fiabilite, source, periode et heure d'un indicateur du serveur (CDC 8, regle 5). */
const MentionKpi = ({ i }: { i: Indicateur | null }) => (
  <span className="mt-1 block text-xs leading-tight text-texte-3">
    {i ? <><Puce teinte={FIABILITE[i.fiabilite].teinte}>{FIABILITE[i.fiabilite].texte}</Puce>{' '}
      {i.source} · {i.periode_debut === i.periode_fin ? i.periode_debut : `${i.periode_debut} au ${i.periode_fin}`} ·{' '}
      {new Date(i.calcule_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}
      {i.detail ? <span className="block text-lien">{i.detail}</span> : null}
      {TONNAGE_NON_DEFINITIF[i.code] ? <span className="block text-attention-texte">{TONNAGE_NON_DEFINITIF[i.code]}</span> : null}</> : 'Indicateur indisponible'}
  </span>
);

const Tuile = ({
  teinte, icone, titre, valeur, pied, droite,
}: {
  teinte: string;
  icone: ReactNode;
  titre: string;
  valeur: ReactNode;
  pied: ReactNode;
  droite?: ReactNode;
}) => (
  <div className={`flex items-center justify-between gap-3 rounded-2xl border p-5 shadow-carte ${teinte}`}>
    <div className="flex min-w-0 gap-4">
      <div className="mt-1 flex-shrink-0">{icone}</div>
      <div className="min-w-0">
        <p className="font-medium text-texte-2">{titre}</p>
        <p className="mt-1 truncate text-3xl font-black text-texte">{valeur}</p>
        <div className="mt-1">{pied}</div>
      </div>
    </div>
    {droite}
  </div>
);

export const DashboardView = () => {
  const { siteId, sites } = useSite();
  const [donnees, setDonnees] = useState<Donnees | null>(null);

  const charger = useCallback(async () => {
    const maintenant = new Date();
    const hier = debutJour(maintenant, -1);
    const demain = debutJour(maintenant, 1);
    const filtreVoyages = siteId ? `departure_site_id.eq.${siteId},arrival_site_id.eq.${siteId}` : null;

    let qVehicules = supabase.from('vehicles').select('id, registration, status, site_id');
    let qVoyages = supabase
      .from('trips')
      .select('id, accepted_tonnage, net_weight_reception, actual_arrival_time')
      .eq('status', 'completed')
      .gte('actual_arrival_time', hier.toISOString())
      .lt('actual_arrival_time', demain.toISOString());
    let qEnCours = supabase.from('trips').select('vehicle_id').eq('status', 'in_progress');
    let qDerniers = supabase
      .from('trips')
      .select('id, reference, vehicle_id, departure_site_id, arrival_site_id, accepted_tonnage, net_weight_reception, status')
      .order('created_at', { ascending: false })
      .limit(5);
    let qObjectifs = supabase.from('v_realisation_objectifs').select('site_id, shift_id, tonnes_cible, tonnes_livrees').eq('date_plan', ymd(maintenant));
    if (siteId) {
      qVehicules = qVehicules.eq('site_id', siteId);
      qObjectifs = qObjectifs.eq('site_id', siteId);
    }
    if (filtreVoyages) {
      qVoyages = qVoyages.or(filtreVoyages);
      qEnCours = qEnCours.or(filtreVoyages);
      qDerniers = qDerniers.or(filtreVoyages);
    }
    const kpi = (jour: Date) => supabase.rpc('indicateurs_pilotage', { p_debut: ymd(jour), p_fin: ymd(jour), p_site: siteId || null });

    const [rV, rT, rE, rD, rK, rKV, rA, rP, rO, rS] = await Promise.all([
      qVehicules,
      qVoyages,
      qEnCours,
      qDerniers,
      kpi(maintenant),
      kpi(hier),
      // Alertes calculees par le serveur a la lecture (D-068), puis lues ; memes
      // statuts que le compteur de la barre superieure (active, prise en compte).
      supabase.rpc('actualiser_alertes').then(() => supabase.from('alerts').select('id, title, message, severity, created_at')
        .in('status', ['active', 'acknowledged'])
        .order('created_at', { ascending: false }).limit(4)),
      supabase.from('v_dernieres_positions')
        .select('vehicle_id, immatriculation, latitude, longitude, capture_le, vitesse_kmh, fraicheur, etat_gps'),
      qObjectifs,
      supabase.from('work_shifts').select('id, display_name, start_time, end_time').eq('is_active', true),
    ]);

    // Tonnage de chaque voyage lu a la source unique (D-192).
    const voyagesLus = resultat<Voyage[]>(rT, 'Voyages');
    const derniersLus = resultat<DernierVoyage[]>(rD, 'Derniers voyages');
    let tonnages = new Map<string, TonnageVoyage>();
    try {
      tonnages = await chargerTonnages([...(voyagesLus ?? []), ...(derniersLus ?? [])].map((v) => v.id));
    } catch { /* source illisible : repli sur les colonnes du voyage, signale par la provenance */ }
    const avecTonnage = <T extends { id: string }>(l: T[] | null): T[] | null =>
      l ? l.map((v) => (tonnages.has(v.id) ? { ...v, tonnage_source: tonnages.get(v.id)!.valeur, tonnage_nature: tonnages.get(v.id)!.niveau } : v)) : l;

    setDonnees({
      vehicules: resultat<Vehicule[]>(rV, 'Véhicules'),
      voyages: avecTonnage(voyagesLus),
      enCours: resultat<{ vehicle_id: string | null }[]>(rE, 'Voyages en cours'),
      derniers: avecTonnage(derniersLus),
      kpi: resultat<Indicateur[]>(rK, 'Indicateurs du jour'),
      kpiVeille: resultat<Indicateur[]>(rKV, 'Indicateurs de la veille'),
      alertes: resultat<Alerte[]>(rA, 'Alertes'),
      positions: resultat<Position[]>(rP, 'Positions'),
      objectifs: resultat<ObjectifRealise[]>(rO, 'Objectifs'),
      shifts: resultat<ShiftHoraire[]>(rS, 'Shifts') ?? [],
      heure: maintenant,
    });
  }, [siteId]);

  useEffect(() => {
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  const calculs = useMemo(() => {
    if (!donnees) return null;
    const debut = debutJour(donnees.heure).getTime();
    const voyages = donnees.voyages ?? [];
    const duJour = voyages.filter((v) => v.actual_arrival_time && new Date(v.actual_arrival_time).getTime() >= debut);
    const veille = voyages.filter((v) => v.actual_arrival_time && new Date(v.actual_arrival_time).getTime() < debut);
    const enMission = new Set((donnees.enCours ?? []).map((t) => t.vehicle_id).filter((id): id is string => !!id));
    const flotte = repartitionFlotte(donnees.vehicules ?? [], enMission);
    const immat = new Map((donnees.vehicules ?? []).map((v) => [v.id, v.registration]));

    const positions: PositionAffichee[] = [];
    let anciennes = 0;
    for (const p of donnees.positions ?? []) {
      if (p.latitude === null || p.longitude === null || !p.capture_le) continue;
      const ancienne = p.fraicheur !== 'recente';
      if (ancienne) anciennes += 1;
      positions.push({
        vehiculeId: p.vehicle_id,
        immatriculation: p.immatriculation ?? immat.get(p.vehicle_id) ?? 'Véhicule',
        latitude: Number(p.latitude),
        longitude: Number(p.longitude),
        horodatage: p.capture_le,
        vitesse: p.vitesse_kmh,
        ancienne,
        couleur: ancienne ? COULEUR_ANCIENNE
          : p.etat_gps === 'mouvement' ? COULEUR_MOUVEMENT
          : p.etat_gps === 'arret' ? COULEUR_ARRET : COULEUR_NON_QUALIFIEE,
      });
    }

    const plan = totalJournee(donnees.objectifs ?? []);
    const fenetre = fenetreJournee(ymd(donnees.heure), donnees.shifts);
    const heuresPlan = (fenetre.fin.getTime() - fenetre.debut.getTime()) / 3_600_000;

    return {
      plan,
      pourcentagePlan: plan && plan.cible > 0 ? (plan.realise / plan.cible) * 100 : null,
      objectifParHeure: plan && heuresPlan > 0 ? plan.cible / heuresPlan : null,
      jour: bilanVoyages(duJour),
      veille: bilanVoyages(veille),
      serie: tonnesParHeure(duJour),
      flotte,
      dispo: disponibilite(flotte),
      positions,
      anciennes,
      enMouvement: positions.filter((p) => p.couleur === COULEUR_MOUVEMENT).length,
      aLArret: positions.filter((p) => p.couleur === COULEUR_ARRET).length,
      nonQualifiees: positions.filter((p) => p.couleur === COULEUR_NON_QUALIFIEE).length,
      immat,
    };
  }, [donnees]);

  const nomSite = (id: string | null) => sites.find((s) => s.id === id)?.name ?? '—';

  if (!donnees || !calculs) {
    return (
      <div className="flex h-96 items-center justify-center">
        <div className="h-10 w-10 animate-spin rounded-full border-4 border-action-doux border-t-action" />
      </div>
    );
  }

  const { jour, flotte } = calculs;
  // Indicateurs du jour : valeurs, fiabilite, source et heure du serveur
  // (indicateurs_pilotage), jamais recalculees dans le navigateur.
  const k = (code: string) => donnees.kpi?.find((i) => i.code === code) ?? null;
  const kv = (code: string) => donnees.kpiVeille?.find((i) => i.code === code) ?? null;
  const valeurKpi = (code: string, chiffres = 0) => {
    const i = k(code);
    return !i || i.valeur === null ? 'Sans données' : `${formatNombre(i.valeur, chiffres)}${i.unite === 't' ? ' T' : i.unite === 'L' ? ' L' : ''}`;
  };
  const ecartVeille = (code: string) => {
    const a = k(code); const b = kv(code);
    return a?.valeur == null || b?.valeur == null ? null : variation(a.valeur, b.valeur);
  };
  const jourTexte = ymd(donnees.heure);
  const mentionsKpi = [`Période : journée du ${jourTexte}`, `Site : ${siteId ? nomSite(siteId) : 'tous les sites visibles'}`,
    `Source : indicateurs_pilotage (serveur) ; calculé le ${donnees.kpi?.[0]?.calcule_le ? new Date(donnees.kpi[0].calcule_le).toLocaleString('fr-FR') : 'sans données'}`];
  const exporterKpi = () => exportToCSV(lignesExport(donnees.kpi ?? []), `tableau_de_bord_${jourTexte}`);
  const imprimerKpi = () => imprimerTableau('Tableau de bord : indicateurs du jour', mentionsKpi, lignesExport(donnees.kpi ?? []));

  return (
    <div className="space-y-6">
      {/* Bandeau */}
      <section className="relative overflow-hidden rounded-2xl bg-gradient-to-r from-[#3d1f15] via-[#5e2a16] to-[#b0501d] shadow-carte">
        <img
          src="/images/banniere-tombereau.webp"
          alt=""
          aria-hidden="true"
          className="absolute inset-y-0 right-0 h-full w-[46%] object-cover object-left"
          style={{ maskImage: 'linear-gradient(to right, transparent, black 30%)', WebkitMaskImage: 'linear-gradient(to right, transparent, black 30%)' }}
        />
        <div className="relative flex items-center justify-between gap-6 px-8 py-8">
          <div className="border-l-4 border-focus pl-6">
            <h2 className="texte-relief text-3xl font-black text-white">{NOM_PRODUIT} – Centre de Contrôle Opérationnel</h2>
            <p className="mt-2 text-lg text-orange-50/90">Planifier • Affecter • Suivre • Livrer • Analyser</p>
          </div>
          <Embleme className="hidden h-14 w-14 flex-shrink-0 rounded-2xl opacity-90 shadow-xl 2xl:block" />
        </div>
      </section>

      {/* Tonnage du jour en deux colonnes (D-149, I7) */}
      <Panneau titre="Tonnage du jour : provisoire et retenu"><TonnageProvisoireRetenu debut={jourTexte} fin={jourTexte} site={siteId || ''} /></Panneau>

      {/* Indicateurs du jour */}
      <div className="grid grid-cols-1 gap-4 md:grid-cols-2 2xl:grid-cols-4">
        <Tuile
          teinte="border-attention-point/30 bg-attention-doux/60"
          icone={<Mountain className="h-9 w-9 text-attention-texte" />}
          titre="Tonnes livrées (jour, non définitif)"
          valeur={valeurKpi('tonnes_livrees')}
          pied={<><BadgeVerite niveau="provisoire" libelle="Provisoire, non facturé" className="mr-2" /><Variation valeur={ecartVeille('tonnes_livrees')} /><MentionKpi i={k('tonnes_livrees')} /></>}
          droite={<Anneau pourcentage={calculs.pourcentagePlan} legende="du plan" />}
        />
        <Tuile
          teinte="border-info-point/30 bg-info-doux/60"
          icone={<Truck className="h-9 w-9 text-info-texte" />}
          titre="Voyages livrés"
          valeur={valeurKpi('voyages_livres')}
          pied={<><Variation valeur={ecartVeille('voyages_livres')} /><MentionKpi i={k('voyages_livres')} /></>}
        />
        <Tuile
          teinte="border-succes-point/30 bg-succes-doux/60"
          icone={<Truck className="h-9 w-9 text-succes-texte" />}
          titre="Engins en service"
          valeur={valeurKpi('engins_actifs')}
          pied={<>
            <span className="text-sm text-texte-2">Immobilisations en cours : <b className="text-texte">{valeurKpi('immobilisations_ouvertes')}</b></span>
            <MentionKpi i={k('engins_actifs')} />
          </>}
        />
        <Tuile
          teinte="border-danger-point/30 bg-danger-doux/60"
          icone={<Fuel className="h-9 w-9 text-danger-texte" />}
          titre="Carburant distribué"
          valeur={valeurKpi('litres_distribues')}
          pied={<>
            <span className="text-sm text-texte-2">{k('litres_par_tonne')?.valeur == null ? 'L/T : sans données' : `${formatNombre(k('litres_par_tonne')!.valeur!, 2)} L/T (non définitif)`}</span>
            <MentionKpi i={k('litres_distribues')} />
          </>}
        />
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2">
        <p className="text-xs text-texte-3">{mentionsKpi.join(' · ')}{donnees.kpi === null ? ' · indicateurs indisponibles' : ''}</p>
        <div className="flex gap-2 text-sm">
          <button disabled={!donnees.kpi?.length} onClick={exporterKpi} className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 disabled:opacity-50"><Download className="h-4 w-4" /> Exporter les indicateurs</button>
          <button disabled={!donnees.kpi?.length} onClick={imprimerKpi} className="flex items-center gap-1 rounded-lg border border-bordure bg-surface px-3 py-1.5 disabled:opacity-50"><Printer className="h-4 w-4" /> Imprimer</button>
        </div>
      </div>

      <PanneauCyclesFlotte siteId={siteId || null} />

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-12">
        <Panneau titre="Production & Réalisation" className="xl:col-span-7" action={<span className="rounded-lg border border-bordure px-3 py-1.5 text-sm font-medium text-texte-2">Aujourd'hui</span>}>
          <div className="flex flex-col gap-4 lg:flex-row">
            <div className="h-64 flex-1">
              {calculs.serie.length === 0 ? (
                <SansDonnees detail="Aucun voyage terminé aujourd'hui. Les barres apparaissent dès la première arrivée enregistrée." />
              ) : (
                <BarresProduction serie={calculs.serie} objectifParHeure={calculs.objectifParHeure} />
              )}
            </div>
            <div className="flex flex-row gap-3 lg:w-44 lg:flex-col">
              <div className="flex-1 rounded-xl border border-bordure p-3">
                <p className="flex items-center gap-1.5 text-xs text-texte-3"><Target className="h-4 w-4 text-orange-600" />Objectif jour</p>
                {calculs.plan
                  ? <p className="mt-1 text-xl font-black text-texte">{formatNombre(calculs.plan.cible)} T</p>
                  : <p className="mt-1 text-sm font-semibold text-texte-3">Non défini</p>}
              </div>
              <div className="flex-1 rounded-xl border border-bordure p-3">
                <p className="flex items-center gap-1.5 text-xs text-texte-3"><CheckCircle2 className="h-4 w-4 text-green-600" />Réalisé</p>
                <p className="mt-1 text-xl font-black text-texte">{formatNombre(calculs.plan ? calculs.plan.realise : jour.tonnes)} T</p>
              </div>
              <div className="flex-1 rounded-xl border border-bordure p-3">
                <p className="text-xs text-texte-3">Écart</p>
                {calculs.plan
                  ? <p className={`mt-1 text-xl font-black ${calculs.plan.realise >= calculs.plan.cible ? 'text-succes-texte' : 'text-attention-texte'}`}>{calculs.plan.realise >= calculs.plan.cible ? '+' : ''}{formatNombre(calculs.plan.realise - calculs.plan.cible)} T</p>
                  : <p className="mt-1 text-sm font-semibold text-texte-3">—</p>}
              </div>
            </div>
          </div>
          <Provenance source={`voyages terminés aujourd'hui${jour.voyagesSansPoids ? ` (${jour.voyagesSansPoids} sans poids saisi)` : ''}${calculs.plan ? ' ; objectif et réalisé : planification du jour (voyages livrés partis des sites planifiés)' : ' ; aucun objectif planifié pour ce jour'}`} heure={donnees.heure} />
        </Panneau>

        <Panneau titre="Suivi temps réel de la flotte" className="xl:col-span-5">
          <div className="relative h-64 overflow-hidden rounded-xl">
            <Suspense fallback={<div className="h-full w-full animate-pulse rounded-xl bg-surface-2" aria-label="Chargement de la carte" />}>
              <CarteFlotte positions={calculs.positions} />
            </Suspense>
            {calculs.positions.length === 0 && (
              <div className="pointer-events-none absolute inset-x-3 bottom-3 z-[400] rounded-lg bg-white/90 px-3 py-2 text-center text-sm text-texte-2 shadow">
                Sans données : aucune position visible avec vos droits
              </div>
            )}
          </div>
          <div className="mt-3 flex flex-wrap gap-x-5 gap-y-1 text-sm text-texte-2">
            <span className="flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-green-600" />En mouvement ({calculs.enMouvement})</span>
            <span className="flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-yellow-500" />À l'arrêt ({calculs.aLArret})</span>
            {calculs.nonQualifiees > 0 && <span className="flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-red-600" />Position non qualifiée ({calculs.nonQualifiees})</span>}
            <span className="flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-blue-500" />Voyages en cours ({flotte.enMission})</span>
            {calculs.anciennes > 0 && <span className="flex items-center gap-2"><span className="h-3 w-3 rounded-full bg-stone-400" />Position ancienne ({calculs.anciennes})</span>}
          </div>
          <Provenance source="v_dernieres_positions (heure de capture ; une position ancienne est grisée, jamais présentée comme en direct)" heure={donnees.heure} />
        </Panneau>
      </div>

      <div className="grid grid-cols-1 gap-6 xl:grid-cols-12">
        <Panneau titre="État de la flotte" className="xl:col-span-4">
          {donnees.vehicules === null || flotte.total === 0 ? (
            <SansDonnees detail="Aucun véhicule enregistré pour ce périmètre." />
          ) : (
            <div className="flex flex-col items-center gap-6 sm:flex-row">
              <Donut
                total={flotte.total}
                libelleTotal="Véhicules"
                segments={[
                  { libelle: 'En mission', valeur: flotte.enMission, couleur: 'rgb(var(--succes-point))' },
                  { libelle: 'Disponibles', valeur: flotte.disponibles, couleur: 'rgb(var(--info-point))' },
                  { libelle: 'En maintenance', valeur: flotte.maintenance, couleur: 'rgb(var(--neutre-point))' },
                  { libelle: 'Immobilisés', valeur: flotte.immobilises, couleur: 'rgb(var(--danger-point))' },
                ]}
              />
              <ul className="w-full space-y-2.5 text-sm">
                {[
                  ['En mission', flotte.enMission, 'bg-succes-point'],
                  ['Disponibles', flotte.disponibles, 'bg-info-point'],
                  ['En maintenance', flotte.maintenance, 'bg-neutre-point'],
                  ['Immobilisés', flotte.immobilises, 'bg-danger-point'],
                ].map(([libelle, n, couleur]) => (
                  <li key={libelle as string} className="flex items-center gap-2">
                    <span className={`h-3 w-3 rounded-full ${couleur}`} />
                    <span className="flex-1 text-texte-2">{libelle}</span>
                    <b className="text-texte">{n}</b>
                    <span className="w-12 text-right text-texte-3">{formatNombre(((n as number) / flotte.total) * 100)} %</span>
                  </li>
                ))}
              </ul>
            </div>
          )}
          <p className="mt-2"><BadgeVerite niveau="calcule" libelle="Disponibilité calculée" /></p>
          <Provenance source="statut des véhicules et voyages en cours" heure={donnees.heure} />
        </Panneau>

        <Panneau titre="Derniers voyages" className="xl:col-span-5">
          {!donnees.derniers || donnees.derniers.length === 0 ? (
            <SansDonnees detail="Aucun voyage enregistré." />
          ) : (
            <div className="overflow-x-auto">
              <table className="w-full text-sm">
                <thead>
                  <tr className="border-b border-bordure text-left text-texte-3">
                    <th className="py-2 font-medium">Voyage</th>
                    <th className="py-2 font-medium">Véhicule</th>
                    <th className="py-2 font-medium">Origine → Destination</th>
                    <th className="py-2 text-right font-medium">Tonnage</th>
                    <th className="py-2 pl-3 font-medium">Statut</th>
                  </tr>
                </thead>
                <tbody>
                  {donnees.derniers.map((v) => {
                    const statut = STATUT_VOYAGE[v.status] ?? { libelle: v.status, teinte: 'gris' as const };
                    const t = tonnageVoyage(v);
                    return (
                      <tr key={v.id} className="border-b border-bordure/60 last:border-0">
                        <td className="py-2.5 font-medium text-texte">{v.reference ?? '—'}</td>
                        <td className="py-2.5 text-texte-2">{calculs.immat.get(v.vehicle_id ?? '') ?? '—'}</td>
                        <td className="py-2.5 text-texte-2">{nomSite(v.departure_site_id)} → {nomSite(v.arrival_site_id)}</td>
                        <td className="py-2.5 text-right">{t === null && !v.tonnage_nature ? <span className="text-texte-3">—</span> : <TonnageVerite valeur={t} nature={v.tonnage_nature ?? 'provisoire'} />}</td>
                        <td className="py-2.5 pl-3"><Puce teinte={statut.teinte}>{statut.libelle}</Puce></td>
                      </tr>
                    );
                  })}
                </tbody>
              </table>
            </div>
          )}
        </Panneau>

        <Panneau titre={`Alertes & Événements${donnees.alertes?.length ? ` (${donnees.alertes.length})` : ''}`} className="xl:col-span-3">
          {!donnees.alertes || donnees.alertes.length === 0 ? (
            <SansDonnees message="Aucune alerte active" detail={donnees.alertes === null ? 'Alertes indisponibles.' : undefined} />
          ) : (
            <ul className="space-y-3">
              {donnees.alertes.map((a) => {
                const critique = a.severity === 'critical';
                const avert = a.severity === 'warning';
                const Icone = critique || avert ? AlertTriangle : Info;
                return (
                  <li key={a.id} className="flex gap-3">
                    <span className={`flex h-9 w-9 flex-shrink-0 items-center justify-center rounded-lg ${critique ? 'bg-danger-doux text-danger-texte' : avert ? 'bg-attention-doux text-attention-texte' : 'bg-info-doux text-info-texte'}`}>
                      <Icone className="h-5 w-5" />
                    </span>
                    <div className="min-w-0 flex-1">
                      <p className="truncate font-semibold text-texte">{a.title}</p>
                      <p className="truncate text-sm text-texte-3">{a.message}</p>
                    </div>
                    <span className="flex-shrink-0 text-xs text-texte-3">{ilYa(a.created_at, donnees.heure)}</span>
                  </li>
                );
              })}
            </ul>
          )}
        </Panneau>
      </div>
    </div>
  );
};
