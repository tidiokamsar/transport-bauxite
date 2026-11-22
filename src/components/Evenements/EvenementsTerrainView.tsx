import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { CarteCommune } from '../Carte/CarteCommune';
import { COULEURS_DEFAUT, formaterHeure, type PositionCamion } from '../Carte/carte';
import { Historique } from '../ui/Historique';
import { Informations, OngletPieces, PageDetail } from '../ui/PageDetail';
import { PageListe } from '../ui/PageListe';
import { Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { lire, trouver, type Lecture } from '../ui/lecture';
import { routeDetail, useRoute } from '../ui/routeur';
import type { ColonneListe, FiltreListe } from '../ui/liste';
import type { EvenementHistorique } from '../ui/evenements';

// Evenements terrain (D-159) sous Exploitation : lecture seule des
// declarations des tablettes et des detections GPS (v_evenements_operationnels :
// module du type, D-151 pour les types GPS, perimetre site et camion ;
// position masquee hors lecteurs des positions). La qualification et le
// traitement (acquittement, affectation, escalade) viendront au lot 9 dans
// le Centre des decisions. Aucune valeur inventee : heure de capture absente
// = « non fournie ».

export const VUE_EVENEMENTS = 'evenements-terrain';

interface Evenement {
  id: string;
  type: string;
  type_libelle: string;
  source: string;
  gravite: string;
  module: string;
  statut: string;
  vehicle_id: string | null;
  immatriculation: string | null;
  driver_id: string | null;
  chauffeur_nom: string | null;
  trip_id: string | null;
  trip_reference: string | null;
  appareil_identifiant: string | null;
  site_nom: string | null;
  description: string | null;
  donnees: Record<string, unknown>;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  position_capture_le: string | null;
  position_fournie: boolean;
  capture_le: string | null;
  recu_le: string;
  motif_rejet: string | null;
  doublon_de: string | null;
  commentaire_qualification: string | null;
  qualifie_par: string | null;
  qualifie_le: string | null;
  objet_type: string | null;
  objet_id: string | null;
  condition_levee_le: string | null;
  motif_levee: string | null;
  nb_pieces: number;
}

interface LigneJournal { id: string; action: string; motif: string | null; auteur: string | null; le: string; apres: Record<string, unknown> | null }

const STATUTS: Record<string, { libelle: string; teinte: TeintePuce }> = {
  a_qualifier: { libelle: 'À qualifier', teinte: 'orange' },
  qualifie: { libelle: 'Qualifié', teinte: 'vert' },
  rejete: { libelle: 'Rejeté', teinte: 'gris' },
  doublon: { libelle: 'Doublon', teinte: 'gris' },
  non_requise: { libelle: 'Information', teinte: 'bleu' },
};
const GRAVITES: Record<string, { libelle: string; teinte: TeintePuce }> = {
  critique: { libelle: 'Critique', teinte: 'rouge' },
  elevee: { libelle: 'Élevée', teinte: 'orange' },
  moyenne: { libelle: 'Moyenne', teinte: 'bleu' },
  information: { libelle: 'Information', teinte: 'gris' },
};
const SOURCES: Record<string, string> = {
  chauffeur: 'Chauffeur (tablette)', gps: 'GPS', dispatch: 'Dispatch', voyage: 'Voyage', maintenance: 'Maintenance',
  hse: 'HSE', georeperage: 'Géorepérage', systeme: 'Système',
};
const ACTIONS: Record<string, string> = {
  creation: 'Création', qualification: 'Qualification', rejet: 'Rejet', doublon: 'Marqué doublon',
  rattachement: 'Rattachement à un objet métier', condition_levee: 'Condition levée',
};
const statut = (s: string) => STATUTS[s] ?? { libelle: s, teinte: 'gris' as TeintePuce };
const gravite = (g: string) => GRAVITES[g] ?? { libelle: g, teinte: 'gris' as TeintePuce };
const COLONNES = '*';

export const EvenementsTerrainView = () => {
  const route = useRoute();
  if (route.vue === VUE_EVENEMENTS && route.mode === 'detail' && route.id) return <DetailEvenement id={route.id} />;
  return <ListeEvenements />;
};

const ListeEvenements = () => {
  const [lignes, setLignes] = useState<Evenement[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('v_evenements_operationnels').select(COLONNES).order('recu_le', { ascending: false }).limit(500);
    setErreur(error ? `Événements indisponibles : ${error.message}` : '');
    setLignes(error ? null : ((data ?? []) as Evenement[]));
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const colonnes = useMemo<ColonneListe<Evenement>[]>(() => [
    { id: 'capture', libelle: 'Survenu le', valeur: (e) => e.capture_le, rendu: (e) => (e.capture_le ? formaterHeure(e.capture_le) : 'non fournie') },
    { id: 'type', libelle: 'Type', valeur: (e) => e.type_libelle },
    { id: 'gravite', libelle: 'Gravité', valeur: (e) => gravite(e.gravite).libelle,
      rendu: (e) => <Puce teinte={gravite(e.gravite).teinte}>{gravite(e.gravite).libelle}</Puce> },
    { id: 'statut', libelle: 'Qualification', valeur: (e) => statut(e.statut).libelle,
      rendu: (e) => <Puce teinte={statut(e.statut).teinte}>{statut(e.statut).libelle}</Puce> },
    { id: 'camion', libelle: 'Camion', valeur: (e) => e.immatriculation },
    { id: 'chauffeur', libelle: 'Chauffeur', valeur: (e) => e.chauffeur_nom },
    { id: 'source', libelle: 'Source', valeur: (e) => SOURCES[e.source] ?? e.source },
    { id: 'recu', libelle: 'Reçu le', valeur: (e) => e.recu_le, rendu: (e) => formaterHeure(e.recu_le), masquee: true },
    { id: 'site', libelle: 'Site', valeur: (e) => e.site_nom, masquee: true },
    { id: 'pieces', libelle: 'Photos', valeur: (e) => e.nb_pieces, alignement: 'droite' },
    { id: 'levee', libelle: 'Condition levée le', valeur: (e) => e.condition_levee_le, rendu: (e) => (e.condition_levee_le ? formaterHeure(e.condition_levee_le) : '—'), masquee: true },
  ], []);

  const liste = useMemo(() => lignes ?? [], [lignes]);
  const options = (valeurs: string[], libelle: (v: string) => string) =>
    [...new Set(valeurs)].sort().map((v) => ({ valeur: v, libelle: libelle(v) }));
  const filtres = useMemo<FiltreListe<Evenement>[]>(() => [
    { id: 'statut', libelle: 'Qualification', options: Object.entries(STATUTS).map(([v, s]) => ({ valeur: v, libelle: s.libelle })),
      correspond: (e, v) => e.statut === v },
    { id: 'gravite', libelle: 'Gravité', options: Object.entries(GRAVITES).map(([v, g]) => ({ valeur: v, libelle: g.libelle })),
      correspond: (e, v) => e.gravite === v },
    { id: 'type', libelle: 'Type', options: options(liste.map((e) => e.type), (v) => liste.find((e) => e.type === v)?.type_libelle ?? v),
      correspond: (e, v) => e.type === v },
    { id: 'source', libelle: 'Source', options: Object.entries(SOURCES).map(([v, l]) => ({ valeur: v, libelle: l })),
      correspond: (e, v) => e.source === v },
  ], [liste]);

  const synthese = (
    <section className="grid grid-cols-2 gap-3 lg:grid-cols-4" aria-label="Synthèse des événements">
      {([
        ['Événements lus', liste.length],
        ['À qualifier', liste.filter((e) => e.statut === 'a_qualifier').length],
        ['Critiques à qualifier', liste.filter((e) => e.statut === 'a_qualifier' && e.gravite === 'critique').length],
        ['Conditions ouvertes', liste.filter((e) => ['arret_prolonge', 'perte_communication'].includes(e.type) && !e.condition_levee_le).length],
      ] as [string, number][]).map(([l, v]) => (
        <div key={l} className="rounded-2xl border border-stone-200 bg-white p-4 shadow-carte">
          <p className="text-sm text-stone-500">{l}</p>
          <p className="text-2xl font-black text-stone-900">{lignes ? v : '—'}</p>
        </div>
      ))}
    </section>
  );

  return (
    <PageListe
      vue={VUE_EVENEMENTS}
      titre="Événements terrain"
      sousTitre="Déclarations des tablettes et détections GPS, à qualifier par l'exploitation (traitement au Centre des décisions)"
      lignes={lignes}
      erreur={erreur}
      colonnes={colonnes}
      filtres={filtres}
      recherche={(e, t) => [e.type_libelle, e.immatriculation, e.chauffeur_nom, e.description, e.site_nom]
        .some((x) => (x ?? '').toLowerCase().includes(t.toLowerCase()))}
      placeholderRecherche="Rechercher un camion, un chauffeur, une description..."
      cle={(e) => e.id}
      libelleOuverture={(e) => `Fiche ${e.type_libelle} ${e.immatriculation ?? ''}`}
      synthese={synthese}
      nomExport="evenements-terrain"
      vide={{ message: 'Aucun événement', detail: 'Aucune déclaration de tablette ni détection GPS dans votre périmètre (500 plus récents).' }}
      onActualiser={charger}
      provenance={<Provenance source="v_evenements_operationnels (heure de capture fournie par la source, heure de réception du serveur), 500 plus récents" heure={heure} />}
    />
  );
};

const DetailEvenement = ({ id }: { id: string }) => {
  const [lecture, setLecture] = useState<Lecture<Evenement>>({ lignes: null, erreur: '' });
  const [journal, setJournal] = useState<Lecture<LigneJournal>>({ lignes: null, erreur: '' });

  useEffect(() => {
    lire<Evenement>(supabase.from('v_evenements_operationnels').select(COLONNES).eq('id', id), 'événement').then(setLecture);
    lire<LigneJournal>(supabase.from('evenements_operationnels_journal').select('id, action, motif, auteur, le, apres')
      .eq('evenement_id', id).order('le'), 'journal').then(setJournal);
  }, [id]);

  const e = trouver(lecture.lignes, id);
  const historique: EvenementHistorique[] | null = journal.lignes
    ? journal.lignes.map((j) => ({ id: `j-${j.id}`, le: j.le, libelle: ACTIONS[j.action] ?? j.action, motif: j.motif, auteur: j.auteur,
        source: 'evenements_operationnels_journal' }))
    : null;

  const position: PositionCamion[] = e && e.latitude !== null && e.longitude !== null ? [{
    vehicle_id: e.vehicle_id ?? e.id, immatriculation: e.immatriculation ?? e.type_libelle, site_id: null, site_nom: e.site_nom,
    etat_operationnel: null, position_id: 0, latitude: e.latitude, longitude: e.longitude, precision_m: e.precision_m,
    vitesse_kmh: null, cap_deg: null, altitude_m: null, capture_le: e.position_capture_le, recu_le: e.recu_le, age_s: null,
    fraicheur: 'ancienne', est_actuelle: false, qualite: 'non_qualifiee', motifs_qualite: [], source: e.source,
    etat_gps: 'non_qualifiee', appareil_id: null, appareil_identifiant: e.appareil_identifiant, type_appareil: null,
    appareil_statut: null, appareil_derniere_communication: null, appareil_batterie: null, driver_id: e.driver_id,
    chauffeur_nom: e.chauffeur_nom, service_id: null, service_ouvert_le: null, service_fin_prevue_le: null, service_en_cours: null,
    poste_libelle: null, trip_id: e.trip_id, trip_reference: e.trip_reference, trip_etat: null,
  }] : [];
  const incoherences = Array.isArray(e?.donnees?.incoherences) ? (e?.donnees.incoherences as string[]) : [];

  return (
    <PageDetail
      vue={VUE_EVENEMENTS}
      module="Exploitation"
      reference={e ? `${e.type_libelle} ${e.immatriculation ?? ''}`.trim() : 'Événement'}
      statut={e ? statut(e.statut) : null}
      resume={e && <span className="flex flex-wrap items-center gap-2"><Puce teinte={gravite(e.gravite).teinte}>{gravite(e.gravite).libelle}</Puce>{SOURCES[e.source] ?? e.source}</span>}
      chargement={lecture.lignes === null && !lecture.erreur}
      erreur={lecture.erreur}
      introuvable={lecture.lignes !== null && !e}
      onglets={e ? [
        { id: 'informations', libelle: 'Informations', contenu: (
          <div className="space-y-4">
            <Informations groupes={[
              { titre: 'Fait', champs: [
                ['Type', e.type_libelle],
                ['Survenu le (capture)', e.capture_le ? formaterHeure(e.capture_le) : 'non fournie'],
                ['Reçu le (serveur)', formaterHeure(e.recu_le)],
                ['Description', e.description],
                ['Camion', e.vehicle_id ? <a className="text-orange-700 underline" href={routeDetail('vehicles', e.vehicle_id)}>{e.immatriculation}</a> : null],
                ['Chauffeur', e.chauffeur_nom],
                ['Voyage', e.trip_id ? <a className="text-orange-700 underline" href={routeDetail('trips', e.trip_id)}>{e.trip_reference ?? e.trip_id}</a> : null],
                ['Appareil', e.appareil_identifiant],
                ['Site', e.site_nom],
                ['Incohérences signalées', incoherences.length ? incoherences.join(', ') : null],
                ['Condition levée le', e.condition_levee_le ? `${formaterHeure(e.condition_levee_le)} (${e.motif_levee ?? ''})` : null],
              ] },
              { titre: 'Qualification', champs: [
                ['État', statut(e.statut).libelle],
                ['Qualifié le', e.qualifie_le ? formaterHeure(e.qualifie_le) : null],
                ['Commentaire', e.commentaire_qualification],
                ['Motif de rejet', e.motif_rejet],
                ['Doublon de', e.doublon_de ? <a className="text-orange-700 underline" href={routeDetail(VUE_EVENEMENTS, e.doublon_de)}>événement d'origine</a> : null],
                ['Objet métier rattaché', e.objet_type ? `${e.objet_type} ${e.objet_id}` : null],
              ] },
            ]} />
            <p className="text-xs text-stone-500">Qualification et traitement : <a className="text-orange-700 underline" href="#/alerts">Centre des décisions</a> (D-160).</p>
          </div>
        ) },
        { id: 'position', libelle: 'Position', contenu: position.length ? (
          <div className="space-y-2">
            <div className="h-[420px]"><CarteCommune positions={position} couleurs={COULEURS_DEFAUT} /></div>
            <p className="text-xs text-stone-500">
              Position jointe par la source, capturée le {formaterHeure(e.position_capture_le)}
              {e.precision_m !== null ? `, précision ${Number(e.precision_m).toFixed(1)} m` : ', précision non fournie'} : une position passée, pas une position actuelle.
            </p>
          </div>
        ) : (
          <SansDonnees message={e.position_fournie ? 'Position non visible avec vos droits' : 'Aucune position jointe'}
            detail={e.position_fournie ? 'Les positions sont réservées à l\'exploitation, à la direction et à l\'administrateur (D-151).'
              : 'La source n\'a pas joint de position récente ; aucune position n\'est estimée.'} />
        ) },
        { id: 'photos', libelle: 'Photos', compte: e.nb_pieces, contenu: (
          <OngletPieces objetType="evenement_operationnel" objetId={e.id} peutDeposer={false} libelleObjet="cet événement" />
        ) },
        { id: 'historique', libelle: 'Historique', contenu: (
          <Historique evenements={historique} erreur={journal.erreur} source="evenements_operationnels_journal (append-only)" />
        ) },
      ] : []}
    />
  );
};
