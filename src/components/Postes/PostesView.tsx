import { useCallback, useEffect, useMemo, useState } from 'react';
import { ClipboardList, Plus, Printer, ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce, ReferentielVide } from '../ui/Panneau';
import { SANS_SHIFT, SANS_SITE } from '../ui/referentiels';
import { LienVue } from '../ui/LienVue';
import { routeAction, routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { COLONNES_POSTE, LIBELLE_STATUT_POSTE, VUE_POSTES, teintePoste, type Poste } from './postes';
import { DetailPoste } from './DetailPoste';
import { PreparationPoste } from './PreparationPoste';
import { FormulairePoste } from './FormulairePoste';
import { ActionPosteVue } from './ActionPoste';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { ImpressionFichePoste } from './FichesPoste';
import { routeImpressionFichePoste } from './typesFichesPoste';
import { AideEcran } from '../ui/AideEcran';
import { BadgeShift, OngletsPostes, VueEnsemblePostes } from './VueEnsemblePostes';
import { duree, finPrevue, type ComptesPoste, type EvenementPoste, type ShiftPoste } from './horairesPoste';
import { ETATS_ROTATION_EN_COURS } from '../MonTravail/espaces';

// Postes de travail (D-048) au standard des pages (D-090) : liste, fiche
// (consignes, equipe, evenements, historique), ouverture en pleine page et
// actions motivees (affecter, pointer, consigner, clore, valider), chacune
// par sa fonction serveur existante.

export const PostesView = () => {
  const route = useRoute();
  if (route.vue !== VUE_POSTES || route.mode === 'liste') return <ListePostes />;
  // D-280 (R3) : preparation du poste (neuf compteurs, pointages base vie, exceptions).
  if (route.mode === 'action' && route.id === 'preparation') return <PreparationPoste />;
  // D-174 : fiches du poste (FPR, FCS), imprimees et saisies dans le module (socle D-138).
  if (route.mode === 'action' && route.id === 'fiche' && route.action === 'saisir') {
    return <SaisieFiche vue={VUE_POSTES} numeroInitial={route.requete.numero ?? ''} />;
  }
  if (route.mode === 'action' && route.id === 'fiche' && route.action === 'imprimer') {
    return <ImpressionFichePoste posteInitial={route.requete.poste ?? ''} typeInitial={route.requete.type ?? ''} />;
  }
  if (route.mode === 'nouveau') return <FormulairePoste />;
  if (route.mode === 'action' && route.action) return <ActionPosteVue id={route.id ?? ''} action={route.action} requete={route.requete} />;
  if (route.mode === 'modifier') return <DetailPoste id={route.id ?? ''} />;
  return <DetailPoste id={route.id ?? ''} />;
};

interface Lib { id: string; libelle: string }

const jour = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR');

const ListePostes = () => {
  const { hasPermission } = useAuth();
  const peutExploiter = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const peutPlanifier = hasPermission('planning', 'create') || hasPermission('planning', 'edit');
  const [postes, setPostes] = useState<Poste[] | null>(null);
  const [shifts, setShifts] = useState<ShiftPoste[]>([]);
  const [sites, setSites] = useState<Lib[]>([]);
  const [vides, setVides] = useState({ site: false, shift: false, chauffeur: false });
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [posteChoisi, setPosteChoisi] = useState('');
  const [evenements, setEvenements] = useState<EvenementPoste[] | null>(null);
  const [comptes, setComptes] = useState<Map<string, ComptesPoste> | null>(null);
  const [chauffeursActifs, setChauffeursActifs] = useState<number | null>(null);
  const [cyclesEnCours, setCyclesEnCours] = useState<number | null | undefined>(undefined);
  const [onglet, setOnglet] = useState('ensemble');
  const droits = { exploiter: peutExploiter, valider: peutPlanifier };

  const charger = useCallback(async () => {
    const [p, sh, si, ch, ev, nCh, enCours] = await Promise.all([
      supabase.from('postes').select(COLONNES_POSTE).order('date_poste', { ascending: false }).order('ouvert_le').limit(500),
      supabase.from('work_shifts').select('id, display_name, start_time, end_time').eq('is_active', true).order('shift_order'),
      supabase.from('sites').select('id, name').order('name'),
      supabase.from('drivers').select('id').eq('status', 'active').limit(1),
      supabase.from('postes_evenements').select('id, poste_id, survenu_le, categorie, description').order('survenu_le', { ascending: false }).limit(50),
      supabase.from('drivers').select('id', { count: 'exact', head: true }).eq('status', 'active'),
      supabase.from('trips').select('id', { count: 'exact', head: true }).in('etat', ETATS_ROTATION_EN_COURS),
    ]);
    setErreur(p.error ? `Postes indisponibles : ${p.error.message}` : sh.error?.message ?? si.error?.message ?? ch.error?.message ?? '');
    const lus = p.error ? null : ((p.data ?? []) as Poste[]);
    setPostes(lus);
    setEvenements(ev.error ? null : (ev.data ?? []) as EvenementPoste[]);
    setShifts((sh.data ?? []).map((x) => ({ id: x.id as string, libelle: x.display_name as string, debut: (x.start_time as string | null) ?? null, fin: (x.end_time as string | null) ?? null })));
    setSites((si.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setVides({ site: !si.error && (si.data ?? []).length === 0, shift: !sh.error && (sh.data ?? []).length === 0, chauffeur: !ch.error && (ch.data ?? []).length === 0 });
    setChauffeursActifs(nCh.error ? null : nCh.count ?? 0);
    setCyclesEnCours(enCours.error ? null : enCours.count ?? 0);
    setHeure(new Date());
    // Equipe et cycles par poste : postes_equipe des postes lus ; voyages du meme jour, shift et site de depart.
    if (!lus || lus.length === 0) { setComptes(new Map()); return; }
    const ids = lus.map((x) => x.id);
    const debut = lus.reduce((m, x) => (x.date_poste < m ? x.date_poste : m), lus[0].date_poste);
    const [eq, tr] = await Promise.all([
      supabase.from('postes_equipe').select('poste_id, driver_id, vehicle_id').in('poste_id', ids.slice(0, 300)),
      supabase.from('trips').select('planned_date, shift_id, departure_site_id').gte('planned_date', debut).limit(10000),
    ]);
    if (eq.error) { setComptes(null); return; }
    const parCle = new Map<string, number>();
    for (const t of (tr.error ? [] : tr.data ?? []) as { planned_date: string; shift_id: string | null; departure_site_id: string | null }[]) {
      const k = `${t.planned_date}|${t.shift_id}|${t.departure_site_id}`;
      parCle.set(k, (parCle.get(k) ?? 0) + 1);
    }
    const m = new Map<string, ComptesPoste>();
    for (const x of lus) m.set(x.id, { chauffeurs: 0, engins: 0, cycles: tr.error ? null : parCle.get(`${x.date_poste}|${x.shift_id}|${x.site_id}`) ?? 0 });
    const engins = new Map<string, Set<string>>();
    for (const l of (eq.data ?? []) as { poste_id: string; driver_id: string | null; vehicle_id: string | null }[]) {
      const c = m.get(l.poste_id);
      if (!c) continue;
      if (l.driver_id) c.chauffeurs += 1;
      if (l.vehicle_id) { const e = engins.get(l.poste_id) ?? new Set<string>(); e.add(l.vehicle_id); engins.set(l.poste_id, e); c.engins = e.size; }
    }
    setComptes(m);
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const nomShift = useMemo(() => new Map(shifts.map((s) => [s.id, s.libelle])), [shifts]);
  const parShift = useMemo(() => new Map(shifts.map((s) => [s.id, s])), [shifts]);
  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.libelle])), [sites]);

  const colonnes = useMemo<ColonneListe<Poste>[]>(() => [
    { id: 'poste', libelle: 'Poste', valeur: (p) => `${nomSite.get(p.site_id) ?? 'Site'} · ${nomShift.get(p.shift_id) ?? 'Shift'}` },
    { id: 'site', libelle: 'Site', valeur: (p) => nomSite.get(p.site_id) ?? null },
    { id: 'shift', libelle: 'Shift', valeur: (p) => nomShift.get(p.shift_id) ?? null, rendu: (p) => <BadgeShift s={parShift.get(p.shift_id)} /> },
    { id: 'date', libelle: 'Date', valeur: (p) => p.date_poste, rendu: (p) => jour(p.date_poste), masquee: true },
    { id: 'ouvert', libelle: 'Ouverture', valeur: (p) => p.ouvert_le, rendu: (p) => new Date(p.ouvert_le).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) },
    { id: 'fin', libelle: 'Prévu (fin)', valeur: (p) => finPrevue(p, parShift.get(p.shift_id))?.toISOString() ?? null,
      rendu: (p) => { const f = finPrevue(p, parShift.get(p.shift_id)); return f ? f.toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '—'; } },
    { id: 'duree', libelle: 'Durée', valeur: (p) => duree(p.ouvert_le, finPrevue(p, parShift.get(p.shift_id))) },
    { id: 'equipe', libelle: 'Équipe (chauffeurs)', valeur: (p) => comptes?.get(p.id)?.chauffeurs ?? null },
    { id: 'engins', libelle: 'Engins', valeur: (p) => comptes?.get(p.id)?.engins ?? null },
    { id: 'cycles', libelle: 'Cycles', valeur: (p) => comptes?.get(p.id)?.cycles ?? null },
    { id: 'statut', libelle: 'Statut', valeur: (p) => LIBELLE_STATUT_POSTE[p.statut] ?? p.statut,
      rendu: (p) => <Puce teinte={teintePoste(p.statut)}>{LIBELLE_STATUT_POSTE[p.statut] ?? p.statut}</Puce> },
    { id: 'clos', libelle: 'Clos le', valeur: (p) => p.cloture_le, rendu: (p) => (p.cloture_le ? new Date(p.cloture_le).toLocaleString('fr-FR') : '—'), masquee: true },
    { id: 'consignes', libelle: 'Consignes reçues', valeur: (p) => p.consignes_recues, masquee: true },
  ], [nomShift, nomSite, parShift, comptes]);

  const filtres = useMemo<FiltreListe<Poste>[]>(() => [
    { id: 'date', libelle: 'Date', options: [...new Set((postes ?? []).map((p) => p.date_poste))].map((d) => ({ valeur: d, libelle: jour(d) })),
      correspond: (p, v) => p.date_poste === v },
    { id: 'site', libelle: 'Site', options: sites.map((s) => ({ valeur: s.id, libelle: s.libelle })), correspond: (p, v) => p.site_id === v },
    { id: 'shift', libelle: 'Shift', options: shifts.map((s) => ({ valeur: s.id, libelle: s.libelle })), correspond: (p, v) => p.shift_id === v },
    { id: 'statut', libelle: 'Statut', options: Object.entries(LIBELLE_STATUT_POSTE).map(([valeur, libelle]) => ({ valeur, libelle })), correspond: (p, v) => p.statut === v },
  ], [postes, sites, shifts]);

  const ouvrable = peutExploiter && !vides.site && !vides.shift;
  const poste = postes?.find((p) => p.id === posteChoisi) ?? postes?.[0];
  const lignes = postes && onglet === 'historique' ? postes.filter((p) => p.cloture_le != null || p.statut === 'valide' || p.statut === 'annule') : postes;
  const synthese = (vides.site || vides.shift || vides.chauffeur) ? (
    <div className="space-y-2">
      {vides.site && <ReferentielVide>{SANS_SITE} Un poste s'ouvre pour un shift et un site.</ReferentielVide>}
      {vides.shift && <ReferentielVide>{SANS_SHIFT} <LienVue vue="shifts">Ouvrir la gestion des shifts</LienVue></ReferentielVide>}
      {vides.chauffeur && <ReferentielVide>Aucun chauffeur actif : créez ou réactivez les chauffeurs (Flotte → Chauffeurs) pour composer l'équipe d'un poste.</ReferentielVide>}
    </div>
  ) : undefined;

  return (
    <PageListe
      vue={VUE_POSTES}
      titre="Postes de travail"
      sousTitre="Ouverture, équipe, événements, passation et clôture validée de chaque poste (jour ou nuit)"
      aide={<AideEcran vue="postes" />}
      lignes={lignes}
      limite={500}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      placeholderRecherche="Rechercher un poste, un site, un shift..."
      cle={(p) => p.id}
      libelleOuverture={(p) => `Fiche du poste ${nomShift.get(p.shift_id) ?? ''} ${nomSite.get(p.site_id) ?? ''} ${jour(p.date_poste)}`.replace(/\s+/g, ' ').trim()}
      actions={<>
        {ouvrable && (
          <a href={routeAction(VUE_POSTES, 'preparation', 'compteurs')} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            <ClipboardList className="h-4 w-4" /> Préparation du poste
          </a>
        )}
        {ouvrable && (
          <a href={routeNouveau(VUE_POSTES)} className="flex items-center gap-2 rounded-xl bg-action hover:bg-action-survol px-4 py-2 text-sm font-bold text-white shadow">
            <Plus className="h-4 w-4" /> Ouvrir un poste
          </a>
        )}
        {peutPlanifier && (
          <a href={routeImpressionFichePoste()} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
            <Printer className="h-4 w-4" /> Imprimer une fiche de poste
          </a>
        )}
        <a href={routeSaisieFiche(VUE_POSTES)} className="flex items-center gap-2 rounded-xl border border-bordure bg-surface px-4 py-2 text-sm font-semibold text-texte-2 shadow-sm hover:bg-surface-2">
          <ScanLine className="h-4 w-4" /> Saisir une fiche
        </a>
      </>}
      synthese={<div className="space-y-4">
        <OngletsPostes actif={onglet} onChoisir={setOnglet} />
        {postes && onglet === 'ensemble' && (
          <VueEnsemblePostes postes={postes} shifts={parShift} nomSite={nomSite} comptes={comptes} evenements={evenements}
            chauffeursActifs={chauffeursActifs} cyclesEnCours={cyclesEnCours} poste={poste} onChoisirPoste={setPosteChoisi} droits={droits} />
        )}
        {synthese}
      </div>}
      nomExport="postes-de-travail"
      vide={{ message: 'Aucun poste', detail: 'Aucun poste planifié ou ouvert. Un poste s\'ouvre pour une date, un shift et un site.' }}
      onActualiser={charger}
      provenance={<Provenance source="postes (500 plus récents), shifts et sites ; écriture par les fonctions serveur des postes (D-048)" heure={heure} />}
    />
  );
};
