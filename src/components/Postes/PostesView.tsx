import { useCallback, useEffect, useMemo, useState } from 'react';
import { ClipboardList, Plus, Printer, ScanLine } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance, Puce, ReferentielVide, SansDonnees } from '../ui/Panneau';
import { BarresTableauDeBord } from '../ui/BarresTableauDeBord';
import { SANS_SHIFT, SANS_SITE } from '../ui/referentiels';
import { LienVue } from '../ui/LienVue';
import { routeAction, routeDetail, routeNouveau, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import { COLONNES_POSTE, LIBELLE_STATUT_POSTE, VUE_POSTES, posteExploitable, teintePoste, type Poste } from './postes';
import { DetailPoste } from './DetailPoste';
import { PreparationPoste } from './PreparationPoste';
import { FormulairePoste } from './FormulairePoste';
import { ActionPosteVue } from './ActionPoste';
import { SaisieFiche } from '../Fiches/socle/SaisieFiche';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { ImpressionFichePoste } from './FichesPoste';
import { routeImpressionFichePoste } from './typesFichesPoste';
import { AideEcran } from '../ui/AideEcran';
import { TuileIndicateur } from '../ui/TuileIndicateur';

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
interface EvenementRecent { id: string; poste_id: string; survenu_le: string; description: string }

const jour = (d: string) => new Date(`${d}T00:00:00`).toLocaleDateString('fr-FR');

const ListePostes = () => {
  const { hasPermission } = useAuth();
  const peutExploiter = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const peutPlanifier = hasPermission('planning', 'create') || hasPermission('planning', 'edit');
  const [postes, setPostes] = useState<Poste[] | null>(null);
  const [shifts, setShifts] = useState<Lib[]>([]);
  const [sites, setSites] = useState<Lib[]>([]);
  const [vides, setVides] = useState({ site: false, shift: false, chauffeur: false });
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [posteChoisi, setPosteChoisi] = useState('');
  const [evenements, setEvenements] = useState<EvenementRecent[] | null>(null);

  const charger = useCallback(async () => {
    const [p, sh, si, ch, ev] = await Promise.all([
      supabase.from('postes').select(COLONNES_POSTE).order('date_poste', { ascending: false }).order('ouvert_le').limit(500),
      supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order'),
      supabase.from('sites').select('id, name').order('name'),
      supabase.from('drivers').select('id').eq('status', 'active').limit(1),
      supabase.from('postes_evenements').select('id, poste_id, survenu_le, description').order('survenu_le', { ascending: false }).limit(5),
    ]);
    setErreur(p.error ? `Postes indisponibles : ${p.error.message}` : sh.error?.message ?? si.error?.message ?? ch.error?.message ?? '');
    setPostes(p.error ? null : ((p.data ?? []) as Poste[]));
    setEvenements(ev.error ? null : (ev.data ?? []) as EvenementRecent[]);
    setShifts((sh.data ?? []).map((x) => ({ id: x.id as string, libelle: x.display_name as string })));
    setSites((si.data ?? []).map((x) => ({ id: x.id as string, libelle: x.name as string })));
    setVides({ site: !si.error && (si.data ?? []).length === 0, shift: !sh.error && (sh.data ?? []).length === 0, chauffeur: !ch.error && (ch.data ?? []).length === 0 });
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const nomShift = useMemo(() => new Map(shifts.map((s) => [s.id, s.libelle])), [shifts]);
  const nomSite = useMemo(() => new Map(sites.map((s) => [s.id, s.libelle])), [sites]);

  const colonnes = useMemo<ColonneListe<Poste>[]>(() => [
    { id: 'poste', libelle: 'Poste', valeur: (p) => `${nomShift.get(p.shift_id) ?? 'Shift'} · ${nomSite.get(p.site_id) ?? 'Site'}` },
    { id: 'date', libelle: 'Date', valeur: (p) => p.date_poste, rendu: (p) => jour(p.date_poste) },
    { id: 'site', libelle: 'Site', valeur: (p) => nomSite.get(p.site_id) ?? null },
    { id: 'shift', libelle: 'Shift', valeur: (p) => nomShift.get(p.shift_id) ?? null },
    { id: 'statut', libelle: 'Statut', valeur: (p) => LIBELLE_STATUT_POSTE[p.statut] ?? p.statut,
      rendu: (p) => <Puce teinte={teintePoste(p.statut)}>{LIBELLE_STATUT_POSTE[p.statut] ?? p.statut}</Puce> },
    { id: 'ouvert', libelle: 'Ouvert le', valeur: (p) => p.ouvert_le, rendu: (p) => new Date(p.ouvert_le).toLocaleString('fr-FR'), masquee: true },
    { id: 'clos', libelle: 'Clos le', valeur: (p) => p.cloture_le, rendu: (p) => (p.cloture_le ? new Date(p.cloture_le).toLocaleString('fr-FR') : '—'), masquee: true },
    { id: 'consignes', libelle: 'Consignes reçues', valeur: (p) => p.consignes_recues, masquee: true },
  ], [nomShift, nomSite]);

  const filtres = useMemo<FiltreListe<Poste>[]>(() => [
    { id: 'date', libelle: 'Date', options: [...new Set((postes ?? []).map((p) => p.date_poste))].map((d) => ({ valeur: d, libelle: jour(d) })),
      correspond: (p, v) => p.date_poste === v },
    { id: 'site', libelle: 'Site', options: sites.map((s) => ({ valeur: s.id, libelle: s.libelle })), correspond: (p, v) => p.site_id === v },
    { id: 'shift', libelle: 'Shift', options: shifts.map((s) => ({ valeur: s.id, libelle: s.libelle })), correspond: (p, v) => p.shift_id === v },
    { id: 'statut', libelle: 'Statut', options: Object.entries(LIBELLE_STATUT_POSTE).map(([valeur, libelle]) => ({ valeur, libelle })), correspond: (p, v) => p.statut === v },
  ], [postes, sites, shifts]);

  const ouvrable = peutExploiter && !vides.site && !vides.shift;
  const poste = postes?.find((p) => p.id === posteChoisi) ?? postes?.[0];
  const ouvertures = new Map<string, number>();
  for (const p of postes ?? []) ouvertures.set(p.date_poste, (ouvertures.get(p.date_poste) ?? 0) + 1);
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
      lignes={postes}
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
      synthese={<div className="space-y-3">
        {postes && <section aria-label="Vue d’ensemble des postes" className="grid gap-3 sm:grid-cols-3">
          {[
            ['Postes actifs', postes.filter((p) => posteExploitable(p.statut)).length],
            ['Postes en cours', postes.filter((p) => p.statut === 'en_cours').length],
            ['Postes clôturés', postes.filter((p) => p.cloture_le != null).length],
          ].map(([titre, valeur]) => <TuileIndicateur key={titre} libelle={String(titre)} valeur={valeur} teinte={titre === 'Postes actifs' ? 'bleu' : titre === 'Postes en cours' ? 'orange' : 'vert'} />)}
        </section>}
        {postes && <div className="grid gap-3 md:grid-cols-2 2xl:grid-cols-4">
          <BarresTableauDeBord titre="Ouvertures de postes par jour"
            valeurs={[...ouvertures].slice(0, 7).reverse().map(([date, valeur]) => ({ libelle: jour(date), valeur }))} />
          <BarresTableauDeBord titre="Répartition des postes par statut" anneau valeurs={Object.entries(LIBELLE_STATUT_POSTE)
            .map(([statut, libelle]) => ({ libelle, valeur: postes.filter((p) => p.statut === statut).length }))} />
          <Panneau titre="Événements récents">
            {evenements?.length ? <ul className="divide-y divide-bordure">{evenements.map((e) => (
              <li key={e.id} className="py-2 text-sm">
                <time dateTime={e.survenu_le} className="block text-xs text-texte-3">{new Date(e.survenu_le).toLocaleString('fr-FR')}</time>
                <a href={routeDetail(VUE_POSTES, e.poste_id)} className="text-lien underline">{e.description || 'Voir le poste'}</a>
              </li>
            ))}</ul> : <SansDonnees message={evenements ? 'Aucun événement récent' : 'Événements indisponibles'} />}
          </Panneau>
          {poste && <Panneau titre="Détail du poste sélectionné">
            <label className="block text-sm">Poste
              <select className="mt-1 block w-full rounded-lg border border-bordure bg-surface p-2" value={poste.id} onChange={(e) => setPosteChoisi(e.target.value)}>
                {postes.map((p) => <option key={p.id} value={p.id}>{nomSite.get(p.site_id) ?? 'Site'} · {nomShift.get(p.shift_id) ?? 'Shift'} · {jour(p.date_poste)}</option>)}
              </select>
            </label>
            <p className="my-3"><Puce teinte={teintePoste(poste.statut)}>{LIBELLE_STATUT_POSTE[poste.statut]}</Puce></p>
            <a href={routeDetail(VUE_POSTES, poste.id)} className="text-sm font-semibold text-lien underline">Voir la fiche du poste</a>
          </Panneau>}
        </div>}
        {synthese}
      </div>}
      nomExport="postes-de-travail"
      vide={{ message: 'Aucun poste', detail: 'Aucun poste planifié ou ouvert. Un poste s\'ouvre pour une date, un shift et un site.' }}
      onActualiser={charger}
      provenance={<Provenance source="postes (500 plus récents), shifts et sites ; écriture par les fonctions serveur des postes (D-048)" heure={heure} />}
    />
  );
};
