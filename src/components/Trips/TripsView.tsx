import { useCallback, useEffect, useMemo, useState, type KeyboardEvent, type ReactNode } from 'react';
import { AlertTriangle, ArrowDownToLine, CalendarClock, CheckCircle2, Download, FileText, Package, Plus, Printer, Search, Truck } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { lireImmatriculations } from '../../lib/immatriculations';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { SANS_SITE } from '../ui/referentiels';
import { TonnageVerite } from '../ui/Verite';
import { buildCSV } from '../../lib/exports';
import { ETATS, PHASES, estEtat, phaseDe, tonnageVoyage, type Phase } from './cycle';
import { chargerTonnages, type TonnageVoyage } from '../../lib/tonnage';
import { COLONNES_VOYAGE, type Voyage } from './types';
import { NouveauVoyage, type Option } from './NouveauVoyage';
import { RapportsVoyages } from './RapportsVoyages';
import { EtapesDeclarees } from './EtapesDeclarees';
import { ONGLETS_VOYAGES, estPhase, ongletDepuisRequete } from './centreVoyages';
import { VueEnsembleVoyages } from './VueEnsembleVoyages';
import { RotationsVoyages } from './RotationsVoyages';
import { TicketsVoyages } from './TicketsVoyages';
import { ControlesVoyages } from './ControlesVoyages';
import { adresseCanonique, ecrireRoute, memoriserRequeteListe, naviguer, routeDetail, routeNouveau, useRoute } from '../ui/routeur';
import { STATUTS_ADMIN, estStatutAdmin, motifsStatut, type StatutAdmin, type StatutRotation } from './statutAdministratif';
import { DetailVoyage } from '../Operations/DetailVoyage';
import { ActionVoyage } from '../Operations/ActionVoyage';
import { avecContexte, contexteDepuisRequete, correspondRessources } from '../Operations/journal';
import { BandeauContexte } from '../Operations/BandeauContexte';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { ImpressionFicheEcartVoyage } from './EcartsRotation';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { CELLULE, ENTETE_COLONNE, LIGNE_OUVRABLE, LIGNE_TABLEAU, TABLEAU, ligneOuvrable } from '../ui/tableau';
import { AideEcran } from '../ui/AideEcran';
import { TexteErreur } from '../ui/Etats';
import { TEINTES_CARTE, type TeinteCarte } from '../ui/CarteIndicateur';

const TUILE_PHASE: Record<Phase, { teinte: TeinteCarte; icone: ReactNode }> = {
  prevu: { teinte: 'gris', icone: <CalendarClock className="h-5 w-5" /> },
  chargement: { teinte: 'orange', icone: <Package className="h-5 w-5" /> },
  route: { teinte: 'bleu', icone: <Truck className="h-5 w-5" /> },
  dechargement: { teinte: 'violet', icone: <ArrowDownToLine className="h-5 w-5" /> },
  livre: { teinte: 'vert', icone: <CheckCircle2 className="h-5 w-5" /> },
  exception: { teinte: 'rouge', icone: <AlertTriangle className="h-5 w-5" /> },
};
import { TitreModule } from '../ui/TitreModule';

// Voyages & Rotations (etape 2 de la reprise, CDC 12). Les voyages du jour
// choisi, par phase du cycle ; chaque changement d'etat passe par la fiche
// du voyage et la fonction serveur avancer_voyage.

const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

interface Vehicule { id: string; registration: string; vehicle_type: string; status: string }
interface Chauffeur { id: string; name: string; status: string | null }
interface Shift { id: string; display_name: string }

// Aiguillage (D-088, pages D-090) : registre par etat, fiche operationnelle
// du voyage (#/trips/<id>) et ses actions (#/trips/<id>/<action>).
export const TripsView = () => {
  const route = useRoute();
  // Geste 3 du socle des fiches (D-138) : #/trips/fiche/saisir?numero=...
  if (route.vue === 'trips' && route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue="trips" numeroInitial={route.requete.numero ?? ''} />;
  }
  // D-179 : FER vierge (voyage, camion et chauffeur notes a la main) ; preremplie depuis la fiche du voyage.
  if (route.vue === 'trips' && route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    return (
      <ImpressionFiche type="ecart_rotation" module="trips" vue="trips" titre="Imprimer une fiche d'écart de rotation (FER)"
        description="Feuille vierge : l'agent note la référence du voyage, le camion, le chauffeur et chaque écart constaté ; le chef d'exploitation vise. Depuis la fiche d'un voyage, « Signaler un écart (FER) » imprime la feuille préremplie."
        libelleAgent="Agent qui constate" />
    );
  }
  if (route.vue === 'trips' && route.mode === 'action' && route.id && route.action === 'ecart') return <ImpressionFicheEcartVoyage tripId={route.id} />;
  if (route.vue === 'trips' && route.mode === 'detail' && route.id) return <DetailVoyage id={route.id} />;
  if (route.vue === 'trips' && route.mode === 'action' && route.id && route.action) return <ActionVoyage id={route.id} action={route.action} />;
  return <CentreVoyages />;
};

// Centre de suivi du cycle de transport (R7-2) : une seule lecture des voyages
// du jour, presentee par onglets (vue d'ensemble, liste, etapes, ecarts,
// rapports) ; l'onglet et le filtre de phase sont portes par l'adresse.
const CentreVoyages = () => {
  const route = useRoute();
  const contexte = contexteDepuisRequete(route.requete);
  const { hasPermission } = useAuth();
  const { siteId, sites, aucunSite } = useSite();
  const peutEcrire = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const [date, setDate] = useState(() => (/^\d{4}-\d{2}-\d{2}$/.test(contexte.date ?? '') ? contexte.date as string : aujourdhui()));
  const onglet = ongletDepuisRequete(route.requete);
  const phase: Phase | 'toutes' = estPhase(route.requete.phase) ? route.requete.phase : 'toutes';
  const [recherche, setRecherche] = useState('');
  const [voyages, setVoyages] = useState<Voyage[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [vehicules, setVehicules] = useState<Vehicule[]>([]);
  // Immatriculations lisibles sans le droit Flotte (annuaire D-281) : affichage seulement.
  const [immatriculations, setImmatriculations] = useState<Map<string, string>>(new Map());
  const [chauffeurs, setChauffeurs] = useState<Chauffeur[]>([]);
  const [shifts, setShifts] = useState<Shift[]>([]);
  // Creation de voyage en page dediee (lot T4) : /operations/voyages/nouveau.
  const creation = route.vue === 'trips' && route.mode === 'nouveau';
  const [fiches, setFiches] = useState<Map<string, { fiche_id: string; numero: string; etat: string }>>(new Map());
  // Statut administratif calcule (lot T3, v_rotations_statut) ; filtre porte par l'adresse (?statut=).
  const [statuts, setStatuts] = useState<Map<string, StatutRotation>>(new Map());
  const [erreurStatuts, setErreurStatuts] = useState('');
  const filtreStatut: StatutAdmin | '' = estStatutAdmin(route.requete.statut) ? route.requete.statut : '';
  const choisirStatut = (statut: string) =>
    naviguer(ecrireRoute({ vue: 'trips', mode: 'liste', requete: { ...route.requete, onglet: 'voyages', statut } }), { remplacer: true });
  // Retour depuis la fiche d'un voyage : meme onglet et memes filtres (routeListe).
  const requeteCle = JSON.stringify(route.requete);
  useEffect(() => { memoriserRequeteListe('trips', JSON.parse(requeteCle) as Record<string, string>); }, [requeteCle]);
  const adresseOnglet = (id: string, extra: Record<string, string> = {}) =>
    ecrireRoute({ vue: 'trips', mode: 'liste', requete: { ...route.requete, onglet: id, ...extra } });
  const choisirPhase = (p: Phase | 'toutes') =>
    naviguer(adresseOnglet('voyages', { phase: p === 'toutes' ? '' : p }), { remplacer: onglet === 'voyages' });
  // Onglets au clavier (motif ARIA « tabs ») : fleches, Debut, Fin ; l'onglet suit le focus.
  const naviguerOnglets = (e: KeyboardEvent<HTMLElement>) => {
    const ids = ONGLETS_VOYAGES.map(([id]) => id);
    const i = ids.indexOf(onglet);
    const cible = e.key === 'ArrowRight' ? ids[(i + 1) % ids.length] : e.key === 'ArrowLeft' ? ids[(i - 1 + ids.length) % ids.length]
      : e.key === 'Home' ? ids[0] : e.key === 'End' ? ids[ids.length - 1] : null;
    if (!cible) return;
    e.preventDefault();
    naviguer(adresseOnglet(cible));
    window.requestAnimationFrame(() => document.getElementById(`onglet-voyages-${cible}`)?.focus());
  };

  useEffect(() => {
    Promise.all([
      supabase.from('vehicles').select('id, registration, vehicle_type, status').order('registration'),
      supabase.from('drivers').select('id, name, status').order('name'),
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
      lireImmatriculations(),
    ]).then(([v, c, s, im]) => {
      setVehicules((v.data ?? []) as Vehicule[]);
      setImmatriculations(new Map(im.engins.map((x) => [x.id, x.registration])));
      setChauffeurs((c.data ?? []) as Chauffeur[]);
      setShifts((s.data ?? []) as Shift[]);
    });
  }, []);

  const charger = useCallback(async () => {
    let requete = supabase.from('trips').select(COLONNES_VOYAGE).eq('planned_date', date).order('reference');
    if (siteId) requete = requete.or(`departure_site_id.eq.${siteId},arrival_site_id.eq.${siteId}`);
    const { data, error } = await requete;
    if (error) {
      // Echec de lecture : la liste precedente (meme date, meme site) reste affichee
      // avec l'heure de sa lecture ; sans lecture reussie, rien n'est presente comme vide.
      setErreur('Voyages indisponibles : ' + error.message);
      return;
    } else {
      setErreur('');
      const lus = (data ?? []) as Voyage[];
      // Tonnage des voyages livres lu a la source unique (D-192).
      let tonnages = new Map<string, TonnageVoyage>();
      try { tonnages = await chargerTonnages(lus.map((v) => v.id)); } catch { /* repli sur les colonnes du voyage */ }
      setVoyages(lus.map((v) => (tonnages.has(v.id) ? { ...v, tonnage_source: tonnages.get(v.id)! } : v)));
      // Fiche FR de chaque voyage (D-138) : lien vers la fiche d'origine.
      const ids = ((data ?? []) as Voyage[]).map((v) => v.id);
      const rf = ids.length ? await supabase.from('v_voyages_fiches').select('trip_id, fiche_id, numero, etat').in('trip_id', ids) : null;
      setFiches(new Map(((rf?.data ?? []) as { trip_id: string; fiche_id: string; numero: string; etat: string }[]).map((x) => [x.trip_id, x])));
      const rs = ids.length
        ? await supabase.from('v_rotations_statut').select('trip_id, statut_administratif, pieces_manquantes, controles_ouverts, cloture_possible').in('trip_id', ids)
        : null;
      setErreurStatuts(rs?.error ? `Statut administratif indisponible : ${rs.error.message}` : '');
      setStatuts(new Map(((rs?.data ?? []) as StatutRotation[]).map((x) => [x.trip_id, x])));
    }
    setHeure(new Date());
  }, [date, siteId]);

  useEffect(() => {
    // Nouvelle date ou nouveau site : la liste d'une autre date n'est jamais montree.
    setVoyages(null); setErreur(''); setHeure(null);
    charger();
    const minuterie = window.setInterval(charger, 60_000);
    return () => window.clearInterval(minuterie);
  }, [charger]);

  const noms = useMemo(() => ({
    vehicule: new Map([...immatriculations, ...vehicules.map((v): [string, string] => [v.id, v.registration])]),
    chauffeur: new Map(chauffeurs.map((c) => [c.id, c.name])),
    site: new Map(sites.map((s) => [s.id, s.name])),
    shift: new Map(shifts.map((s) => [s.id, s.display_name])),
  }), [vehicules, immatriculations, chauffeurs, sites, shifts]);
  const nom = (carte: Map<string, string>, id: string | null) => (id ? carte.get(id) ?? '—' : '—');
  const nomVehicule = useCallback((id: string | null) => (id ? noms.vehicule.get(id) ?? '—' : '—'), [noms]);
  const nomChauffeur = useCallback((id: string | null) => (id ? noms.chauffeur.get(id) ?? '—' : '—'), [noms]);
  const nomSite = useCallback((id: string | null) => (id ? noms.site.get(id) ?? '—' : '—'), [noms]);
  const nomPoste = useCallback((id: string | null) => (id ? noms.shift.get(id) ?? '—' : '—'), [noms]);
  // Postes lus dans l'ordre work_shifts.shift_order : leur rang ordonne les rotations.
  const ordrePoste = useCallback((id: string | null) => {
    const i = id ? shifts.findIndex((x) => x.id === id) : -1;
    return i < 0 ? Number.MAX_SAFE_INTEGER : i;
  }, [shifts]);
  const ouvrir = (v: Voyage) => naviguer(avecContexte(routeDetail('trips', v.id), { ...contexte, date }));

  const parPhase = useMemo(() => {
    const compte: Record<Phase, number> = { prevu: 0, chargement: 0, route: 0, dechargement: 0, livre: 0, exception: 0 };
    // Retenu et provisoire jamais additionnes (doc 18 section 2.5) ; null tant
    // qu'aucun voyage n'en porte (pas de « 0 t » sans donnee).
    const tonnes: { retenu: number | null; provisoire: number | null } = { retenu: null, provisoire: null };
    for (const v of voyages ?? []) {
      const p = phaseDe(v.etat);
      compte[p] += 1;
      const t = p === 'livre' ? tonnageVoyage(v) : null;
      if (t) { const k = t.nature === 'retenu' ? 'retenu' : 'provisoire'; tonnes[k] = (tonnes[k] ?? 0) + t.valeur; }
    }
    return { compte, tonnes };
  }, [voyages]);

  const visibles = useMemo(() => {
    const filtre = recherche.trim().toLowerCase();
    return (voyages ?? []).filter((v) => {
      if (phase !== 'toutes' && phaseDe(v.etat) !== phase) return false;
      if (filtreStatut && statuts.get(v.id)?.statut_administratif !== filtreStatut) return false;
      if (!correspondRessources({ camion: contexte.camion, chauffeur: contexte.chauffeur })(v)) return false;
      if (!filtre) return true;
      return [v.reference, nom(noms.vehicule, v.vehicle_id), nom(noms.chauffeur, v.driver_id)]
        .some((t) => t.toLowerCase().includes(filtre));
    });
  }, [voyages, phase, recherche, noms, contexte.camion, contexte.chauffeur, filtreStatut, statuts]);

  const exporter = () => {
    const lignes = visibles.map((v) => {
      const t = tonnageVoyage(v);
      return {
        Reference: v.reference,
        Date: v.planned_date,
        Etat: estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat ?? '',
        Statut_administratif: (() => { const st = statuts.get(v.id)?.statut_administratif; return estStatutAdmin(st) ? STATUTS_ADMIN[st].libelle : ''; })(),
        Pieces_et_controles: motifsStatut(statuts.get(v.id)),
        Camion: nom(noms.vehicule, v.vehicle_id),
        Chauffeur: nom(noms.chauffeur, v.driver_id),
        Chargeuse: nom(noms.vehicule, v.loader_vehicle_id),
        Origine: nom(noms.site, v.departure_site_id),
        Destination: nom(noms.site, v.arrival_site_id),
        Tonnage: t ? t.valeur : '',
        Nature_tonnage: t ? t.nature : '',
      };
    });
    const lien = document.createElement('a');
    lien.href = URL.createObjectURL(new Blob(['﻿' + buildCSV(lignes)], { type: 'text/csv;charset=utf-8' }));
    lien.download = `voyages-${date}.csv`;
    lien.click();
    URL.revokeObjectURL(lien.href);
  };

  const options = (liste: Vehicule[], types: string[]): Option[] =>
    liste.filter((v) => types.includes(v.vehicle_type) && v.status === 'active').map((v) => ({ id: v.id, libelle: v.registration }));

  if (creation) {
    return (
      <NouveauVoyage
        date={date}
        sites={sites}
        camions={options(vehicules, ['tipper', 'flatbed', 'tanker'])}
        chauffeurs={chauffeurs.filter((c) => c.status === 'active').map((c) => ({ id: c.id, libelle: c.name }))}
        chargeuses={options(vehicules, ['loader', 'excavator'])}
        shifts={shifts.map((s) => ({ id: s.id, libelle: s.display_name }))}
      />
    );
  }

  const cartesPhases = (
    <div className="grid grid-cols-2 gap-3 md:grid-cols-3 xl:grid-cols-7">
      <button
        onClick={() => choisirPhase('toutes')}
        aria-pressed={phase === 'toutes'}
        className={`flex items-center gap-3 rounded-2xl border p-4 text-left shadow-carte transition ${TEINTES_CARTE.bleu.fond} ${phase === 'toutes' ? 'border-action ring-2 ring-action/40' : 'border-bordure hover:border-bordure-forte'}`}
      >
        <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${TEINTES_CARTE.bleu.pastille} ${TEINTES_CARTE.bleu.icone}`} aria-hidden="true"><Truck className="h-5 w-5" /></span>
        <span className="min-w-0">
          <span className="block text-sm font-semibold text-texte">Tous les voyages</span>
          <span className="block text-2xl font-extrabold tabular-nums text-texte">{voyages?.length ?? '—'}</span>
        </span>
      </button>
      {(Object.keys(PHASES) as Phase[]).map((p) => (
        <button
          key={p}
          onClick={() => choisirPhase(p)}
          aria-pressed={phase === p}
          className={`flex items-center gap-3 rounded-2xl border p-4 text-left shadow-carte transition ${TEINTES_CARTE[TUILE_PHASE[p].teinte].fond} ${phase === p ? 'border-action ring-2 ring-action/40' : 'border-bordure hover:border-bordure-forte'}`}
        >
          <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${TEINTES_CARTE[TUILE_PHASE[p].teinte].pastille} ${TEINTES_CARTE[TUILE_PHASE[p].teinte].icone}`} aria-hidden="true">{TUILE_PHASE[p].icone}</span>
          <span className="min-w-0">
          <span className="block text-sm font-semibold text-texte">{PHASES[p].libelle}</span>
          <span className="block text-2xl font-extrabold tabular-nums text-texte">{voyages ? parPhase.compte[p] : '—'}</span>
          {p === 'livre' && voyages && (
            <p className="flex flex-wrap gap-1 text-xs">
              {parPhase.tonnes.retenu !== null && <TonnageVerite valeur={parPhase.tonnes.retenu} nature="retenu" decimales={0} />}
              {parPhase.tonnes.provisoire !== null && <TonnageVerite valeur={parPhase.tonnes.provisoire} nature="provisoire" decimales={0} />}
              {parPhase.tonnes.retenu === null && parPhase.tonnes.provisoire === null && parPhase.compte.livre > 0 && <span className="text-texte-3">sans tonnage</span>}
            </p>
          )}
          </span>
        </button>
      ))}
    </div>
  );

  // Actions rapides de la vue d'ensemble (maquette Voyages & Rotations), selon les droits.
  const actionsRapides = (
    <Panneau titre="Actions rapides">
      <div className="grid grid-cols-2 gap-2">
        {peutEcrire && (
          <button type="button" onClick={() => naviguer(avecContexte(routeNouveau('trips'), contexte))}
            className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte hover:border-action">
            <Plus className="h-5 w-5 text-action" aria-hidden="true" /> Nouveau voyage
          </button>
        )}
        {peutEcrire && (
          <a href={routeSaisieFiche('trips')} className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte hover:border-action">
            <FileText className="h-5 w-5 text-action" aria-hidden="true" /> Saisir une fiche
          </a>
        )}
        {peutEcrire && (
          <a href={adresseCanonique('#/trips/fiche/imprimer')} className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte hover:border-action">
            <Printer className="h-5 w-5 text-action" aria-hidden="true" /> Imprimer une fiche d'écart
          </a>
        )}
        <button type="button" onClick={exporter} disabled={visibles.length === 0}
          className="flex flex-col items-center gap-1 rounded-xl border border-bordure bg-surface p-3 text-center text-xs font-semibold text-texte hover:border-action disabled:opacity-50">
          <Download className="h-5 w-5 text-action" aria-hidden="true" /> Exporter
        </button>
      </div>
    </Panneau>
  );

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <TitreModule titre={<>Voyages & Rotations</>} sousTitre={<>Cycle de chaque voyage, de l'affectation à l'acceptation des tonnes</>} />
          <AideEcran vue="trips" className="mt-2" />
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input
            type="date"
            value={date}
            onChange={(e) => setDate(e.target.value)}
            className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm"
            aria-label="Date des voyages"
          />
          <button onClick={exporter} disabled={visibles.length === 0} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm hover:bg-surface-2 disabled:opacity-50">
            <Download className="h-4 w-4" /> Exporter
          </button>
          {peutEcrire && (
            <a href={adresseCanonique('#/trips/fiche/imprimer')} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm hover:bg-surface-2">
              <Printer className="h-4 w-4" /> Imprimer une fiche d'écart
            </a>
          )}
          {peutEcrire && (
            <a href={routeSaisieFiche('trips')} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-3 py-2 text-sm font-medium shadow-sm hover:bg-surface-2">
              <FileText className="h-4 w-4" /> Saisir une fiche
            </a>
          )}
          {peutEcrire && (
            <button onClick={() => naviguer(avecContexte(routeNouveau('trips'), contexte))} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-action-texte shadow">
              <Plus className="h-4 w-4" /> Nouveau voyage
            </button>
          )}
        </div>
      </div>

      {aucunSite && <ReferentielVide>{SANS_SITE} Un voyage relie un site de chargement à un site de déchargement.</ReferentielVide>}

      <nav role="tablist" aria-label="Onglets de Voyages & Rotations" className="flex flex-wrap gap-2" onKeyDown={naviguerOnglets}>
        {ONGLETS_VOYAGES.map(([id, texte]) => (
          <a key={id} id={`onglet-voyages-${id}`} role="tab" aria-selected={onglet === id} aria-controls="panneau-voyages"
            tabIndex={onglet === id ? 0 : -1} href={adresseOnglet(id)}
            className={`rounded-xl px-4 py-2 text-sm font-semibold shadow-carte ${onglet === id ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`}>{texte}</a>
        ))}
      </nav>

      {/* Erreurs de lecture communes a tous les onglets : jamais masquees par un etat vide. */}
      {erreur && (
        <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte">
          <TexteErreur>{voyages === null ? erreur : `${erreur}. Liste de la dernière lecture réussie${heure ? ` (${heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })})` : ''}.`}</TexteErreur>
        </p>
      )}
      {erreurStatuts && <p role="alert" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreurStatuts}</TexteErreur></p>}

      <div id="panneau-voyages" role="tabpanel" aria-labelledby={`onglet-voyages-${onglet}`}>
      {voyages === null && erreur ? null : (<>
      {onglet === 'ensemble' && (
        <VueEnsembleVoyages date={date} site={siteId ?? ''} voyages={voyages} statuts={statuts} erreurStatuts={erreurStatuts} heure={heure} cartesPhases={cartesPhases}
          actionsRapides={actionsRapides}
          nomVehicule={nomVehicule} nomChauffeur={nomChauffeur} nomSite={nomSite} adresseOnglet={adresseOnglet} ouvrir={ouvrir} />
      )}

      {onglet === 'rotations' && (
        <RotationsVoyages voyages={voyages} statuts={statuts} heure={heure}
          nomVehicule={nomVehicule} nomChauffeur={nomChauffeur} nomPoste={nomPoste} ordrePoste={ordrePoste} ouvrir={ouvrir} />
      )}

      {onglet === 'etapes' && <EtapesDeclarees />}

      {onglet === 'tickets' && <TicketsVoyages voyages={voyages} relu={heure} nomVehicule={nomVehicule} ouvrir={ouvrir} />}

      {onglet === 'ecarts' && (
        <ControlesVoyages voyages={voyages} statuts={statuts} erreurStatuts={erreurStatuts} heure={heure} peutEcrire={peutEcrire}
          fiches={fiches} nomVehicule={nomVehicule} nomChauffeur={nomChauffeur} ouvrir={ouvrir} />
      )}

      {onglet === 'rapports' && <RapportsVoyages />}

      {onglet === 'voyages' && (<div className="space-y-6">
      <BandeauContexte nomCamion={(id) => nom(noms.vehicule, id)} nomChauffeur={(id) => nom(noms.chauffeur, id)} />

      {cartesPhases}

      <Panneau
        titre={phase === 'toutes' ? 'Voyages du jour' : PHASES[phase].libelle}
        action={
          <div className="flex flex-wrap items-center gap-2">
          <select value={filtreStatut} onChange={(e) => choisirStatut(e.target.value)} aria-label="Statut administratif"
            className="rounded-xl border border-bordure bg-surface px-3 py-2 text-sm">
            <option value="">Tous les statuts administratifs</option>
            {(Object.keys(STATUTS_ADMIN) as StatutAdmin[]).map((k) => <option key={k} value={k}>{STATUTS_ADMIN[k].libelle}</option>)}
          </select>
          <label className="relative">
            <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" />
            <input
              value={recherche}
              onChange={(e) => setRecherche(e.target.value)}
              placeholder="Référence, camion, chauffeur"
              className="w-64 rounded-xl border border-bordure py-2 pl-9 pr-3 text-sm"
            />
          </label>
          </div>
        }
      >
        {voyages === null ? (
          <div className="flex h-32 items-center justify-center"><div className="h-8 w-8 animate-spin rounded-full border-4 border-action-doux border-t-action" /></div>
        ) : visibles.length === 0 ? (
          <SansDonnees message="Aucun voyage" detail={voyages.length === 0 ? 'Aucun voyage prévu à cette date pour ce périmètre.' : 'Aucun voyage ne correspond au filtre.'} />
        ) : (
          <div className="overflow-x-auto">
            <table className={TABLEAU}>
              <thead>
                <tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Voyage</th>
                  <th className={ENTETE_COLONNE}>Camion</th>
                  <th className={ENTETE_COLONNE}>Chauffeur</th>
                  <th className={ENTETE_COLONNE}>Chargeuse</th>
                  <th className={ENTETE_COLONNE}>Origine → Destination</th>
                  <th className={`${ENTETE_COLONNE} text-right`}>Tonnage</th>
                  <th className={ENTETE_COLONNE}>État</th>
                  <th className={ENTETE_COLONNE}>Statut administratif</th>
                  <th className={ENTETE_COLONNE}>Fiche</th>
                  <th className={ENTETE_COLONNE}>Mis à jour</th>
                </tr>
              </thead>
              <tbody>
                {visibles.map((v) => {
                  const p = PHASES[phaseDe(v.etat)];
                  const t = tonnageVoyage(v);
                  return (
                    <tr key={v.id} {...ligneOuvrable(() => ouvrir(v))} className={`${LIGNE_TABLEAU} ${LIGNE_OUVRABLE}`}>
                      <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                      <td className={`${CELLULE} text-texte-2`}>{nom(noms.vehicule, v.vehicle_id)}</td>
                      <td className={`${CELLULE} text-texte-2`}>{nom(noms.chauffeur, v.driver_id)}</td>
                      <td className={`${CELLULE} text-texte-2`}>{nom(noms.vehicule, v.loader_vehicle_id)}</td>
                      <td className={`${CELLULE} text-texte-2`}>{nom(noms.site, v.departure_site_id)} → {nom(noms.site, v.arrival_site_id)}</td>
                      <td className={`${CELLULE} text-right`}>
                        {t ? <TonnageVerite valeur={t.valeur} nature={t.nature} /> : phaseDe(v.etat) === 'livre' ? <TonnageVerite valeur={null} nature="sans_poids" /> : <span className="text-texte-3">—</span>}
                      </td>
                      <td className={CELLULE}><Puce teinte={p.teinte}>{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></td>
                      <td className={CELLULE}>{(() => {
                        const st = statuts.get(v.id);
                        if (!st || !estStatutAdmin(st.statut_administratif)) return <span className="text-texte-3">—</span>;
                        const motifs = motifsStatut(st);
                        return <span title={motifs || undefined}><Puce teinte={STATUTS_ADMIN[st.statut_administratif].teinte}>{STATUTS_ADMIN[st.statut_administratif].libelle}</Puce>
                          {motifs && <span className="block max-w-[16rem] truncate text-xs text-texte-3">{motifs}</span>}</span>;
                      })()}</td>
                      <td className={CELLULE}><LienFiche ficheId={fiches.get(v.id)?.fiche_id} numero={fiches.get(v.id)?.numero} etat={fiches.get(v.id)?.etat ?? null} peutEcrire={peutEcrire} /></td>
                      <td className={`${CELLULE} text-texte-3`}>
                        {v.etat_modifie_le ? new Date(v.etat_modifie_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
        <Provenance source="voyages de la date choisie, journal des événements ; statut administratif calculé (v_rotations_statut, selon vos droits)" heure={heure} />
      </Panneau>
      </div>)}
      </>)}
      </div>
    </div>
  );
};
