import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { Check, PenLine, X } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { SANS_SHIFT, SANS_SITE } from '../ui/referentiels';
import { LienVue } from '../ui/LienVue';
import { naviguer, routeCourante, routeAction, routeDetail, useRoute } from '../ui/routeur';
import { FilAriane } from '../ui/PageDetail';
import { arianeModule } from '../ui/pages';
import { avecContexte, contexteDepuisRequete, correspondRessources, dateDuContexte } from '../Operations/journal';
import { BandeauContexte } from '../Operations/BandeauContexte';
import {
  A_AFFECTER, TYPES_CAMION, TYPES_ENGIN, camionDisponible, chauffeurDisponible, instantane, raisonReaffectation, recommander,
  type Chauffeur, type Engin, type Recommandation,
} from './recommandation';
import { libelleEtatOperationnel, libelleMotifEtat, type EtatCalcule } from '../Carte/carte';
import { EtatOperationnelDetaille } from '../Carte/EtatOperationnel';
import { EtatsCamionsDispatch } from './EtatsCamionsDispatch';
import { COLONNES_VOYAGE, type Voyage } from '../Trips/types';
import { messageErreur, shiftHoraire, type VueVoyages } from './controle';
import { FenetreDecision, type ModeDecision } from './FenetreDecision';
import { FenetreSuspension } from './FenetreSuspension';
import { SimulationScenarios } from './SimulationScenarios';
import { TableauDeBordDispatch } from './TableauDeBordDispatch';
import { PanneauShift } from './PanneauShift';
import { VoyagesParEtat } from './VoyagesParEtat';
import { SupervisionDispatch } from './SupervisionDispatch';
import { PanneauRecommandations } from './PanneauRecommandations';
import { RessourcesDispatch } from './RessourcesDispatch';
import { ListeSimulations, PageNouveauScenario, PageScenario } from './PanneauSimulation';
import { ONGLETS_DISPATCH, adresseOnglet, ongletDeRoute, redirectionOnglet, type OngletDispatch } from './pagesDispatch';
import { JournalDispatch, type DecisionDispatch, type SuspensionDispatch } from './JournalDispatch';
import { ImpressionFichesPoste } from './ImpressionFichesPoste';
import { SANCTIONS_CONDUITE, SELECTION_SANCTIONS_CONDUITE, sanctionsConduiteParChauffeur, type SanctionConduite } from '../Drivers/infractions';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { AideEcran } from '../ui/AideEcran';
import { TexteErreur } from '../ui/Etats';

// Dispatch Control Center (D-087, etend D-024 et D-066). Le systeme
// recommande selon des regles fixes et affichees ; le dispatcher accepte,
// modifie ou refuse ; chaque decision passe par affecter_voyage (controle de
// version) puis decider_affectation, et est historisee. Le filtre date, site
// et shift n'est jamais un shift actif : l'etat de l'instance (postes) est
// affiche dans l'onglet Shift. Lot R1 (D-277) : etat operationnel calcule de
// chaque camion (v_etats_flotte) affiche ; un camion immobilise, bloque HSE,
// inconnu ou indisponible n'est jamais recommande.

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};
const decaler = (date: string, jours: number) => {
  const [a, m, j] = date.split('-').map(Number);
  const d = new Date(a, m - 1, j + jours);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

interface Shift { id: string; display_name: string; start_time: string; end_time: string }
type Decision = DecisionDispatch;
type Suspension = SuspensionDispatch;

const ENGAGES = ['AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN', 'INTERRUPTED'];
const TERMINES = ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED'];

const MODES_DECISION: ModeDecision[] = ['modifiee', 'refusee', 'reaffectation'];
interface LigneRapport { trip_id: string | null; reference: string | null; resultat: 'affecte' | 'refuse'; raison: string | null }

export const DispatchView = () => {
  const { hasPermission } = useAuth();
  const { siteId, sites, aucunSite } = useSite();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [date, setDate] = useState(() => dateDuContexte(aujourdhui));
  const [site, setSite] = useState(() => contexteDepuisRequete(routeCourante().requete).site ?? '');
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [aucunShift, setAucunShift] = useState(false);
  const [shift, setShift] = useState(() => contexteDepuisRequete(routeCourante().requete).shift ?? '');
  const [engins, setEngins] = useState<Engin[]>([]);
  const [chauffeurs, setChauffeurs] = useState<Chauffeur[]>([]);
  const [voyages, setVoyages] = useState<Voyage[] | null>(null);
  const [habitudes, setHabitudes] = useState<Map<string, string>>(new Map());
  const [decisions, setDecisions] = useState<Decision[]>([]);
  const [suspensions, setSuspensions] = useState<Suspension[]>([]);
  const [immobilises, setImmobilises] = useState<Set<string>>(new Set());
  const [nonHabilites, setNonHabilites] = useState<Map<string, string> | undefined>(undefined);
  const [engagesAilleurs, setEngagesAilleurs] = useState<Map<string, string>>(new Map());
  const [cycleMin, setCycleMin] = useState<number | null>(null);
  const [etats, setEtats] = useState<Map<string, EtatCalcule> | undefined>(undefined);
  const [erreurEtats, setErreurEtats] = useState('');
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [actualisation, setActualisation] = useState(0);
  // Sous-pages routees (lot T4 restes) : /operations/dispatch/<page> ; pages
  // D-090 : decision /operations/dispatch/<voyage>/<mode>, action de shift
  // /operations/dispatch/shift/<action>. Toutes rendent ce meme composant a la
  // meme place (RouteurApp) : date, site, shift et donnees sont conserves.
  const route = useRoute();
  const onglet = ongletDeRoute(route);
  const setOnglet = (o: OngletDispatch) => naviguer(adresseOnglet(o, route.requete));
  // Sous-page de retour apres une decision ou une suspension.
  const dernierOnglet = useRef<OngletDispatch>(onglet);
  if (route.mode === 'liste') dernierOnglet.current = onglet;
  // Ancienne adresse ?onglet=<cle> : remplacee par la sous-page.
  const ancienne = redirectionOnglet(route);
  useEffect(() => { if (ancienne) naviguer(ancienne, { remplacer: true }); }, [ancienne]);
  // Lot S1 (D-260 proposee) : « Affecter un camion » de Mon travail ouvre le
  // Dispatch du jour sur le voyage a affecter (?voyage=) : ligne mise en
  // evidence et amenee a l'ecran une fois, decision laissee a l'utilisateur.
  const voyageCible = route.requete.voyage ?? null;
  const cibleVue = useRef<string | null>(null);
  const amenerCible = (id: string) => (el: HTMLTableRowElement | null) => {
    if (!el || cibleVue.current === id) return;
    cibleVue.current = id;
    el.scrollIntoView?.({ block: 'center' });
  };
  const [vue, setVue] = useState<VueVoyages | 'tous'>('tous');
  const [enCours, setEnCours] = useState(false);
  const [selection, setSelection] = useState<Set<string>>(new Set());
  const [rapport, setRapport] = useState<LigneRapport[] | null>(null);
  const [sanctions, setSanctions] = useState<Map<string, SanctionConduite[]>>(new Map());
  const [erreurSanctions, setErreurSanctions] = useState('');

  useEffect(() => {
    Promise.all([
      supabase.from('work_shifts').select('id, display_name, start_time, end_time').eq('is_active', true).order('shift_order'),
      supabase.from('vehicles').select('id, registration, vehicle_type, status, site_id, capacity_tonnes').order('registration'),
      supabase.from('drivers').select('id, name, status, license_expiry').order('name'),
      supabase.from('sanctions_infraction').select(SELECTION_SANCTIONS_CONDUITE)
        .eq('statut', 'active').in('sanction', SANCTIONS_CONDUITE).limit(1000),
    ]).then(([s, v, d, rS]) => {
      const liste = (s.data ?? []) as Shift[];
      setShifts(liste);
      setAucunShift(!s.error && liste.length === 0);
      if (s.error) setErreur('Shifts non lus : ' + s.error.message);
      // Filtre initial : le shift dont la plage couvre l'heure, sinon le
      // premier. Ce n'est qu'un filtre, jamais un shift actif.
      setShift((x) => x || (shiftHoraire(liste, new Date()) ?? liste[0])?.id || '');
      setEngins((v.data ?? []) as Engin[]);
      setChauffeurs((d.data ?? []) as Chauffeur[]);
      // Avertissement seulement : une lecture impossible est signalee, jamais tue.
      setErreurSanctions(rS.error ? `Sanctions en vigueur non lues : ${rS.error.message}` : '');
      setSanctions(rS.error ? new Map() : sanctionsConduiteParChauffeur(rS.data ?? []));
    });
  }, []);

  useEffect(() => {
    if (siteId) setSite(siteId);
    else if (!site && sites.length > 0) setSite((sites.find((s) => s.type === 'mine') ?? sites[0]).id);
  }, [siteId, sites, site]);

  const charger = useCallback(async () => {
    // Sans site ou sans shift (referentiel vide) : aucune requete, liste vide
    // explicite, jamais d'identifiant vide envoye au serveur.
    if (!site || !shift) {
      setVoyages([]);
      setDecisions([]);
      setSuspensions([]);
      setHabitudes(new Map());
      return;
    }
    const [rV, rH, rI, rHab, rE, rC, rEt] = await Promise.all([
      supabase.from('trips').select(COLONNES_VOYAGE)
        .eq('planned_date', date).eq('departure_site_id', site).eq('shift_id', shift).order('reference'),
      supabase.from('trips').select('vehicle_id, driver_id').eq('departure_site_id', site)
        .gte('planned_date', decaler(date, -14)).lt('planned_date', date)
        .not('vehicle_id', 'is', null).not('driver_id', 'is', null).limit(5000),
      supabase.from('immobilisations').select('vehicle_id').eq('statut', 'ouverte').limit(2000),
      supabase.rpc('habilitations_dispatch', { p_date: date }),
      supabase.from('trips').select('vehicle_id, driver_id, shift_id').gte('planned_date', decaler(date, -1)).lte('planned_date', date)
        .in('etat', ENGAGES).not('driver_id', 'is', null).limit(2000),
      supabase.rpc('durees_voyages', { p_debut: decaler(date, -14), p_fin: decaler(date, -1) }),
      supabase.from('v_etats_flotte').select('vehicle_id, etat_operationnel, etat_depuis, etat_motif').limit(5000),
    ]);
    if (rV.error) {
      setErreur('Voyages non lus : ' + rV.error.message);
      setVoyages([]);
    } else {
      setErreur('');
      setVoyages((rV.data ?? []) as Voyage[]);
    }
    setImmobilises(new Set(((rI.data ?? []) as { vehicle_id: string }[]).map((i) => i.vehicle_id)));
    // Etat calcule (D-277) non lu : aucune exclusion par l'ecran, le serveur refuse a l'affectation.
    if (rEt.error) {
      setEtats(undefined);
      setErreurEtats(`État opérationnel des camions non lu (${messageErreur(rEt.error)}) : le serveur contrôle à l'affectation.`);
    } else {
      setErreurEtats('');
      setEtats(new Map(((rEt.data ?? []) as { vehicle_id: string; etat_operationnel: string | null; etat_depuis: string | null; etat_motif: string | null }[])
        .map((x) => [x.vehicle_id, { etat: x.etat_operationnel, depuis: x.etat_depuis, motif: x.etat_motif }])));
    }
    // Habilitations non lues : l'ecran ne les verifie pas, le serveur si.
    setNonHabilites(rHab.error || !Array.isArray(rHab.data) ? undefined
      : new Map((rHab.data as { driver_id: string; manquant: string }[]).map((h) => [h.driver_id, h.manquant])));
    setEngagesAilleurs(new Map(((rE.data ?? []) as { vehicle_id: string | null; driver_id: string; shift_id: string | null }[])
      .filter((t) => t.shift_id !== shift && t.vehicle_id).map((t) => [t.driver_id, t.vehicle_id as string])));
    const cycles = (Array.isArray(rC.data) ? rC.data as { departure_site_id: string | null; shift_id: string | null; cycle_min: number | null }[] : [])
      .filter((d) => d.departure_site_id === site && d.shift_id === shift && d.cycle_min !== null).map((d) => Number(d.cycle_min));
    setCycleMin(cycles.length > 0 ? Math.round(cycles.reduce((a, b) => a + b, 0) / cycles.length) : null);
    // Chauffeur habituel : le plus frequent sur chaque camion (14 jours).
    const comptes = new Map<string, Map<string, number>>();
    for (const t of (rH.data ?? []) as { vehicle_id: string; driver_id: string }[]) {
      const c = comptes.get(t.vehicle_id) ?? new Map<string, number>();
      c.set(t.driver_id, (c.get(t.driver_id) ?? 0) + 1);
      comptes.set(t.vehicle_id, c);
    }
    setHabitudes(new Map([...comptes].map(([v, c]) => [v, [...c].sort((a, b) => b[1] - a[1])[0][0]])));
    const ids = ((rV.data ?? []) as { id: string }[]).map((t) => t.id);
    if (ids.length > 0) {
      const [rD, rS] = await Promise.all([
        supabase.from('decisions_dispatch')
          .select('id, trip_id, decision, nature, recommandation, vehicle_id, driver_id, motif, decide_le')
          .in('trip_id', ids).order('decide_le', { ascending: false }).limit(3000),
        supabase.from('suspensions_voyage').select('trip_id, action, motif, cree_le, rang').in('trip_id', ids).order('rang').limit(3000),
      ]);
      setDecisions((rD.data ?? []) as Decision[]);
      setSuspensions((rS.data ?? []) as Suspension[]);
    } else {
      setDecisions([]);
      setSuspensions([]);
    }
    setHeure(new Date());
    setActualisation((n) => n + 1);
  }, [date, site, shift]);

  useEffect(() => {
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  const camionParId = useMemo(() => new Map(engins.map((e) => [e.id, e])), [engins]);
  const chauffeurParId = useMemo(() => new Map(chauffeurs.map((c) => [c.id, c])), [chauffeurs]);
  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.name])), [sites]);
  const referenceDe = useMemo(() => new Map((voyages ?? []).map((v) => [v.id, v.reference])), [voyages]);

  // Version d'un voyage pour le dispatch : decisions et suspensions connues
  // (controle de version de affecter_voyage, D-087).
  const versions = useMemo(() => {
    const m = new Map<string, number>();
    for (const d of decisions) m.set(d.trip_id, (m.get(d.trip_id) ?? 0) + 1);
    for (const s of suspensions) m.set(s.trip_id, (m.get(s.trip_id) ?? 0) + 1);
    return m;
  }, [decisions, suspensions]);
  const suspendus = useMemo(() => {
    const dernier = new Map<string, Suspension['action']>();
    for (const s of suspensions) dernier.set(s.trip_id, s.action);
    return new Set([...dernier].filter(([, a]) => a === 'suspension').map(([id]) => id));
  }, [suspensions]);
  const etatsCodes = useMemo(() => etats && new Map([...etats].flatMap(([id, e]): [string, string][] => (e.etat ? [[id, e.etat]] : []))), [etats]);
  const contexte = useMemo(() => ({ immobilises, nonHabilites, chauffeursEngages: engagesAilleurs, cycleMin, etats: etatsCodes }),
    [immobilises, nonHabilites, engagesAilleurs, cycleMin, etatsCodes]);

  const { aAffecter, aReaffecter, recommandations } = useMemo(() => {
    const liste = voyages ?? [];
    const aAffecter = liste.filter((v) => A_AFFECTER.includes(v.etat ?? '') && !v.vehicle_id);
    const aReaffecter = liste
      .map((v) => {
        const base = raisonReaffectation(v, camionParId, chauffeurParId, date);
        const raison = base
          ?? (v.etat === 'ASSIGNED' && v.vehicle_id && immobilises.has(v.vehicle_id)
            ? `Camion ${camionParId.get(v.vehicle_id)?.registration ?? ''} immobilisé`
            // D-277 : depart refuse (bloque HSE) ou etat inconnu (statut absent, ou plusieurs
            // rotations ouvertes : signalement, pas un refus serveur) : le voyage est a reaffecter.
            : v.etat === 'ASSIGNED' && v.vehicle_id && (etatsCodes?.get(v.vehicle_id) === 'bloque_hse' || etatsCodes?.get(v.vehicle_id) === 'inconnu')
              ? `Camion ${camionParId.get(v.vehicle_id)?.registration ?? ''} : ${libelleEtatOperationnel(etatsCodes?.get(v.vehicle_id))}`
                + `${etats?.get(v.vehicle_id)?.motif ? ` (${libelleMotifEtat(etats.get(v.vehicle_id)?.motif)})` : ''}`
            : v.etat === 'ASSIGNED' && v.driver_id && nonHabilites?.has(v.driver_id)
              ? `${chauffeurParId.get(v.driver_id)?.name ?? 'Chauffeur'} non habilité (${nonHabilites.get(v.driver_id)})`
              : null);
        return { voyage: v, raison };
      })
      .filter((x): x is { voyage: Voyage; raison: string } => x.raison !== null);
    // Les voyages a reaffecter ne comptent pas dans la charge de leur
    // camion ou chauffeur indisponible.
    const enService = liste.filter((v) => !aReaffecter.some((r) => r.voyage.id === v.id));
    const recommandations = recommander({
      date,
      voyages: enService,
      cibles: [
        ...aAffecter.map((voyage) => ({ voyage })),
        ...aReaffecter.map((r) => ({ voyage: r.voyage, exclureCamion: r.voyage.vehicle_id })),
      ],
      engins,
      chauffeurs,
      habitudes,
      sanctions,
      contexte,
    });
    return { aAffecter, aReaffecter, recommandations: new Map(recommandations.map((r) => [r.voyageId, r])) };
  }, [voyages, camionParId, chauffeurParId, date, engins, chauffeurs, habitudes, sanctions, contexte, immobilises, nonHabilites, etats, etatsCodes]);

  const camionsSite = engins.filter((e) => camionDisponible(e) && !immobilises.has(e.id) && (e.site_id === null || e.site_id === site));
  // Tous les camions du site (hors vendus), pour l'affichage de leur etat calcule.
  const camionsDuSite = engins.filter((e) => TYPES_CAMION.includes(e.vehicle_type) && e.status !== 'sold' && (e.site_id === null || e.site_id === site));
  const enginsSite = engins.filter((e) => e.status === 'active' && !immobilises.has(e.id) && TYPES_ENGIN.includes(e.vehicle_type) && (e.site_id === null || e.site_id === site));
  const chauffeursDispo = chauffeurs.filter((c) => chauffeurDisponible(c, date) && !nonHabilites?.has(c.id));
  const nonTermines = (voyages ?? []).filter((v) => !TERMINES.includes(v.etat ?? '')).length;
  const aReaffecterIds = useMemo(() => new Set(aReaffecter.map((r) => r.voyage.id)), [aReaffecter]);
  const libelleShift = `${date} · ${nomSite.get(site) ?? 'site'} · Shift ${shifts.find((s) => s.id === shift)?.display_name ?? ''}`;
  const libelleVoyage = (v: Voyage) => ({
    camion: camionParId.get(v.vehicle_id ?? '')?.registration ?? '—',
    chauffeur: chauffeurParId.get(v.driver_id ?? '')?.name ?? '—',
    chargeuse: camionParId.get(v.loader_vehicle_id ?? '')?.registration ?? '—',
    origine: nomSite.get(v.departure_site_id ?? '') ?? '—',
    destination: nomSite.get(v.arrival_site_id ?? '') ?? '—',
    shift: shifts.find((s) => s.id === v.shift_id)?.display_name ?? '—',
  });

  // Acceptation directe de la recommandation telle quelle : aucune derogation
  // n'est revendiquee ici (D-095). Si la tare de reference manque, le serveur
  // refuse ; l'utilisateur est renvoye vers la decision motivee, ou la tare est
  // enregistree, au lieu d'une derogation implicite ou d'une valeur inventee.
  const messageAcceptation = (e: { code?: string; message: string }) => {
    const m = messageErreur(e);
    return m.includes('tare_validee')
      ? `${m}. Tare de reference absente : enregistrer une tare validee ou utiliser « Refuser / Modifier » avec un motif de derogation journalise.`
      : m;
  };

  const accepter = async (ids: string[]) => {
    setEnCours(true);
    setErreur('');
    for (const id of ids) {
      const r = recommandations.get(id);
      if (!r || r.impossible || !r.camion || !r.chauffeur) continue;
      const { error } = await supabase.rpc('affecter_voyage', {
        p_trip_id: id,
        p_decision: 'acceptee',
        p_vehicle_id: r.camion.id,
        p_driver_id: r.chauffeur.id,
        p_loader_vehicle_id: r.engin?.id ?? null,
        p_recommandation: instantane(r),
        p_motif: null,
        p_version_attendue: versions.get(id) ?? 0,
        p_derogation_motif: null,
      });
      if (error) {
        setErreur(`${referenceDe.get(id) ?? id} : ${messageAcceptation(error)}`);
        break;
      }
    }
    setEnCours(false);
    charger();
  };

  // Affectation groupee (D-066) : une operation, chaque voyage passe par
  // decider_affectation dans son propre sous-bloc ; rapport par voyage.
  const affecterEnGroupe = async (ids: string[]) => {
    const affectations = ids.flatMap((id) => {
      const r = recommandations.get(id);
      return r && !r.impossible && r.camion && r.chauffeur
        ? [{ voyage: id, camion: r.camion.id, chauffeur: r.chauffeur.id, engin: r.engin?.id ?? null, recommandation: instantane(r) }]
        : [];
    });
    if (affectations.length === 0) return;
    setEnCours(true);
    setErreur('');
    const { data, error } = await supabase.rpc('affecter_en_groupe', { p_affectations: affectations });
    setEnCours(false);
    if (error) setErreur(messageErreur(error));
    else setRapport(Array.isArray(data) ? (data as LigneRapport[]) : []);
    setSelection(new Set());
    charger();
  };

  const acceptables = aAffecter.filter((v) => {
    const r = recommandations.get(v.id);
    return r && !r.impossible && r.camion && r.chauffeur && !suspendus.has(v.id);
  });

  const selectionnes = acceptables.filter((v) => selection.has(v.id));

  const ligneRecommandation = (r: Recommandation | undefined) => r && (
    r.impossible ? <span className="font-medium text-danger-texte">{r.impossible}</span> : (
      <>
        <p className="font-semibold text-texte">{[r.camion?.registration, r.chauffeur?.name, r.engin?.registration].filter(Boolean).join(' · ')}</p>
        {r.camion && etats && (
          <div className="mt-1" aria-label={`État opérationnel de ${r.camion.registration}`}>
            <EtatOperationnelDetaille etat={etats.get(r.camion.id)?.etat} depuis={etats.get(r.camion.id)?.depuis} motif={etats.get(r.camion.id)?.motif} />
          </div>
        )}
        <ul className="mt-0.5 space-y-0.5 text-xs text-texte-3">{r.explications.map((e) => <li key={e}>{e}</li>)}</ul>
        <p className="mt-0.5 text-xs text-texte-3">
          Confiance {r.confiance === 'elevee' ? 'élevée' : r.confiance}
          {r.capacite !== null ? ` · ${r.capacite} t` : ''}
          {r.dureeEstimeeMin !== null ? ` · cycle observé ${r.dureeEstimeeMin} min` : ''}
          {r.manques.length > 0 ? ` · manque : ${r.manques.join(', ')}` : ''}
        </p>
        {r.avertissements.map((a) => <p key={a} role="note" className="mt-1 text-xs font-medium text-attention-texte">{a}</p>)}
      </>
    )
  );

  const pret = Boolean(site && shift);

  // Simulation (D-165) : /operations/dispatch/simulation/nouveau et /<scenario>.
  if (route.vue === 'dispatch-simulation' && route.mode === 'nouveau') {
    return <PageNouveauScenario date={date} site={site} shift={shift} shifts={shifts} sites={sites.map((s) => ({ id: s.id, name: s.name }))} />;
  }
  if (route.vue === 'dispatch-simulation' && route.mode === 'detail' && route.id) {
    return <PageScenario id={route.id} shifts={shifts} sites={sites.map((s) => ({ id: s.id, name: s.name }))} />;
  }
  if (route.vue === 'dispatch-shift' && route.mode === 'detail') {
    // Action du shift : page d'action commune rendue par PanneauShift (fil
    // d'Ariane, chargement, motif, refus du serveur).
    return pret ? (
      <PanneauShift date={date} site={site} shift={shift} libelle={libelleShift}
        destinations={sites.filter((s) => s.id !== site).map((s) => ({ id: s.id, name: s.name }))}
        peutEcrire={peutEcrire} nonTermines={nonTermines} actualisation={actualisation} onModifie={charger} />
    ) : (
      <div className="space-y-4">
        <FilAriane elements={arianeModule('dispatch', 'Dispatch', { libelle: 'Shift', vers: adresseOnglet('shift') })} />
        <p role="status" className="py-8 text-center text-sm text-texte-3">Chargement…</p>
      </div>
    );
  }
  if (route.vue === 'dispatch' && route.mode === 'action' && route.id && (route.action === 'suspendre' || route.action === 'reprendre')) {
    // Page d'action commune (PageAction) : chargement, action impossible,
    // motif et refus du serveur y sont affiches (lot T4, D-211 proposee).
    const v = (voyages ?? []).find((x) => x.id === route.id) ?? null;
    const action = route.action;
    const interdit = voyages === null ? null
      : !v ? 'Ce voyage n\'est pas dans le shift choisi (date, site, shift).'
        : !peutEcrire ? 'Droit d\'écriture sur les voyages requis.'
          : (action === 'reprendre') !== suspendus.has(v.id) ? (action === 'reprendre' ? 'Voyage non suspendu : rien à reprendre.' : 'Voyage déjà suspendu.')
            : null;
    return (
      <FenetreSuspension key={voyages === null ? 'lecture' : 'lu'} mode={action} voyageId={route.id} reference={v?.reference ?? 'Voyage'}
        versRetour={adresseOnglet(dernierOnglet.current)} chargement={voyages === null} interdit={interdit} onFait={charger} />
    );
  }
  if (route.vue === 'dispatch' && route.mode === 'action' && route.id) {
    const mode = MODES_DECISION.find((m) => m === route.action) ?? null;
    if (!mode) {
      return (
        <div className="space-y-4">
          <FilAriane elements={arianeModule('dispatch', 'Dispatch', { libelle: 'Voyage' })} />
          <SansDonnees message="Action inconnue" detail={`« ${route.action} » n'est pas une décision du Dispatch.`} />
        </div>
      );
    }
    const v = (voyages ?? []).find((x) => x.id === route.id) ?? null;
    const r = recommandations.get(route.id) ?? null;
    const raison = aReaffecter.find((x) => x.voyage.id === route.id)?.raison;
    const interdit = voyages === null ? null
      : !v || !r ? 'Ce voyage n\'est pas dans les recommandations du shift choisi (date, site, shift). Revenir au Dispatch.'
        : !peutEcrire ? 'Droit d\'écriture sur les voyages requis.'
          : null;
    return (
      <FenetreDecision key={voyages === null ? 'lecture' : 'lu'} mode={mode} voyageId={route.id} reference={v?.reference ?? 'Voyage'}
        recommandation={r} raison={raison} camions={camionsSite} chauffeurs={chauffeursDispo} engins={enginsSite}
        version={versions.get(route.id) ?? 0} versRetour={adresseOnglet(dernierOnglet.current)}
        chargement={voyages === null} interdit={interdit} onDecide={charger} etats={etats}
        voyagePasse={Boolean(v && v.planned_date < aujourdhui())} />
    );
  }

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h2 className="text-2xl font-black text-texte">Dispatch</h2>
          <p className="text-texte-3">Centre de contrôle : le système recommande, le dispatcher décide ; chaque décision est historisée</p>
          <AideEcran vue="dispatch" className="mt-2" />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input type="date" value={date} onChange={(e) => setDate(e.target.value)} aria-label="Date" className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm" />
          <select value={site} onChange={(e) => setSite(e.target.value)} aria-label="Site de chargement" className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm" disabled={Boolean(siteId) || sites.length === 0}>
            {sites.length === 0 && <option value="">Aucun site</option>}
            {sites.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </select>
          <select value={shift} onChange={(e) => setShift(e.target.value)} aria-label="Shift" title="Filtre : shift configuré (l'état du shift est dans l'onglet Shift)" disabled={shifts.length === 0} className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm">
            {shifts.length === 0 && <option value="">Aucun shift</option>}
            {shifts.map((s) => <option key={s.id} value={s.id}>Shift {s.display_name}</option>)}
          </select>
          {pret && <ImpressionFichesPoste date={date} site={site} shift={shift} />}
        </div>
      </div>

      {aucunSite && <ReferentielVide>{SANS_SITE} Le dispatch prépare ensuite les voyages de ce site.</ReferentielVide>}
      {aucunShift && <ReferentielVide>{SANS_SHIFT} <LienVue vue="shifts">Ouvrir la gestion des shifts</LienVue></ReferentielVide>}
      {erreur && <p className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">{erreur}</p>}
      {erreurSanctions && <p role="alert" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreurSanctions}</TexteErreur></p>}

      {pret && <TableauDeBordDispatch date={date} site={site} shift={shift} actualisation={actualisation}
        onFiltre={(v) => { setVue(v); setOnglet('voyages'); }} />}

      <div role="tablist" aria-label="Centre de contrôle" className="flex flex-wrap gap-1 border-b border-bordure">
        {ONGLETS_DISPATCH.map((o) => (
          <button key={o.cle} role="tab" aria-selected={onglet === o.cle} onClick={() => setOnglet(o.cle)}
            className={`-mb-px border-b-2 px-4 py-2 text-sm font-semibold ${onglet === o.cle ? 'border-action text-action-doux-texte' : 'border-transparent text-texte-3 hover:text-texte'}`}>
            {o.libelle}
          </button>
        ))}
      </div>

      {onglet === 'affectations' && (
        <>
          <Panneau
            titre={`Recommandations (${aAffecter.length})`}
            action={peutEcrire && acceptables.length > 0 && (
              <div className="flex flex-wrap gap-2">
                <button onClick={() => affecterEnGroupe(selectionnes.map((v) => v.id))} disabled={enCours || selectionnes.length === 0} className="flex items-center gap-2 rounded-xl border border-succes-point bg-surface px-4 py-2 text-sm font-bold text-succes-texte disabled:opacity-50">
                  <Check className="h-4 w-4" /> Accepter la sélection ({selectionnes.length})
                </button>
                <button onClick={() => affecterEnGroupe(acceptables.map((v) => v.id))} disabled={enCours} className="flex items-center gap-2 rounded-xl bg-action px-4 py-2 text-sm font-bold text-action-texte hover:bg-action-survol disabled:opacity-50">
                  <Check className="h-4 w-4" /> Tout accepter ({acceptables.length})
                </button>
              </div>
            )}
          >
            {voyages === null ? (
              <div className="flex h-24 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-action-doux border-t-action" /></div>
            ) : aAffecter.length === 0 ? (
              <SansDonnees message="Aucun voyage à affecter" detail="Tous les voyages du shift ont un camion, ou aucun voyage n'est préparé (onglet Shift et préparation)." />
            ) : (
              <div className="overflow-x-auto">
                <table className={TABLEAU}>
                  <thead>
                    <tr className="border-b border-bordure text-left text-texte-3">
                      {peutEcrire && <th className={`${ENTETE_COLONNE} w-8`}><span className="sr-only">Sélection</span></th>}
                      <th className={ENTETE_COLONNE}>Voyage</th>
                      <th className={ENTETE_COLONNE}>Destination</th>
                      <th className={ENTETE_COLONNE}>Recommandation et raisons</th>
                      {peutEcrire && <th className={ENTETE_COLONNE}>Décision</th>}
                    </tr>
                  </thead>
                  <tbody>
                    {aAffecter.map((v) => {
                      const r = recommandations.get(v.id);
                      const suspendu = suspendus.has(v.id);
                      const cible = v.id === voyageCible;
                      return (
                        <tr key={v.id} ref={cible ? amenerCible(v.id) : undefined} aria-current={cible ? 'true' : undefined} data-voyage-cible={cible ? 'oui' : undefined}
                          className={`${LIGNE_TABLEAU} align-top ${cible ? 'bg-action-doux/60 outline outline-2 -outline-offset-2 outline-action' : ''}`}>
                          {peutEcrire && (
                            <td className={CELLULE}>
                              {r && !r.impossible && r.camion && r.chauffeur && !suspendu && (
                                <input type="checkbox" aria-label={`Sélectionner ${v.reference}`} checked={selection.has(v.id)}
                                  onChange={(e) => {
                                    const suite = new Set(selection);
                                    if (e.target.checked) suite.add(v.id); else suite.delete(v.id);
                                    setSelection(suite);
                                  }} />
                              )}
                            </td>
                          )}
                          <td className={`${CELLULE} font-semibold text-texte`}><a href={avecContexte(routeDetail('trips', v.id), { date })} className="hover:underline">{v.reference}</a>{suspendu && <span className="ml-2"><Puce teinte="rouge">Suspendu</Puce></span>}</td>
                          <td className={`${CELLULE} text-texte-2`}>{nomSite.get(v.arrival_site_id ?? '') ?? '—'}</td>
                          <td className={CELLULE}>{ligneRecommandation(r)}</td>
                          {peutEcrire && r && (
                            <td className={`${CELLULE} whitespace-nowrap`}>
                              {!r.impossible && !suspendu && (
                                <button onClick={() => accepter([v.id])} disabled={enCours} className="mr-1 rounded-lg bg-succes-doux px-2.5 py-1.5 text-xs font-semibold text-succes-texte hover:bg-succes-doux/70" aria-label={`Accepter ${v.reference}`}>
                                  <Check className="inline h-3.5 w-3.5" /> Accepter
                                </button>
                              )}
                              <button onClick={() => naviguer(routeAction('dispatch', v.id, 'modifiee'))} className="mr-1 rounded-lg bg-attention-doux px-2.5 py-1.5 text-xs font-semibold text-attention-texte hover:bg-attention-doux/70" aria-label={`Modifier ${v.reference}`}>
                                <PenLine className="inline h-3.5 w-3.5" /> Modifier
                              </button>
                              <button onClick={() => naviguer(routeAction('dispatch', v.id, 'refusee'))} className="rounded-lg bg-danger-doux px-2.5 py-1.5 text-xs font-semibold text-danger-texte hover:bg-danger-doux/70" aria-label={`Refuser ${v.reference}`}>
                                <X className="inline h-3.5 w-3.5" /> Refuser
                              </button>
                            </td>
                          )}
                        </tr>
                      );
                    })}
                  </tbody>
                </table>
              </div>
            )}
          </Panneau>

          {rapport && (
            <Panneau titre="Rapport de l'affectation groupée" action={<button onClick={() => setRapport(null)} className="text-sm text-texte-3 hover:text-texte">Fermer</button>}>
              <p className="mb-2 text-sm text-texte-2">
                {rapport.filter((l) => l.resultat === 'affecte').length} voyage(s) affecté(s), {rapport.filter((l) => l.resultat === 'refuse').length} refusé(s) par le serveur. Un refus n'annule que son voyage.
              </p>
              <ul className="divide-y divide-bordure text-sm" aria-label="Rapport par voyage">
                {rapport.map((l, i) => (
                  <li key={`${l.trip_id ?? 'x'}-${i}`} className="flex flex-wrap items-center gap-2 py-2">
                    <span className="font-semibold text-texte">{l.reference ?? 'Voyage inconnu'}</span>
                    <Puce teinte={l.resultat === 'affecte' ? 'vert' : 'rouge'}>{l.resultat === 'affecte' ? 'Affecté' : 'Refusé'}</Puce>
                    {l.raison && <span className="text-texte-2">{l.raison}</span>}
                  </li>
                ))}
              </ul>
            </Panneau>
          )}

          {aReaffecter.length > 0 && (
            <Panneau titre={`À réaffecter (${aReaffecter.length})`}>
              <ul className="divide-y divide-bordure">
                {aReaffecter.map(({ voyage: v, raison }) => {
                  const r = recommandations.get(v.id);
                  return (
                    <li key={v.id} className="flex flex-wrap items-start justify-between gap-3 py-3 text-sm">
                      <div>
                        <p className="font-semibold text-texte">{v.reference} <span className="ml-2 font-medium text-danger-texte">{raison}</span></p>
                        <p className="text-texte-3">Actuel : {camionParId.get(v.vehicle_id ?? '')?.registration ?? '—'} · {chauffeurParId.get(v.driver_id ?? '')?.name ?? '—'}</p>
                        <div className="mt-1">{ligneRecommandation(r)}</div>
                      </div>
                      {peutEcrire && r && (
                        <button onClick={() => naviguer(routeAction('dispatch', v.id, 'reaffectation'))} className="rounded-lg bg-attention-doux px-3 py-1.5 text-xs font-semibold text-attention-texte hover:bg-attention-doux/70">
                          Réaffecter
                        </button>
                      )}
                    </li>
                  );
                })}
              </ul>
            </Panneau>
          )}
          {pret && <EtatsCamionsDispatch camions={camionsDuSite} etats={etats} immobilises={immobilises} erreur={erreurEtats} heure={heure}
            datePassee={date < aujourdhui()} />}
          <Provenance source="voyages du shift, flotte, immobilisations, état opérationnel calculé (v_etats_flotte, D-277), habilitations et chauffeurs ; recommandation par règles fixes (camion le moins chargé, chauffeur habituel sur 14 jours, file de chargement la plus courte) ; décisions historisées" heure={heure} />
          {site && <SimulationScenarios date={date} site={site} shift={shift} shifts={shifts} nomSite={nomSite} camionsDisponibles={camionsSite.length} />}
        </>
      )}

      {onglet === 'recommandations' && pret && (
        <>
          {/* D-244 : proposition optimisee sur une page a part (Pilotage, Previsions). */}
          <button onClick={() => naviguer({ vue: 'previsions', mode: 'liste', requete: { onglet: 'dispatch', date, site, shift } })}
            className="rounded-xl border border-bordure px-3 py-2 text-sm font-semibold">
            Proposition optimisée
          </button>
          <PanneauRecommandations date={date} site={site} shift={shift} peutEcrire={peutEcrire} actualisation={actualisation} onModifie={charger} />
        </>
      )}

      {onglet === 'simulation' && (
        <ListeSimulations site={site} nomSite={nomSite} shifts={shifts} />
      )}

      {onglet === 'ressources' && pret && (
        <RessourcesDispatch date={date} site={site} shift={shift} actualisation={actualisation} />
      )}

      {onglet === 'voyages' && (
        <><BandeauContexte nomCamion={(id) => camionParId.get(id)?.registration ?? null} nomChauffeur={(id) => chauffeurParId.get(id)?.name ?? null} />
        <VoyagesParEtat voyages={(voyages ?? []).filter(correspondRessources(contexteDepuisRequete(route.requete)))} vue={vue} setVue={setVue} suspendus={suspendus} aReaffecter={aReaffecterIds}
          peutEcrire={peutEcrire} libelle={libelleVoyage} onModifie={charger} /></>
      )}

      {onglet === 'supervision' && pret && (
        <SupervisionDispatch date={date} site={site} shift={shift} actualisation={actualisation}
          camion={(id) => camionParId.get(id ?? '')?.registration ?? '—'} chauffeur={(id) => chauffeurParId.get(id ?? '')?.name ?? '—'} />
      )}

      {onglet === 'shift' && pret && (
        <PanneauShift date={date} site={site} shift={shift} libelle={libelleShift}
          destinations={sites.filter((s) => s.id !== site).map((s) => ({ id: s.id, name: s.name }))}
          peutEcrire={peutEcrire} nonTermines={nonTermines} actualisation={actualisation} onModifie={charger} />
      )}

      {onglet === 'journal' && (
        <JournalDispatch decisions={decisions} suspensions={suspensions} reference={(id) => referenceDe.get(id)}
          camion={(id) => camionParId.get(id ?? '')?.registration} chauffeur={(id) => chauffeurParId.get(id ?? '')?.name} />
      )}

    </div>
  );
};
