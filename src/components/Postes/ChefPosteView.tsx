import { useCallback, useEffect, useMemo, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { Chargement, MessageErreur } from '../ui/Etats';
import { ecrireRoute, naviguer, routeDetail, routeListe, useRoute } from '../ui/routeur';
import { routeSaisieFiche } from '../MonTravail/espaces';
import { LIBELLE_STATUT_POSTE, posteExploitable, type StatutPoste } from './postes';
import { AideEcran } from '../ui/AideEcran';
import {
  CLOTURE_VIDE, FONCTION_CLOTURE, VUE_MON_POSTE, argsCloture, choisirPoste, erreursCloture, lignesObjectif, lireConsignesDetail,
  voyageEnCours, voyageNonTermine, type ConsignesDetail, type Objectif, type SaisieCloture,
} from './monPoste';

// « Mon poste » (lot M7, D-240) : l'ecran unique du chef de poste sur
// telephone (une colonne, cibles d'au moins 48 px). Toutes les lectures
// passent par les tables et vues existantes (RLS et perimetre de site du
// serveur) ; chaque bloc illisible le dit, aucun nombre n'est invente.
// Actions : confirmer ou rejeter une etape declaree (D-213), envoyer une
// consigne aux chauffeurs du poste (D-215), cloturer le poste avec des
// consignes de sortie structurees (cloturer_poste_consignes). Le pointage
// des presences reste la fiche FPR (D-180).

interface PosteLigne {
  id: string; date_poste: string; shift_id: string; site_id: string; responsable_id: string | null; statut: StatutPoste;
  consignes_recues: string | null; consignes_recues_detail: unknown; ouvert_le: string; version: number;
}
interface Bloc<T> { lignes: T[]; erreur?: string }
interface Donnees {
  equipe: Bloc<{ id: string; present: boolean | null; retard_minutes: number | null; motif_absence: string | null; drivers: { name: string } | null; vehicles: { registration: string } | null }>;
  voyages: Bloc<{ id: string; reference: string | null; etat: string; vehicle_id: string | null; driver_id: string | null; vehicles: { registration: string } | null; drivers: { name: string } | null }>;
  etapes: Bloc<{ id: string; trip_id: string; trip_reference: string | null; etape: string; confirmable: boolean; precedentes_en_attente: number; immatriculation: string | null; capture_le: string }>;
  arrets: Bloc<{ id: string; libelle: string | null; code: string | null; immatriculation: string | null; debut_le: string; statut: string }>;
  defauts: Bloc<{ id: string; vehicle_id: string; libelle: string; bloquant: boolean; derniere_observation: string; dernier_constat_le: string }>;
  consignes: Bloc<{ id: string; categorie: string; texte: string; immatriculation: string | null; emise_le: string; lu_le: string | null; expiree: boolean; annulee_le: string | null }>;
  fiches: Bloc<{ id: string; numero: string; type: string }>;
  evenements: Bloc<{ id: string; type_libelle: string; immatriculation: string | null; capture_le: string; gravite: string | null }>;
  objectifs: Bloc<Objectif>;
}

const quand = (iso: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'heure inconnue');
const bloc = <T,>(r: { data: unknown; error: { message: string } | null }): Bloc<T> =>
  (r.error ? { lignes: [], erreur: r.error.message } : { lignes: (r.data ?? []) as T[] });

const CIBLE = 'min-h-[48px]';
const CATEGORIES_CONSIGNE: [string, string][] = [
  ['information', 'Information'], ['itineraire', 'Itinéraire'], ['chargement', 'Chargement'], ['dechargement', 'Déchargement'],
  ['attente', 'Attente'], ['securite', 'Sécurité'], ['autre', 'Autre'],
];
const LIBELLE_ETAPE: Record<string, string> = {
  AT_LOADING: 'Arrivé au chargement', LOADING: 'Chargement commencé', LOADED: 'Chargé', IN_TRANSIT: 'Parti vers la destination',
  AT_DESTINATION: 'Arrivé à destination', UNLOADING: 'Déchargement commencé', DELIVERED: 'Livraison terminée',
};

const Section = ({ titre, compte, erreur, vide, children }: { titre: string; compte?: number; erreur?: string; vide: string; children?: ReactNode }) => (
  <Panneau titre={<>{titre}{compte !== undefined && !erreur ? <span className="ml-2 text-texte-3">({compte})</span> : null}</>}>
    {erreur ? <MessageErreur>Lecture impossible : {erreur}</MessageErreur>
      : compte === 0 ? <SansDonnees message={vide} /> : children}
  </Panneau>
);

const Ligne = ({ children, vers }: { children: ReactNode; vers?: string }) => (
  <li className="flex min-h-[48px] flex-wrap items-center justify-between gap-2 border-b border-bordure py-2 last:border-b-0">
    {vers ? <a href={vers} className="flex min-w-0 flex-1 flex-wrap items-center gap-2 hover:underline">{children}</a> : children}
  </li>
);

export const ChefPosteView = () => {
  const { user, hasPermission } = useAuth();
  const route = useRoute();
  const ecrire = hasPermission('trips', 'create');
  const [postes, setPostes] = useState<PosteLigne[] | null>(null);
  const [noms, setNoms] = useState<{ shifts: Record<string, string>; sites: Record<string, string> }>({ shifts: {}, sites: {} });
  const [erreurPostes, setErreurPostes] = useState('');
  const [d, setD] = useState<Donnees | null>(null);
  const [heure, setHeure] = useState<Date | null>(null);
  const [message, setMessage] = useState('');
  const [erreurAction, setErreurAction] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [rejet, setRejet] = useState<{ id: string; motif: string } | null>(null);
  const [consigne, setConsigne] = useState({ categorie: 'information', texte: '', duree: '12' });
  const [cloture, setCloture] = useState<SaisieCloture>(CLOTURE_VIDE);
  const [clotureOuverte, setClotureOuverte] = useState(false);

  const demande = route.requete.poste ?? null;
  const lirePostes = useCallback(async () => {
    const filtre = demande ? `statut.in.(ouvert,en_cours),id.eq.${demande}` : 'statut.in.(ouvert,en_cours)';
    const [p, s, si] = await Promise.all([
      supabase.from('postes').select('id, date_poste, shift_id, site_id, responsable_id, statut, consignes_recues, consignes_recues_detail, ouvert_le, version')
        .or(filtre).order('date_poste', { ascending: false }).limit(50),
      supabase.from('work_shifts').select('id, display_name'),
      supabase.from('sites').select('id, name'),
    ]);
    if (p.error) { setErreurPostes(p.error.message); setPostes([]); return; }
    setErreurPostes('');
    setPostes((p.data ?? []) as PosteLigne[]);
    setNoms({
      shifts: Object.fromEntries(((s.data ?? []) as { id: string; display_name: string }[]).map((x) => [x.id, x.display_name])),
      sites: Object.fromEntries(((si.data ?? []) as { id: string; name: string }[]).map((x) => [x.id, x.name])),
    });
  }, [demande]);
  useEffect(() => { void lirePostes(); }, [lirePostes]);

  const poste = useMemo(() => (postes ? choisirPoste(postes, demande, user?.id) : null), [postes, demande, user?.id]);

  const lireDonnees = useCallback(async (p: PosteLigne) => {
    setD(null);
    const v = await supabase.from('trips').select('id, reference, etat, vehicle_id, driver_id, vehicles(registration), drivers(name)')
      .eq('planned_date', p.date_poste).eq('shift_id', p.shift_id).eq('departure_site_id', p.site_id).order('reference');
    const voyages = bloc<Donnees['voyages']['lignes'][number]>(v);
    const idsVoyages = voyages.lignes.map((x) => x.id);
    const e = await supabase.from('postes_equipe').select('id, present, retard_minutes, motif_absence, vehicle_id, drivers(name), vehicles(registration)').eq('poste_id', p.id);
    const equipe = bloc<Donnees['equipe']['lignes'][number] & { vehicle_id: string | null }>(e);
    const camions = Array.from(new Set([...voyages.lignes.map((x) => x.vehicle_id), ...equipe.lignes.map((x) => x.vehicle_id)].filter((x): x is string => !!x)));
    const vide = { data: [], error: null };
    const [et, ar, de, co, fi, ev, ob] = await Promise.all([
      idsVoyages.length ? supabase.from('v_etapes_voyage_a_confirmer').select('id, trip_id, trip_reference, etape, confirmable, precedentes_en_attente, immatriculation, capture_le')
        .in('trip_id', idsVoyages).order('capture_le') : Promise.resolve(vide),
      supabase.from('v_arrets_terrain').select('id, libelle, code, immatriculation, debut_le, statut').eq('etat', 'ouvert').eq('site_id', p.site_id).order('debut_le'),
      camions.length ? supabase.from('defauts_vehicule').select('id, vehicle_id, libelle, bloquant, derniere_observation, dernier_constat_le')
        .eq('statut', 'ouvert').in('vehicle_id', camions).order('dernier_constat_le', { ascending: false }) : Promise.resolve(vide),
      supabase.from('v_consignes_chauffeur').select('id, categorie, texte, immatriculation, emise_le, lu_le, expiree, annulee_le')
        .or(idsVoyages.length ? `poste_id.eq.${p.id},trip_id.in.(${idsVoyages.join(',')})` : `poste_id.eq.${p.id}`).order('emise_le', { ascending: false }).limit(50),
      supabase.from('fiches_terrain').select('id, numero, type').eq('poste_id', p.id).eq('etat', 'a_controler').order('numero'),
      supabase.from('v_evenements_operationnels').select('id, type_libelle, immatriculation, capture_le, gravite')
        .eq('statut', 'a_qualifier').eq('site_id', p.site_id).neq('type', 'etape_voyage').gte('capture_le', p.ouvert_le).order('capture_le', { ascending: false }).limit(50),
      supabase.from('v_realisation_objectifs').select('tonnes_cible, voyages_cible, tonnes_livrees, voyages_livres')
        .eq('date_plan', p.date_poste).eq('site_id', p.site_id).eq('shift_id', p.shift_id),
    ]);
    setD({
      equipe, voyages, etapes: bloc(et), arrets: bloc(ar), defauts: bloc(de), consignes: bloc(co), fiches: bloc(fi), evenements: bloc(ev), objectifs: bloc(ob),
    });
    setHeure(new Date());
  }, []);
  useEffect(() => { if (poste) void lireDonnees(poste); }, [poste, lireDonnees]);

  const agir = async (appel: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    if (enCours) return false;
    setEnCours(true); setErreurAction(''); setMessage('');
    const { error } = await appel();
    setEnCours(false);
    if (error) { setErreurAction(error.message); return false; }
    setMessage(succes);
    await lirePostes();
    return true;
  };

  if (postes === null) return <Chargement />;

  const choisir = (id: string) => naviguer(ecrireRoute({ vue: VUE_MON_POSTE, mode: 'liste', requete: { poste: id } }));
  const libellePoste = (p: PosteLigne) => `${p.date_poste} · ${noms.shifts[p.shift_id] ?? 'shift'} · ${noms.sites[p.site_id] ?? 'site'}`;
  const ouverts = postes.filter((p) => posteExploitable(p.statut));

  const selecteur = (
    <div className="space-y-2">
      {erreurPostes && <MessageErreur>Postes illisibles : {erreurPostes}</MessageErreur>}
      {ouverts.length > 0 ? (
        <label className="block text-sm">
          <span className="mb-1.5 block font-medium text-texte-2">Poste affiché</span>
          <select value={poste?.id ?? ''} onChange={(e) => e.target.value && choisir(e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`}>
            <option value="">Choisir un poste ouvert</option>
            {ouverts.map((p) => <option key={p.id} value={p.id}>{libellePoste(p)}{p.responsable_id === user?.id ? ' (le mien)' : ''}</option>)}
          </select>
        </label>
      ) : !erreurPostes && (
        <SansDonnees message="Aucun poste ouvert dans vos sites autorisés"
          action={<a href={routeListe('postes')} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}>Postes de travail</a>} />
      )}
    </div>
  );

  if (!poste) {
    return (
      <div className="mx-auto max-w-3xl space-y-4 p-4">
        <h1 className="text-xl font-black text-texte">Mon poste</h1>
        {message && <p role="status" className="rounded-md bg-surface-2 p-3 text-sm text-texte">{message}</p>}
        <p className="text-sm text-texte-3">Aucun poste ouvert dont vous êtes responsable : choisissez le poste à suivre.</p>
        {selecteur}
      </div>
    );
  }

  const exploitable = posteExploitable(poste.statut);
  const recues: ConsignesDetail | null = lireConsignesDetail(poste.consignes_recues_detail);
  const nonTermines = d ? d.voyages.lignes.filter((v) => voyageNonTermine(v.etat)).length : 0;
  const erreursCl = erreursCloture(cloture, nonTermines);
  const camionsPoste: [string, string][] = d
    ? Array.from(new Map(d.voyages.lignes.flatMap((v) => (v.vehicle_id && v.vehicles ? [[v.vehicle_id, v.vehicles.registration] as [string, string]] : []))).entries())
    : [];

  return (
    <div className="mx-auto max-w-3xl space-y-4 p-4">
      <header className="space-y-1">
        <h1 className="text-xl font-black text-texte">Mon poste</h1>
        <p className="text-sm text-texte-2">{libellePoste(poste)} <Puce teinte={exploitable ? 'bleu' : 'gris'}>{LIBELLE_STATUT_POSTE[poste.statut] ?? poste.statut}</Puce></p>
        <a href={routeDetail('postes', poste.id)} className="text-sm text-action underline">Fiche complète du poste</a>
        <AideEcran vue="mon-poste-chef" />
      </header>
      {ouverts.length > 1 && selecteur}
      {message && <p role="status" className="rounded-md bg-surface-2 p-3 text-sm text-texte">{message}</p>}
      {erreurAction && <MessageErreur>{erreurAction}</MessageErreur>}

      <Panneau titre="Consignes reçues du poste précédent">
        {recues ? (
          <dl className="space-y-1 text-sm">
            {recues.points_attention && <div><dt className="font-semibold">Points d'attention</dt><dd>{recues.points_attention}</dd></div>}
            {recues.camions_indisponibles.length > 0 && <div><dt className="font-semibold">Camions indisponibles</dt><dd>{recues.camions_indisponibles.map((c) => c.immatriculation).join(', ')}</dd></div>}
            {recues.consignes_securite && <div><dt className="font-semibold">Consignes de sécurité</dt><dd>{recues.consignes_securite}</dd></div>}
            {recues.remarque && <div><dt className="font-semibold">Remarque</dt><dd>{recues.remarque}</dd></div>}
            {recues.cloture_le && <p className="text-xs text-texte-3">Poste clos le {quand(recues.cloture_le)}</p>}
          </dl>
        ) : poste.consignes_recues ? <p className="whitespace-pre-line text-sm">{poste.consignes_recues}</p>
          : <SansDonnees message="Aucune consigne reçue" />}
      </Panneau>

      {!d ? <Chargement /> : (
        <>
          <Panneau titre="Objectif et réalisé du poste">
            {d.objectifs.erreur ? <MessageErreur>Lecture impossible : {d.objectifs.erreur}</MessageErreur> : (
              <dl className="grid grid-cols-1 gap-1 text-sm sm:grid-cols-2">
                {lignesObjectif(d.objectifs.lignes).map((l) => <div key={l.libelle}><dt className="text-texte-3">{l.libelle}</dt><dd className="font-semibold">{l.valeur}</dd></div>)}
              </dl>
            )}
            <Provenance source="v_realisation_objectifs (objectif du shift, tonnage livré provisoire)" heure={heure} />
          </Panneau>

          <Section titre="Équipe et présences" compte={d.equipe.lignes.length} erreur={d.equipe.erreur} vide="Aucun membre affecté au poste">
            <ul>
              {d.equipe.lignes.map((m) => (
                <Ligne key={m.id}>
                  <span className="min-w-0">{m.drivers?.name ?? 'Engin'}{m.vehicles ? ` · ${m.vehicles.registration}` : ''}</span>
                  <Puce teinte={m.present === null ? 'orange' : m.present ? 'vert' : 'rouge'}>
                    {m.present === null ? 'À pointer' : m.present ? (m.retard_minutes ? `Présent, ${m.retard_minutes} min de retard` : 'Présent') : `Absent : ${m.motif_absence ?? ''}`}
                  </Puce>
                </Ligne>
              ))}
            </ul>
          </Section>
          {exploitable && ecrire && (
            <a href={routeSaisieFiche('postes')} className={`${BOUTON_SECONDAIRE} ${CIBLE} w-full px-4`}>Pointer les présences (feuille de présence, FPR)</a>
          )}

          <Section titre="Camions et chauffeurs, rotations" compte={d.voyages.lignes.length} erreur={d.voyages.erreur} vide="Aucun voyage planifié pour ce poste">
            <ul>
              {d.voyages.lignes.map((v) => (
                <Ligne key={v.id} vers={routeDetail('trips', v.id)}>
                  <span className="font-semibold">{v.reference ?? 'Voyage'}</span>
                  <span className="text-texte-2">{v.vehicles?.registration ?? 'camion non affecté'} · {v.drivers?.name ?? 'chauffeur non affecté'}</span>
                  <Puce teinte={voyageEnCours(v.etat) ? 'bleu' : voyageNonTermine(v.etat) ? 'gris' : 'vert'}>{v.etat}</Puce>
                </Ligne>
              ))}
            </ul>
          </Section>

          <Section titre="Étapes à confirmer" compte={d.etapes.lignes.length} erreur={d.etapes.erreur} vide="Aucune étape déclarée en attente">
            <ul>
              {d.etapes.lignes.map((e) => (
                <li key={e.id} className="space-y-2 border-b border-bordure py-2 last:border-b-0">
                  <p className="text-sm"><span className="font-semibold">{e.trip_reference ?? 'Voyage'}</span> · {e.immatriculation ?? ''} · {LIBELLE_ETAPE[e.etape] ?? e.etape} · {quand(e.capture_le)}</p>
                  {!e.confirmable && <p className="text-xs text-texte-3">{e.precedentes_en_attente > 0 ? 'Confirmer d\'abord les étapes précédentes.' : 'Transition non permise depuis l\'état actuel du voyage.'}</p>}
                  {ecrire && (
                    <div className="flex flex-wrap gap-2">
                      <button type="button" disabled={enCours || !e.confirmable} className={`${BOUTON_PRINCIPAL} ${CIBLE} px-4`}
                        onClick={() => void agir(() => supabase.rpc('confirmer_etape_voyage', { p_id: e.id }), 'Étape confirmée.')}>
                        Confirmer
                      </button>
                      <button type="button" disabled={enCours} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`} onClick={() => setRejet({ id: e.id, motif: '' })}>Rejeter</button>
                    </div>
                  )}
                  {rejet?.id === e.id && (
                    <div className="space-y-2">
                      <input value={rejet.motif} onChange={(x) => setRejet({ id: e.id, motif: x.target.value })} placeholder="Motif du rejet (5 caractères au moins)"
                        className={`${CHAMP_FENETRE} ${CIBLE}`} aria-label="Motif du rejet" />
                      <button type="button" disabled={enCours || rejet.motif.trim().length < 5} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}
                        onClick={() => void agir(() => supabase.rpc('rejeter_etape_voyage', { p_id: e.id, p_motif: rejet.motif.trim() }), 'Étape rejetée.')
                          .then((ok) => { if (ok) setRejet(null); })}>
                        Confirmer le rejet
                      </button>
                    </div>
                  )}
                </li>
              ))}
            </ul>
          </Section>

          <Section titre="Arrêts ouverts du site" compte={d.arrets.lignes.length} erreur={d.arrets.erreur} vide="Aucun arrêt ouvert">
            <ul>{d.arrets.lignes.map((a) => (
              <Ligne key={a.id} vers={routeDetail('evenements-terrain', a.id)}>
                <span>{a.libelle ?? a.code ?? 'Arrêt'}</span><span className="text-texte-2">{a.immatriculation ?? ''} · depuis {quand(a.debut_le)}</span>
              </Ligne>
            ))}</ul>
          </Section>

          <Section titre="Défauts ouverts des camions" compte={d.defauts.lignes.length} erreur={d.defauts.erreur} vide="Aucun défaut ouvert sur les camions du poste">
            <ul>{d.defauts.lignes.map((x) => (
              <Ligne key={x.id}>
                <span className="min-w-0">{camionsPoste.find(([id]) => id === x.vehicle_id)?.[1] ?? 'Camion'} · {x.libelle} : {x.derniere_observation}</span>
                <Puce teinte={x.bloquant ? 'rouge' : 'orange'}>{x.bloquant ? 'Bloquant' : 'Non bloquant'}</Puce>
              </Ligne>
            ))}</ul>
          </Section>

          <Section titre="Fiches à contrôler" compte={d.fiches.lignes.length} erreur={d.fiches.erreur} vide="Aucune fiche du poste en attente de contrôle">
            <ul>{d.fiches.lignes.map((f) => <Ligne key={f.id} vers={routeDetail('fiches', f.id)}><span className="font-semibold">{f.numero}</span><span className="text-texte-2">{f.type}</span></Ligne>)}</ul>
          </Section>

          <Section titre="Déclarations du poste à qualifier" compte={d.evenements.lignes.length} erreur={d.evenements.erreur} vide="Aucune déclaration à qualifier depuis l'ouverture">
            <ul>{d.evenements.lignes.map((ev) => (
              <Ligne key={ev.id} vers={routeDetail('evenements-terrain', ev.id)}>
                <span>{ev.type_libelle}</span><span className="text-texte-2">{ev.immatriculation ?? ''} · {quand(ev.capture_le)}</span>
              </Ligne>
            ))}</ul>
          </Section>

          <Section titre="Consignes envoyées aux chauffeurs" compte={d.consignes.lignes.length} erreur={d.consignes.erreur} vide="Aucune consigne envoyée pour ce poste">
            <ul>{d.consignes.lignes.map((c) => (
              <Ligne key={c.id}>
                <span className="min-w-0">{c.immatriculation ?? ''} · {c.texte}</span>
                <Puce teinte={c.annulee_le ? 'gris' : c.lu_le ? 'vert' : c.expiree ? 'gris' : 'orange'}>
                  {c.annulee_le ? 'Annulée' : c.lu_le ? `Lue ${quand(c.lu_le)}` : c.expiree ? 'Expirée, non lue' : 'Non lue'}
                </Puce>
              </Ligne>
            ))}</ul>
          </Section>
          {exploitable && ecrire && (
            <Panneau titre="Envoyer une consigne à tous les camions du poste">
              <div className="space-y-2">
                <select value={consigne.categorie} onChange={(e) => setConsigne({ ...consigne, categorie: e.target.value })} className={`${CHAMP_FENETRE} ${CIBLE}`} aria-label="Catégorie">
                  {CATEGORIES_CONSIGNE.map(([v, l]) => <option key={v} value={v}>{l}</option>)}
                </select>
                <textarea rows={3} value={consigne.texte} onChange={(e) => setConsigne({ ...consigne, texte: e.target.value })}
                  placeholder="Texte de la consigne (3 à 500 caractères)" aria-label="Texte de la consigne" className={CHAMP_FENETRE} />
                <label className="block text-sm"><span className="text-texte-2">Validité (heures, 1 à 72)</span>
                  <input type="number" min={1} max={72} value={consigne.duree} onChange={(e) => setConsigne({ ...consigne, duree: e.target.value })} className={`${CHAMP_FENETRE} ${CIBLE}`} />
                </label>
                <button type="button" disabled={enCours || consigne.texte.trim().length < 3 || consigne.texte.trim().length > 500} className={`${BOUTON_PRINCIPAL} ${CIBLE} w-full px-4`}
                  onClick={() => void agir(() => supabase.rpc('envoyer_consigne_chauffeur', {
                    p_categorie: consigne.categorie, p_texte: consigne.texte.trim(), p_poste_id: poste.id, p_duree_heures: Number.parseInt(consigne.duree, 10) || 12,
                  }), 'Consigne envoyée aux tablettes des camions du poste.').then((ok) => { if (ok) setConsigne({ ...consigne, texte: '' }); })}>
                  Envoyer la consigne
                </button>
              </div>
            </Panneau>
          )}

          {exploitable && ecrire && (
            <Panneau titre="Clôturer le poste">
              {!clotureOuverte ? (
                <button type="button" className={`${BOUTON_SECONDAIRE} ${CIBLE} w-full px-4`} onClick={() => setClotureOuverte(true)}>Préparer la clôture et les consignes de sortie</button>
              ) : (
                <form className="space-y-3" onSubmit={(e) => {
                  e.preventDefault();
                  if (Object.keys(erreursCl).length) return;
                  void agir(() => supabase.rpc(FONCTION_CLOTURE, argsCloture(poste.id, cloture, poste.version)),
                    'Poste clos : les consignes seront reprises à l\'ouverture du poste suivant du site.')
                    .then((ok) => { if (ok) { setCloture(CLOTURE_VIDE); setClotureOuverte(false); } });
                }}>
                  <p className="text-xs text-texte-3">Consignes reprises au poste suivant du site. Au moins un champ, même « rien à signaler ».</p>
                  {erreursCl.consignes && <p className="text-xs text-danger-texte">{erreursCl.consignes}</p>}
                  <label className="block text-sm"><span className="font-medium text-texte-2">Points d'attention</span>
                    <textarea rows={3} value={cloture.points_attention} onChange={(e) => setCloture({ ...cloture, points_attention: e.target.value })} className={CHAMP_FENETRE} />
                  </label>
                  <fieldset className="text-sm">
                    <legend className="font-medium text-texte-2">Camions indisponibles</legend>
                    {camionsPoste.length === 0 ? <p className="text-xs text-texte-3">Aucun camion affecté aux voyages du poste.</p> : camionsPoste.map(([id, immat]) => (
                      <label key={id} className={`flex ${CIBLE} items-center gap-3`}>
                        <input type="checkbox" className="h-5 w-5" checked={cloture.camions_indisponibles.includes(id)}
                          onChange={(e) => setCloture({ ...cloture, camions_indisponibles: e.target.checked ? [...cloture.camions_indisponibles, id] : cloture.camions_indisponibles.filter((x) => x !== id) })} />
                        {immat}
                      </label>
                    ))}
                  </fieldset>
                  <label className="block text-sm"><span className="font-medium text-texte-2">Consignes de sécurité</span>
                    <textarea rows={2} value={cloture.consignes_securite} onChange={(e) => setCloture({ ...cloture, consignes_securite: e.target.value })} className={CHAMP_FENETRE} />
                  </label>
                  <label className="block text-sm"><span className="font-medium text-texte-2">Remarque libre</span>
                    <textarea rows={2} value={cloture.remarque} onChange={(e) => setCloture({ ...cloture, remarque: e.target.value })} className={CHAMP_FENETRE} />
                  </label>
                  <label className="block text-sm"><span className="font-medium text-texte-2">Rapport du poste (facultatif)</span>
                    <textarea rows={2} value={cloture.rapport} onChange={(e) => setCloture({ ...cloture, rapport: e.target.value })} className={CHAMP_FENETRE} />
                  </label>
                  {nonTermines > 0 && (
                    <label className="block text-sm"><span className="font-medium text-texte-2">Motif de clôture ({nonTermines} voyage(s) non terminé(s)) *</span>
                      <input value={cloture.motif} onChange={(e) => setCloture({ ...cloture, motif: e.target.value })} className={`${CHAMP_FENETRE} ${CIBLE}`} />
                      {erreursCl.motif && <span className="text-xs text-danger-texte">{erreursCl.motif}</span>}
                    </label>
                  )}
                  <div className="flex flex-wrap gap-2">
                    <button type="submit" disabled={enCours || Object.keys(erreursCl).length > 0} className={`${BOUTON_PRINCIPAL} ${CIBLE} px-4`}>Clôturer le poste</button>
                    <button type="button" className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`} onClick={() => setClotureOuverte(false)}>Annuler</button>
                  </div>
                </form>
              )}
            </Panneau>
          )}
          <Provenance source="postes, postes_equipe, trips, v_etapes_voyage_a_confirmer, v_arrets_terrain, defauts_vehicule, v_consignes_chauffeur, fiches_terrain, v_evenements_operationnels (droits et périmètre appliqués par le serveur)" heure={heure} />
        </>
      )}
    </div>
  );
};
