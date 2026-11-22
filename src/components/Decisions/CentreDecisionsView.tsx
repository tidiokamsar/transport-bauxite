import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { CarteCommune } from '../Carte/CarteCommune';
import { COULEURS_DEFAUT, formaterHeure, type PositionCamion } from '../Carte/carte';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Historique } from '../ui/Historique';
import { Informations, OngletPieces, PageDetail, Relation, type ActionPage } from '../ui/PageDetail';
import { PageAction } from '../ui/PageAction';
import { PageListe } from '../ui/PageListe';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { lire, trouver, type Lecture } from '../ui/lecture';
import { routeAction, routeDetail, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import type { EvenementHistorique } from '../ui/evenements';
import type { ExigenceMotif } from '../ui/pages';
import {
  actionsPermises, delaiMinutes, ETATS_DOSSIER, estTermine, PRIORITES_CENTRE, ROLES_CENTRE, trierFile, VUE_CENTRE,
  type ActionDossier, type Capacite, type Dossier, type Priorite,
} from './centreControle';

// Centre des decisions = poste de commandement (D-068, D-160). File unique
// des dossiers (evenements terrain D-159 et alertes D-068) triee par
// priorite et anciennete ; fiche (chronologie, carte, photos, objets
// lies) ; pages d'action (qualification, acquittement, affectation,
// intervention, resolution, validation, cloture, actions metier par les
// fonctions existantes). Le serveur decide de tout (capacites, perimetre,
// separation, motifs) ; l'ecran n'affiche que ce qui a un sens.

const MODULE = 'Centre des décisions';
const priorite = (p: Priorite) => PRIORITES_CENTRE[p] ?? { libelle: p, teinte: 'gris' as const };
const etat = (d: Dossier) => ETATS_DOSSIER[d.etat] ?? { libelle: d.etat, teinte: 'gris' as const };
const quand = (v: string | null) => (v ? formaterHeure(v) : 'non fournie');

const useContexte = () => {
  const [capacites, setCapacites] = useState<Capacite[]>([]);
  const [moi, setMoi] = useState<string | null>(null);
  useEffect(() => {
    supabase.rpc('mes_capacites_centre').then(({ data }) => setCapacites((data ?? []) as Capacite[]));
    supabase.auth.getUser().then(({ data }) => setMoi(data.user?.id ?? null));
  }, []);
  return { capacites, moi };
};

export const CentreDecisionsView = ({ onAllerA }: { onAllerA: (vue: string) => void }) => {
  const route = useRoute();
  if (route.vue === VUE_CENTRE && route.id === 'regles') return <PageRegles />;
  if (route.vue === VUE_CENTRE && route.mode === 'detail' && route.id) return <DetailDossier id={route.id} />;
  if (route.vue === VUE_CENTRE && route.mode === 'action' && route.id && route.action) return <ActionDossierPage id={route.id} action={route.action as ActionDossier} />;
  return <FileControle onAllerA={onAllerA} />;
};

// 1. File -----------------------------------------------------------------------------------------
interface Validation { categorie: string; objet: string; reference: string | null; detail: string | null; depuis: string | null; ecran: string | null }

const FileControle = ({ onAllerA }: { onAllerA: (vue: string) => void }) => {
  const [lignes, setLignes] = useState<Dossier[] | null>(null);
  const [validations, setValidations] = useState<Validation[]>([]);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const maj = await supabase.rpc('actualiser_file_controle');
    const [f, v] = await Promise.all([
      supabase.from('v_file_controle').select('*').order('ouvert_le', { ascending: false }).limit(500),
      supabase.rpc('mes_validations'),
    ]);
    setErreur(f.error ? `File indisponible : ${f.error.message}` : maj.error ? `Actualisation : ${maj.error.message}` : '');
    setLignes(f.error ? null : trierFile((f.data ?? []) as Dossier[]));
    setValidations(((v.data ?? []) as Validation[]).filter((x) => x.categorie !== 'Centre de contrôle'));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const liste = useMemo(() => lignes ?? [], [lignes]);
  const enCours = liste.filter((d) => !estTermine(d.etat));
  const colonnes = useMemo<ColonneListe<Dossier>[]>(() => [
    { id: 'priorite', libelle: 'Priorité', valeur: (d) => d.priorite_rang, rendu: (d) => <Puce teinte={priorite(d.priorite).teinte}>{priorite(d.priorite).libelle}</Puce> },
    { id: 'titre', libelle: 'Dossier', valeur: (d) => d.titre, rendu: (d) => <span><b>{d.titre}</b><span className="block text-xs text-stone-500">{d.numero} · {d.type_libelle}</span></span> },
    { id: 'etat', libelle: 'État', valeur: (d) => etat(d).libelle, rendu: (d) => <Puce teinte={etat(d).teinte}>{etat(d).libelle}</Puce> },
    { id: 'depuis', libelle: 'Survenu le', valeur: (d) => d.detecte_le ?? d.ouvert_le, rendu: (d) => quand(d.detecte_le) },
    { id: 'delai', libelle: 'Prise en charge', valeur: (d) => (d.delai_depasse ? 0 : 1), rendu: (d) => {
      const m = delaiMinutes(d, new Date());
      if (m === null) return d.acquitte_le ? `Prise le ${quand(d.acquitte_le)}` : '—';
      return m < 0 ? <Puce teinte="rouge">Dépassé de {-m} min</Puce> : `${m} min restantes`;
    } },
    { id: 'affecte', libelle: 'Affecté à', valeur: (d) => d.affecte_nom ?? (d.affecte_role ? ROLES_CENTRE[d.affecte_role] ?? d.affecte_role : null) },
    { id: 'camion', libelle: 'Camion', valeur: (d) => d.immatriculation },
    { id: 'origine', libelle: 'Origine', valeur: (d) => (d.origine === 'alerte' ? 'Alerte' : `Événement (${d.source})`), masquee: true },
    { id: 'site', libelle: 'Site', valeur: (d) => d.site_nom, masquee: true },
  ], []);
  const filtres = useMemo<FiltreListe<Dossier>[]>(() => [
    { id: 'traitement', libelle: 'Traitement', options: [{ valeur: 'en_cours', libelle: 'En cours' }, { valeur: 'termine', libelle: 'Clos ou rejetés' }],
      correspond: (d, v) => (v === 'termine') === estTermine(d.etat) },
    { id: 'priorite', libelle: 'Priorité', options: Object.entries(PRIORITES_CENTRE).map(([v, p]) => ({ valeur: v, libelle: p.libelle })), correspond: (d, v) => d.priorite === v },
    { id: 'etat', libelle: 'État', options: Object.entries(ETATS_DOSSIER).map(([v, e]) => ({ valeur: v, libelle: e.libelle })), correspond: (d, v) => d.etat === v },
    { id: 'delai', libelle: 'Délai', options: [{ valeur: 'depasse', libelle: 'Délai dépassé' }], correspond: (d) => d.delai_depasse },
    { id: 'moi', libelle: 'Affectation', options: [{ valeur: 'moi', libelle: 'Affectés à moi' }], correspond: (d) => d.pour_moi },
    { id: 'origine', libelle: 'Origine', options: [{ valeur: 'evenement', libelle: 'Événement terrain' }, { valeur: 'alerte', libelle: 'Alerte' }], correspond: (d, v) => d.origine === v },
  ], []);

  const compteurs: [string, number, string][] = [
    ...(Object.entries(PRIORITES_CENTRE) as [Priorite, { libelle: string }][]).map(([p, x]) => [x.libelle, enCours.filter((d) => d.priorite === p).length, p] as [string, number, string]),
    ['Délai dépassé', enCours.filter((d) => d.delai_depasse).length, 'delai'],
    ['À qualifier', enCours.filter((d) => d.etat === 'a_qualifier').length, 'qualifier'],
    ['Affectés à moi', enCours.filter((d) => d.pour_moi).length, 'moi'],
  ];
  const synthese = (
    <section className="grid grid-cols-2 gap-3 sm:grid-cols-4 lg:grid-cols-7" aria-label="Compteurs du centre de contrôle">
      {compteurs.map(([l, v, k]) => (
        <div key={k} className={`rounded-2xl border bg-white p-3 shadow-carte ${k === 'critique' && v > 0 ? 'border-red-300' : k === 'delai' && v > 0 ? 'border-orange-300' : 'border-stone-200'}`}>
          <p className="text-xs text-stone-500">{l}</p>
          <p className="text-2xl font-black text-stone-900">{lignes ? v : '—'}</p>
        </div>
      ))}
    </section>
  );

  return (
    <div className="space-y-5">
      <PageListe
        vue={VUE_CENTRE}
        titre="Centre des décisions"
        sousTitre="Poste de commandement : événements terrain et alertes à traiter, par priorité puis ancienneté"
        lignes={lignes}
        erreur={erreur}
        colonnes={colonnes}
        filtres={filtres}
        recherche={(d, t) => [d.titre, d.numero, d.immatriculation, d.chauffeur_nom, d.description, d.site_nom].some((x) => (x ?? '').toLowerCase().includes(t.toLowerCase()))}
        placeholderRecherche="Rechercher un dossier, un camion, un chauffeur..."
        cle={(d) => d.id}
        libelleOuverture={(d) => `Dossier ${d.numero}`}
        actions={<a href={routeDetail(VUE_CENTRE, 'regles')} className="rounded-lg border border-stone-300 bg-white px-3 py-2 text-sm font-medium text-stone-700">Règles et notifications</a>}
        synthese={synthese}
        nomExport="centre-decisions"
        vide={{ message: 'Aucun dossier', detail: 'Aucun événement à qualifier ni alerte dans votre périmètre.' }}
        onActualiser={charger}
        provenance={<Provenance source="v_file_controle (dossiers des événements D-159 et des alertes D-068), actualisée par actualiser_file_controle" heure={heure} />}
      />
      <Panneau titre={`Autres décisions en attente (${validations.length})`}>
        {validations.length === 0 ? <SansDonnees message="Aucune autre décision en attente" /> :
          <ul className="divide-y divide-stone-100 text-sm">{validations.map((v, n) => (
            <li key={`${v.objet}-${v.reference}-${n}`} className="flex flex-wrap items-center justify-between gap-2 py-2">
              <span><Puce teinte="violet">{v.categorie}</Puce> {v.objet}{v.reference ? ` · ${v.reference}` : ''}{v.detail ? <span className="text-stone-500"> · {v.detail}</span> : null}</span>
              {v.ecran && <button type="button" onClick={() => onAllerA(v.ecran!)} className="rounded-lg border border-stone-300 px-3 py-1">Ouvrir</button>}
            </li>))}</ul>}
      </Panneau>
    </div>
  );
};

// 2. Fiche -------------------------------------------------------------------------------------------
interface LigneJournal { id: string; action: string; motif: string | null; auteur: string | null; le: string; etat_apres: string | null; details: Record<string, unknown> }
interface Objet { id: string; objet_type: string; objet_id: string; cree_le: string }

const ACTIONS_JOURNAL: Record<string, string> = {
  ouverture: 'Ouverture', qualification: 'Qualification', rejet: 'Rejet', doublon: 'Doublon', priorite: 'Changement de priorité',
  notification: 'Notification', rappel: 'Rappel', escalade: 'Escalade', acquittement: 'Acquittement', affectation: 'Affectation',
  intervention: 'Début d\'intervention', action_metier: 'Action métier', resolution: 'Résolution', refus_resolution: 'Résolution refusée',
  validation: 'Validation', cloture: 'Clôture', cloture_sans_action: 'Clôture sans action',
};
const LIBELLES_ACTIONS: Record<ActionDossier, { libelle: string; ton?: 'principal' | 'secondaire' | 'danger' }> = {
  qualifier: { libelle: 'Qualifier', ton: 'principal' }, rejeter: { libelle: 'Rejeter', ton: 'danger' }, doublon: { libelle: 'Marquer doublon' },
  priorite: { libelle: 'Changer la priorité' }, acquitter: { libelle: 'Acquitter', ton: 'principal' }, affecter: { libelle: 'Affecter' },
  demarrer: { libelle: 'Démarrer l\'intervention' }, resoudre: { libelle: 'Résoudre', ton: 'principal' }, valider: { libelle: 'Valider et clôturer', ton: 'principal' },
  refuser: { libelle: 'Refuser la résolution', ton: 'danger' }, clore: { libelle: 'Clore sans action', ton: 'danger' },
  immobilisation: { libelle: 'Déclarer une immobilisation' }, incident: { libelle: 'Déclarer un incident HSE' },
  intervention: { libelle: 'Demander une intervention au loueur' }, voyage: { libelle: 'Rattacher à un voyage' },
};
const OBJETS: Record<string, { libelle: string; vue: string }> = {
  immobilisation: { libelle: 'Immobilisation', vue: 'immobilisations' }, incident: { libelle: 'Incident HSE', vue: 'incidents' },
  intervention_loueur: { libelle: 'Intervention du loueur', vue: 'interventions-loueur' }, voyage: { libelle: 'Voyage', vue: 'trips' },
};

const useDossier = (id: string) => {
  const [lecture, setLecture] = useState<Lecture<Dossier>>({ lignes: null, erreur: '' });
  useEffect(() => { lire<Dossier>(supabase.from('v_file_controle').select('*').eq('id', id), 'dossier').then(setLecture); }, [id]);
  return { d: trouver(lecture.lignes, id), lecture };
};

const DetailDossier = ({ id }: { id: string }) => {
  const { d, lecture } = useDossier(id);
  const { capacites, moi } = useContexte();
  const [journal, setJournal] = useState<Lecture<LigneJournal>>({ lignes: null, erreur: '' });
  const [objets, setObjets] = useState<Lecture<Objet>>({ lignes: null, erreur: '' });
  useEffect(() => {
    lire<LigneJournal>(supabase.from('dossiers_controle_journal').select('id, action, motif, auteur, le, etat_apres, details').eq('dossier_id', id).order('le'), 'chronologie').then(setJournal);
    lire<Objet>(supabase.from('dossiers_controle_objets').select('id, objet_type, objet_id, cree_le').eq('dossier_id', id).order('cree_le'), 'objets liés').then(setObjets);
  }, [id]);

  const historique: EvenementHistorique[] | null = journal.lignes
    ? journal.lignes.map((j) => ({ id: `j-${j.id}`, le: j.le, auteur: j.auteur, source: 'dossiers_controle_journal',
        libelle: `${ACTIONS_JOURNAL[j.action] ?? j.action}${typeof j.details?.destinataires === 'number' ? ` (${j.details.destinataires} destinataire(s))` : ''}`,
        motif: j.motif }))
    : null;
  const actions: ActionPage[] = d ? actionsPermises(d, capacites, moi).map((a) => ({
    id: a, libelle: LIBELLES_ACTIONS[a].libelle, ton: LIBELLES_ACTIONS[a].ton ?? 'secondaire', visible: true, vers: routeAction(VUE_CENTRE, d.id, a),
  })) : [];
  const position: PositionCamion[] = d && d.latitude !== null && d.longitude !== null ? [{
    vehicle_id: d.vehicle_id ?? d.id, immatriculation: d.immatriculation ?? d.type_libelle, site_id: d.site_id, site_nom: d.site_nom,
    etat_operationnel: null, position_id: 0, latitude: d.latitude, longitude: d.longitude, precision_m: d.precision_m,
    vitesse_kmh: null, cap_deg: null, altitude_m: null, capture_le: d.position_capture_le, recu_le: d.recu_le ?? d.ouvert_le, age_s: null,
    fraicheur: 'ancienne', est_actuelle: false, qualite: 'non_qualifiee', motifs_qualite: [], source: d.source,
    etat_gps: 'non_qualifiee', appareil_id: null, appareil_identifiant: null, type_appareil: null,
    appareil_statut: null, appareil_derniere_communication: null, appareil_batterie: null, driver_id: d.driver_id,
    chauffeur_nom: d.chauffeur_nom, service_id: null, service_ouvert_le: null, service_fin_prevue_le: null, service_en_cours: null,
    poste_libelle: null, trip_id: d.trip_id, trip_reference: d.trip_reference, trip_etat: null,
  }] : [];
  const m = d ? delaiMinutes(d, new Date()) : null;

  return (
    <PageDetail
      vue={VUE_CENTRE}
      module={MODULE}
      reference={d ? `${d.numero} · ${d.titre}` : 'Dossier'}
      statut={d ? etat(d) : null}
      resume={d && <span className="flex flex-wrap items-center gap-2"><Puce teinte={priorite(d.priorite).teinte}>{priorite(d.priorite).libelle}</Puce>
        {d.type_libelle}{m !== null && (m < 0 ? <Puce teinte="rouge">Prise en charge dépassée de {-m} min</Puce> : <span className="text-xs text-stone-500">{m} min pour la prise en charge</span>)}</span>}
      actions={actions}
      chargement={lecture.lignes === null && !lecture.erreur}
      erreur={lecture.erreur}
      introuvable={lecture.lignes !== null && !d}
      onglets={d ? [
        { id: 'informations', libelle: 'Informations', contenu: (
          <Informations groupes={[
            { titre: 'Fait', champs: [
              ['Origine', d.origine === 'alerte' ? `Alerte D-068${d.alerte_ecran ? ` (écran ${d.alerte_ecran})` : ''}` : `Événement terrain (source ${d.source})`],
              ['Type', d.type_libelle], ['Survenu le', quand(d.detecte_le)], ['Ouvert le', quand(d.ouvert_le)], ['Description', d.description],
              ['Camion', d.vehicle_id ? <a className="text-orange-700 underline" href={routeDetail('vehicles', d.vehicle_id)}>{d.immatriculation}</a> : null],
              ['Chauffeur', d.chauffeur_nom],
              ['Voyage', d.trip_id ? <a className="text-orange-700 underline" href={routeDetail('trips', d.trip_id)}>{d.trip_reference ?? d.trip_id}</a> : null],
              ['Site', d.site_nom],
              ['Condition levée le', d.condition_levee_le ? `${quand(d.condition_levee_le)}${d.motif_levee ? ` (${d.motif_levee})` : ''} : le dossier reste à clore` : null],
              ['Événement', d.evenement_id ? <a className="text-orange-700 underline" href={routeDetail('evenements-terrain', d.evenement_id)}>Fiche de l'événement</a> : null],
            ] },
            { titre: 'Traitement', champs: [
              ['Règle', d.regle_libelle ? `${d.regle_libelle}${d.regle_a_confirmer ? ' (valeurs par défaut à confirmer)' : ''}` : 'Aucune règle propre : priorité de la source'],
              ['Échéance de prise en charge', d.echeance_prise_en_charge ? quand(d.echeance_prise_en_charge) : 'Sans délai'],
              ['Relances', d.escalade_niveau === 0 ? 'Aucune' : d.escalade_niveau === 1 ? 'Rappel envoyé' : 'Rappel et escalade envoyés'],
              ['Acquitté le', d.acquitte_le ? quand(d.acquitte_le) : null],
              ['Affecté à', d.affecte_nom ?? (d.affecte_role ? ROLES_CENTRE[d.affecte_role] ?? d.affecte_role : null)],
              ['Consigne', d.consigne], ['Intervention depuis', d.intervention_le ? quand(d.intervention_le) : null],
              ['Résolution', d.resolution ? `${d.resolution} (${d.resolu_nom ?? 'auteur'}, ${quand(d.resolu_le)})` : null],
              ['Validation', d.validation_requise ? (d.separation_requise ? 'Requise, par une autre personne que celle qui résout' : 'Requise') : 'Non requise'],
              ['Validé le', d.valide_le ? quand(d.valide_le) : null],
              ['Clôture', d.cloture_le ? `${quand(d.cloture_le)}${d.sans_action ? ' · sans action' : ''}${d.motif_cloture ? ` · ${d.motif_cloture}` : ''}` : null],
            ] },
          ]} />
        ) },
        { id: 'chronologie', libelle: 'Chronologie', contenu: <Historique evenements={historique} erreur={journal.erreur} source="dossiers_controle_journal (append-only)" /> },
        { id: 'objets', libelle: 'Objets liés', compte: d.nb_objets, contenu: (
          <Relation titre="Objets créés ou rattachés depuis ce dossier" lignes={objets.lignes} erreur={objets.erreur} cle={(o) => o.id}
            colonnes={[{ libelle: 'Type', valeur: (o) => OBJETS[o.objet_type]?.libelle ?? o.objet_type }, { libelle: 'Le', valeur: (o) => quand(o.cree_le) },
              { libelle: 'Objet', valeur: (o) => <a className="text-orange-700 underline" href={routeDetail(OBJETS[o.objet_type]?.vue ?? VUE_CENTRE, o.objet_id)}>Ouvrir</a> }]}
            vide="Aucune action métier engagée" />
        ) },
        { id: 'position', libelle: 'Position', contenu: position.length ? (
          <div className="space-y-2">
            <div className="h-[420px]"><CarteCommune positions={position} couleurs={COULEURS_DEFAUT} /></div>
            <p className="text-xs text-stone-500">Position jointe par la source, capturée le {quand(d.position_capture_le)} : une position passée, pas une position actuelle.</p>
          </div>
        ) : <SansDonnees message={d.position_fournie ? 'Position non visible avec vos droits' : 'Aucune position jointe'}
              detail={d.position_fournie ? 'Positions réservées à l\'exploitation, à la direction et à l\'administrateur (D-151).' : 'Aucune position n\'est estimée.'} /> },
        ...(d.evenement_id ? [{ id: 'photos', libelle: 'Photos', compte: d.nb_pieces, contenu: (
          <OngletPieces objetType="evenement_operationnel" objetId={d.evenement_id} peutDeposer={false} libelleObjet="cet événement" />) }] : []),
      ] : []}
    />
  );
};

// 3. Actions -----------------------------------------------------------------------------------------
const Champ = ({ libelle, children }: { libelle: string; children: ReactNode }) => (
  <label className="block text-sm"><span className="mb-1 block font-medium text-stone-700">{libelle}</span>{children}</label>
);
const Choix = ({ libelle, valeur, onChange, options }: { libelle: string; valeur: string; onChange: (v: string) => void; options: [string, string][] }) => (
  <Champ libelle={libelle}>
    <select value={valeur} onChange={(e) => onChange(e.target.value)} className={CHAMP_FENETRE}>
      <option value="">Choisir…</option>
      {options.map(([v, l]) => <option key={v} value={v}>{l}</option>)}
    </select>
  </Champ>
);

const CAUSES: [string, string][] = [['panne', 'Panne'], ['maintenance_planifiee', 'Maintenance planifiée'], ['pneumatique', 'Pneumatique'], ['accident', 'Accident'], ['attente_piece', 'Attente de pièce'], ['autre', 'Autre']];
const IMPUTATIONS: [string, string][] = [['loueur', 'Loueur'], ['exploitant', 'Exploitant'], ['a_determiner', 'À déterminer']];
const TYPES_INCIDENT: [string, string][] = [['accident', 'Accident'], ['presque_accident', 'Presque accident'], ['blessure', 'Blessure'], ['environnement', 'Environnement'], ['materiel', 'Matériel'], ['securite', 'Sécurité'], ['autre', 'Autre']];
const GRAVITES_INCIDENT: [string, string][] = [['minor', 'Mineure'], ['moderate', 'Modérée'], ['severe', 'Grave'], ['critical', 'Critique']];
const CANAUX: [string, string][] = [['telephone', 'Téléphone'], ['courriel', 'Courriel'], ['courrier', 'Courrier'], ['portail', 'Portail'], ['sur_place', 'Sur place']];

const ActionDossierPage = ({ id, action }: { id: string; action: ActionDossier }) => {
  const { d, lecture } = useDossier(id);
  const { capacites, moi } = useContexte();
  const [v, setV] = useState<Record<string, string>>({});
  const [options, setOptions] = useState<[string, string][]>([]);
  const champ = (k: string) => (x: string) => setV((o) => ({ ...o, [k]: x }));

  useEffect(() => {
    if (action === 'affecter') supabase.rpc('personnes_affectables_dossier', { p_id: id })
      .then(({ data }) => setOptions(((data ?? []) as { id: string; nom: string; role: string }[]).map((p) => [p.id, `${p.nom} · ${ROLES_CENTRE[p.role] ?? p.role}`])));
    if (action === 'doublon') supabase.from('v_file_controle').select('id, numero, titre').eq('origine', 'evenement').neq('id', id).neq('etat', 'rejete')
      .order('ouvert_le', { ascending: false }).limit(100)
      .then(({ data }) => setOptions(((data ?? []) as { id: string; numero: string; titre: string }[]).map((x) => [x.id, `${x.numero} · ${x.titre}`])));
    if (action === 'voyage') supabase.from('trips').select('id, reference').order('reference', { ascending: false }).limit(200)
      .then(({ data }) => setOptions(((data ?? []) as { id: string; reference: string | null }[]).map((t) => [t.id, t.reference ?? t.id])));
  }, [action, id]);

  const rpc = async (fn: string, args: Record<string, unknown>) => { const { error } = await supabase.rpc(fn, args); return error ? error.message : null; };
  const metier = (p: Record<string, unknown>) => rpc('executer_action_dossier', { p_id: id, p_action: action === 'intervention' ? 'intervention_loueur' : action, p_parametres: p });
  const permis = d ? actionsPermises(d, capacites, moi).includes(action) : false;

  const config: Record<ActionDossier, { titre: string; motif: ExigenceMotif; min?: number; danger?: boolean; pret?: boolean; champs?: ReactNode; description?: ReactNode;
    executer: (motif: string) => Promise<string | null>; succes: string }> = {
    qualifier: { titre: 'Qualifier l\'événement', motif: 'facultatif', succes: 'Événement qualifié : alerte ouverte.',
      champs: <Choix libelle="Priorité (par défaut celle de la règle)" valeur={v.priorite ?? ''} onChange={champ('priorite')} options={Object.entries(PRIORITES_CENTRE).map(([k, p]) => [k, p.libelle])} />,
      executer: (m) => rpc('qualifier_dossier', { p_id: id, p_priorite: v.priorite || null, p_commentaire: m || null }) },
    rejeter: { titre: 'Rejeter l\'événement', motif: 'obligatoire', min: 5, danger: true, succes: 'Événement rejeté.', executer: (m) => rpc('rejeter_dossier', { p_id: id, p_motif: m }) },
    doublon: { titre: 'Marquer comme doublon', motif: 'facultatif', pret: !!v.original, succes: 'Dossier marqué doublon.',
      champs: <Choix libelle="Dossier d'origine *" valeur={v.original ?? ''} onChange={champ('original')} options={options} />,
      executer: (m) => rpc('marquer_doublon_dossier', { p_id: id, p_original: v.original, p_motif: m || null }) },
    priorite: { titre: 'Changer la priorité', motif: 'obligatoire', min: 5, pret: !!v.priorite, succes: 'Priorité modifiée.',
      champs: <Choix libelle="Nouvelle priorité *" valeur={v.priorite ?? ''} onChange={champ('priorite')} options={Object.entries(PRIORITES_CENTRE).map(([k, p]) => [k, p.libelle])} />,
      executer: (m) => rpc('changer_priorite_dossier', { p_id: id, p_priorite: v.priorite, p_motif: m }) },
    acquitter: { titre: 'Acquitter (prise en charge)', motif: 'aucun', succes: 'Dossier acquitté.', description: 'Vous prenez en charge ce dossier ; les rappels s\'arrêtent.',
      executer: () => rpc('acquitter_dossier', { p_id: id }) },
    affecter: { titre: 'Affecter le dossier', motif: 'facultatif', pret: !!(v.personne || v.role) && !(v.personne && v.role), succes: 'Dossier affecté ; la personne ou le rôle est notifié.',
      description: 'Affecter à une personne ou à un rôle (un seul des deux). Le motif sert de consigne.',
      champs: <div className="grid gap-3 sm:grid-cols-2">
        <Choix libelle="Personne" valeur={v.personne ?? ''} onChange={champ('personne')} options={options} />
        <Choix libelle="ou rôle" valeur={v.role ?? ''} onChange={champ('role')} options={Object.entries(ROLES_CENTRE).filter(([k]) => k !== 'admin')} />
      </div>,
      executer: (m) => rpc('affecter_dossier', { p_id: id, p_utilisateur: v.personne || null, p_role: v.role || null, p_consigne: m || null }) },
    demarrer: { titre: 'Démarrer l\'intervention', motif: 'facultatif', succes: 'Intervention démarrée.', executer: (m) => rpc('demarrer_intervention_dossier', { p_id: id, p_commentaire: m || null }) },
    resoudre: { titre: 'Résoudre', motif: 'obligatoire', min: 5, succes: 'Dossier résolu.', description: d?.validation_requise ? 'La résolution sera validée par une autre personne habilitée.' : 'Pas de validation requise : le dossier sera clôturé.',
      executer: (m) => rpc('resoudre_dossier', { p_id: id, p_resolution: m }) },
    valider: { titre: 'Valider et clôturer', motif: 'facultatif', succes: 'Résolution validée, dossier clôturé.', description: d?.resolution ? `Résolution : ${d.resolution}` : undefined,
      executer: (m) => rpc('valider_dossier', { p_id: id, p_commentaire: m || null }) },
    refuser: { titre: 'Refuser la résolution', motif: 'obligatoire', min: 5, danger: true, succes: 'Résolution refusée : dossier repris en intervention.', executer: (m) => rpc('refuser_resolution_dossier', { p_id: id, p_motif: m }) },
    clore: { titre: 'Clore sans action', motif: 'obligatoire', min: 5, danger: true, succes: 'Dossier clos sans action.', description: 'Le motif est conservé au journal ; une alerte n\'est jamais effacée.',
      executer: (m) => rpc('cloturer_dossier_sans_action', { p_id: id, p_motif: m }) },
    immobilisation: { titre: 'Déclarer une immobilisation', motif: 'obligatoire', min: 5, pret: !!(v.cause && v.imputation) && !!d?.vehicle_id, succes: 'Immobilisation déclarée et rattachée.',
      description: d?.vehicle_id ? `Camion ${d.immatriculation} ; début = heure du fait (${quand(d.detecte_le)}). Le motif sert de description.` : 'Aucun camion sur ce dossier : immobilisation impossible ici.',
      champs: <div className="grid gap-3 sm:grid-cols-2">
        <Choix libelle="Cause *" valeur={v.cause ?? ''} onChange={champ('cause')} options={CAUSES} />
        <Choix libelle="Imputation *" valeur={v.imputation ?? ''} onChange={champ('imputation')} options={IMPUTATIONS} />
      </div>,
      executer: (m) => metier({ cause: v.cause, imputation: v.imputation, description: m }) },
    incident: { titre: 'Déclarer un incident HSE', motif: 'obligatoire', min: 5, pret: !!(v.type && v.gravite), succes: 'Incident déclaré et rattaché.', description: 'Le motif sert de description ; camion, chauffeur, voyage et site du dossier sont repris.',
      champs: <div className="grid gap-3 sm:grid-cols-2">
        <Choix libelle="Type *" valeur={v.type ?? ''} onChange={champ('type')} options={TYPES_INCIDENT} />
        <Choix libelle="Gravité *" valeur={v.gravite ?? ''} onChange={champ('gravite')} options={GRAVITES_INCIDENT} />
        <Champ libelle="Lieu"><input value={v.lieu ?? ''} onChange={(e) => champ('lieu')(e.target.value)} className={CHAMP_FENETRE} /></Champ>
      </div>,
      executer: (m) => metier({ type: v.type, gravite: v.gravite, description: m, lieu: v.lieu || null }) },
    intervention: { titre: 'Demander une intervention au loueur', motif: 'obligatoire', min: 5, pret: !!v.canal, succes: 'Demande au loueur enregistrée et rattachée.',
      description: 'Porte sur la dernière immobilisation déclarée depuis ce dossier. Le motif sert de description.',
      champs: <div className="grid gap-3 sm:grid-cols-2">
        <Choix libelle="Canal *" valeur={v.canal ?? ''} onChange={champ('canal')} options={CANAUX} />
        <Champ libelle="Référence de la demande"><input value={v.reference ?? ''} onChange={(e) => champ('reference')(e.target.value)} className={CHAMP_FENETRE} /></Champ>
      </div>,
      executer: (m) => metier({ canal: v.canal, description: m, reference: v.reference || null }) },
    voyage: { titre: 'Rattacher à un voyage', motif: 'aucun', pret: !!v.trip, succes: 'Dossier rattaché au voyage.',
      champs: <Choix libelle="Voyage *" valeur={v.trip ?? ''} onChange={champ('trip')} options={options} />,
      executer: () => metier({ trip_id: v.trip }) },
  };
  const c = config[action];
  if (!c) return <SansDonnees message="Action inconnue" />;
  return (
    <PageAction vue={VUE_CENTRE} module={MODULE} reference={d ? d.numero : 'Dossier'} id={id} titre={c.titre} description={c.description}
      motif={c.motif} motifMinimum={c.min ?? 3} libelleConfirmer={c.titre} danger={c.danger} pret={c.pret ?? true}
      chargement={lecture.lignes === null && !lecture.erreur} erreurChargement={lecture.erreur || (lecture.lignes && !d ? 'Dossier introuvable' : '')}
      interdit={d && capacites.length + (d.pour_moi ? 1 : 0) > 0 && !permis ? `Action non disponible à l'état « ${etat(d).libelle} » ou sans la capacité requise.` : null}
      onExecuter={c.executer} messageSucces={c.succes}>
      {c.champs}
    </PageAction>
  );
};

// 4. Regles et notifications ---------------------------------------------------------------------------
interface Regle {
  id: string; code: string; libelle: string; origine: string; type_evenement: string; source: string | null; priorite: Priorite;
  ouvrir_dossier: boolean; roles_destinataires: string[]; delai_prise_en_charge_minutes: number | null; escalade_roles: string[];
  escalade_delai_minutes: number | null; validation_requise: boolean; separation_resolution_validation: boolean; actif: boolean; a_confirmer: boolean;
}
interface Canal { canal: string; actif: boolean; note: string }

const PageRegles = () => {
  const [regles, setRegles] = useState<Lecture<Regle>>({ lignes: null, erreur: '' });
  const [canaux, setCanaux] = useState<Canal[]>([]);
  useEffect(() => {
    lire<Regle>(supabase.from('regles_controle').select('*').order('priorite').order('code'), 'règles').then(setRegles);
    supabase.from('canaux_notification').select('canal, actif, note').then(({ data }) => setCanaux((data ?? []) as Canal[]));
  }, []);
  const roles = (r: string[]) => (r.length ? r.map((x) => ROLES_CENTRE[x] ?? x).join(', ') : '—');
  const lignes = regles.lignes ? [...regles.lignes].sort((a, b) => a.priorite.localeCompare(b.priorite) || a.code.localeCompare(b.code)) : null;
  return (
    <div className="space-y-5">
      <a href={`#/${VUE_CENTRE}`} className="text-sm text-stone-600 hover:text-stone-900">← Centre des décisions</a>
      <h1 className="text-2xl font-black text-stone-900">Règles et notifications du centre de contrôle</h1>
      <p className="text-sm text-stone-600">Priorités par défaut du cahier des charges (11.3). Les valeurs marquées « à confirmer » sont des propositions en attente du propriétaire ;
        l'administrateur les enregistre par la fonction serveur <code>enregistrer_regle_controle</code> (journalisée).</p>
      <Relation titre="Règles" lignes={lignes} erreur={regles.erreur} cle={(r) => r.id} vide="Aucune règle"
        colonnes={[
          { libelle: 'Règle', valeur: (r) => <span><b>{r.libelle}</b><span className="block text-xs text-stone-500">{r.origine === 'alerte' ? 'Alerte' : 'Événement'} {r.type_evenement}{r.source ? ` · ${r.source}` : ''}</span></span> },
          { libelle: 'Priorité', valeur: (r) => <Puce teinte={priorite(r.priorite).teinte}>{priorite(r.priorite).libelle}</Puce> },
          { libelle: 'Destinataires', valeur: (r) => roles(r.roles_destinataires) },
          { libelle: 'Prise en charge', valeur: (r) => (r.delai_prise_en_charge_minutes ? `${r.delai_prise_en_charge_minutes} min` : 'Sans délai') },
          { libelle: 'Escalade', valeur: (r) => (r.escalade_delai_minutes ? `${roles(r.escalade_roles)} après ${r.escalade_delai_minutes} min` : '—') },
          { libelle: 'Clôture', valeur: (r) => (r.validation_requise ? (r.separation_resolution_validation ? 'Validation par un tiers' : 'Validation') : 'Directe') },
          { libelle: 'État', valeur: (r) => <Puce teinte={!r.actif ? 'gris' : r.a_confirmer ? 'orange' : 'vert'}>{!r.actif ? 'Inactive' : r.a_confirmer ? 'À confirmer' : 'Confirmée'}</Puce> },
        ]} />
      <Panneau titre="Canaux de notification">
        <ul className="divide-y divide-stone-100 text-sm">{canaux.map((c) => (
          <li key={c.canal} className="flex flex-wrap justify-between gap-2 py-2"><span><b>{c.canal}</b> <span className="text-xs text-stone-500">{c.note}</span></span>
            <Puce teinte={c.actif ? 'vert' : 'gris'}>{c.actif ? 'Actif' : 'Désactivé'}</Puce></li>))}</ul>
      </Panneau>
    </div>
  );
};
