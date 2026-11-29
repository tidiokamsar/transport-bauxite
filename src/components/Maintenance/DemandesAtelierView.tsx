import { useCallback, useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { saisirHorsLigne } from '../../lib/offline';
import { useAuth } from '../../contexts/AuthContext';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from '../ui/Fenetre';
import { ChampPage, PageFormulaire, SectionFormulaire } from '../ui/PageFormulaire';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { Chargement, MessageErreur } from '../ui/Etats';
import { ListePieces } from '../ui/PiecesJointes';
import { useSaisie } from '../ui/pages';
import { ecrireRoute, naviguer, poserAnnonce, prendreAnnonce, routeDetail, routeListe, routeNouveau, useRoute } from '../ui/routeur';
import { heureLocale } from '../Evenements/declarations';
import {
  CATEGORIES_DEMANDE, FONCTION_DEMANDE_ATELIER, GRAVITES_DEMANDE, STATUTS_DEMANDE, VUE_DEMANDES_ATELIER, argsDemande, demandeOuverte, erreursDemande,
  type Position, type SaisieDemande, type StatutDemande,
} from './demandesAtelier';

// Demandes d'intervention interne (lot M7, D-240) : le terrain signale une
// panne a l'atelier KOGON depuis le telephone (file hors ligne, position
// facultative, photos une fois la demande recue) ; l'atelier la prend en
// charge, la transforme en ordre de travail, la rejette ou l'oriente vers
// Neemba (une panne a la charge du loueur reste une immobilisation et une
// demande d'intervention du loueur, ecrans existants). Jamais de suppression.

const MODULE = 'Maintenance';
const CIBLE = 'min-h-[48px]';
const COLONNES = 'id, numero, vehicle_id, immatriculation, site_nom, categorie, gravite, immobilisant, description, constate_le, position_fournie, latitude, longitude, precision_m, demande_par, demande_par_nom, demande_le, statut, pris_en_charge_par_nom, pris_en_charge_le, ordre_travail_id, ordre_travail_numero, traite_par_nom, traite_le, motif, version, nb_pieces, evenement_id';

interface Demande {
  id: string; numero: string; vehicle_id: string; immatriculation: string | null; site_nom: string | null; categorie: string; gravite: string;
  immobilisant: boolean; description: string; constate_le: string; position_fournie: boolean; latitude: number | null; longitude: number | null;
  precision_m: number | null; demande_par: string; demande_par_nom: string | null; demande_le: string; statut: StatutDemande;
  pris_en_charge_par_nom: string | null; pris_en_charge_le: string | null; ordre_travail_id: string | null; ordre_travail_numero: string | null;
  traite_par_nom: string | null; traite_le: string | null; motif: string | null; version: number; nb_pieces: number; evenement_id: string | null;
}

const quand = (iso: string | null) => (iso ? new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '-');
const libelle = (liste: readonly [string, string][], v: string) => liste.find(([c]) => c === v)?.[1] ?? v;
const PuceStatut = ({ statut }: { statut: StatutDemande }) => {
  const s = STATUTS_DEMANDE[statut] ?? { libelle: statut, teinte: 'gris' as const };
  return <Puce teinte={s.teinte}>{s.libelle}</Puce>;
};

const Liste = () => {
  const route = useRoute();
  const toutes = route.requete.filtre === 'toutes';
  const [lignes, setLignes] = useState<Demande[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [annonce] = useState(() => prendreAnnonce());
  useEffect(() => {
    let actif = true;
    let q = supabase.from('v_demandes_atelier').select(COLONNES).order('demande_le', { ascending: false }).limit(200);
    if (!toutes) q = q.in('statut', ['nouvelle', 'prise_en_charge']);
    q.then(({ data, error }) => {
      if (!actif) return;
      setErreur(error?.message ?? ''); setLignes((data ?? []) as Demande[]); setHeure(new Date());
    });
    return () => { actif = false; };
  }, [toutes]);
  const filtrer = (f: string) => naviguer(ecrireRoute({ vue: VUE_DEMANDES_ATELIER, mode: 'liste', requete: f ? { filtre: f } : {} }), { remplacer: true });
  return (
    <div className="mx-auto max-w-3xl space-y-4 p-4">
      <h1 className="text-xl font-black text-texte">Demandes d'intervention interne</h1>
      <p className="text-sm text-texte-3">Pannes signalées par le terrain à l'atelier KOGON. Les pannes à la charge de Neemba passent par une immobilisation et une demande d'intervention du loueur.</p>
      {annonce && <p role="status" className="rounded-md bg-surface-2 p-3 text-sm">{annonce}</p>}
      <div className="flex flex-wrap gap-2">
        <a href={routeNouveau(VUE_DEMANDES_ATELIER)} className={`${BOUTON_PRINCIPAL} ${CIBLE} px-4`}>Signaler une panne</a>
        <button type="button" aria-pressed={!toutes} onClick={() => filtrer('')} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}>À traiter</button>
        <button type="button" aria-pressed={toutes} onClick={() => filtrer('toutes')} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}>Toutes</button>
      </div>
      {lignes === null ? <Chargement /> : erreur ? <MessageErreur>Lecture impossible : {erreur}</MessageErreur>
        : lignes.length === 0 ? <SansDonnees message={toutes ? 'Aucune demande' : 'Aucune demande à traiter'} /> : (
          <ul className="space-y-2">
            {lignes.map((d) => (
              <li key={d.id}>
                <a href={routeDetail(VUE_DEMANDES_ATELIER, d.id)} className="block min-h-[72px] rounded-xl border border-bordure bg-surface p-3 hover:bg-surface-2">
                  <span className="flex flex-wrap items-center justify-between gap-2">
                    <span className="font-bold">{d.numero} · {d.immatriculation ?? 'camion'}</span>
                    <PuceStatut statut={d.statut} />
                  </span>
                  <span className="block text-sm text-texte-2">{libelle(CATEGORIES_DEMANDE, d.categorie)} · gravité {libelle(GRAVITES_DEMANDE, d.gravite).toLowerCase()}{d.immobilisant ? ' · camion arrêté' : ''}</span>
                  <span className="block text-xs text-texte-3">Constat du {quand(d.constate_le)} par {d.demande_par_nom ?? 'inconnu'}</span>
                </a>
              </li>
            ))}
          </ul>
        )}
      <Provenance source="v_demandes_atelier (vos demandes ; atelier : périmètre de site)" heure={heure} />
    </div>
  );
};

const Nouvelle = () => {
  const route = useRoute();
  const [clientId] = useState(() => crypto.randomUUID());
  const initial = useMemo<SaisieDemande>(() => ({
    vehicle_id: route.requete.camion ?? '', categorie: '', gravite: '', description: '', constate_le: heureLocale(Date.now()), immobilisant: false,
  }), [route.requete.camion]);
  const evenement = route.requete.evenement ?? null;
  const { valeurs, poser, modifie } = useSaisie(initial);
  const [camions, setCamions] = useState<{ id: string; registration: string }[] | null>(null);
  const [erreurCamions, setErreurCamions] = useState('');
  const [position, setPosition] = useState<Position | null>(null);
  const [etatPosition, setEtatPosition] = useState('');

  useEffect(() => {
    let actif = true;
    supabase.from('vehicles').select('id, registration').order('registration').then(({ data, error }) => {
      if (!actif) return;
      if (error) setErreurCamions(`Liste des camions indisponible : ${error.message}`);
      setCamions((data ?? []) as { id: string; registration: string }[]);
    });
    return () => { actif = false; };
  }, []);

  // Position facultative (D-258) : prise seulement sur demande, jamais inventee.
  const localiser = () => {
    if (!('geolocation' in navigator)) { setEtatPosition('Géolocalisation indisponible sur cet appareil.'); return; }
    setEtatPosition('Recherche de la position…');
    navigator.geolocation.getCurrentPosition(
      (p) => {
        setPosition({ latitude: p.coords.latitude, longitude: p.coords.longitude, precision_m: Number.isFinite(p.coords.accuracy) ? p.coords.accuracy : null, capture_le: new Date(p.timestamp).toISOString() });
        setEtatPosition(`Position relevée (précision ${Math.round(p.coords.accuracy)} m).`);
      },
      (e) => setEtatPosition(`Position non obtenue : ${e.message}. La demande part sans position.`),
      { enableHighAccuracy: true, timeout: 15000, maximumAge: 60000 },
    );
  };

  const erreurs = erreursDemande(valeurs);
  return (
    <PageFormulaire vue={VUE_DEMANDES_ATELIER} module={MODULE} titre="Signaler une panne à l'atelier"
      description="Demande d'intervention interne à l'atelier KOGON. Elle ne déclare pas d'immobilisation et ne crée pas d'ordre de travail : l'atelier décide. Photos : depuis la demande, une fois reçue."
      modifie={modifie} erreurs={Object.values(erreurs)} libelleSoumettre="Envoyer la demande" fonctionHorsLigne={FONCTION_DEMANDE_ATELIER}
      onSoumettre={async () => {
        const { data, error, file, clientId: idFile } = await saisirHorsLigne(FONCTION_DEMANDE_ATELIER, argsDemande(valeurs, clientId, position, evenement));
        if (file) {
          poserAnnonce(`Demande enregistrée sur ce poste, en attente d'envoi : NON REÇUE par le serveur (identifiant client ${idFile ?? 'inconnu'}). Suivi : Saisies hors connexion.`);
          return { vers: routeListe(VUE_DEMANDES_ATELIER) };
        }
        if (error) return { erreur: error.message };
        poserAnnonce('Demande reçue par l\'atelier. Vous pouvez joindre des photos.');
        return { vers: typeof data === 'string' ? routeDetail(VUE_DEMANDES_ATELIER, data) : routeListe(VUE_DEMANDES_ATELIER) };
      }}
    >
      <SectionFormulaire titre="Panne">
        <ChampPage libelle="Camion *" erreur={erreurs.vehicle_id ?? (erreurCamions || null)}>
          <select value={valeurs.vehicle_id} onChange={(e) => poser('vehicle_id', e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`}>
            <option value="">{camions === null ? 'Chargement des camions…' : 'Choisir'}</option>
            {(camions ?? []).map((c) => <option key={c.id} value={c.id}>{c.registration}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Catégorie *" erreur={erreurs.categorie}>
          <select value={valeurs.categorie} onChange={(e) => poser('categorie', e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`}>
            <option value="">Choisir</option>
            {CATEGORIES_DEMANDE.map(([c, l]) => <option key={c} value={c}>{l}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Gravité *" erreur={erreurs.gravite}>
          <select value={valeurs.gravite} onChange={(e) => poser('gravite', e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`}>
            <option value="">Choisir</option>
            {GRAVITES_DEMANDE.map(([c, l]) => <option key={c} value={c}>{l}</option>)}
          </select>
        </ChampPage>
        <ChampPage libelle="Constaté le *" erreur={erreurs.constate_le} aide="Heure du constat, pas celle de l'envoi.">
          <input type="datetime-local" value={valeurs.constate_le} onChange={(e) => poser('constate_le', e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`} />
        </ChampPage>
        <ChampPage libelle="Description *" erreur={erreurs.description} aide={`${valeurs.description.trim().length} / 2000 caractères.`} className="sm:col-span-2">
          <textarea rows={4} value={valeurs.description} onChange={(e) => poser('description', e.target.value)} className={CHAMP_FENETRE} />
        </ChampPage>
        <label className={`flex ${CIBLE} items-center gap-3 text-sm`}>
          <input type="checkbox" className="h-5 w-5" checked={valeurs.immobilisant} onChange={(e) => poser('immobilisant', e.target.checked)} />
          Le camion ne peut plus rouler
        </label>
        <div className="space-y-1 text-sm">
          <button type="button" onClick={localiser} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}>Joindre ma position (facultatif)</button>
          {etatPosition && <p className="text-xs text-texte-3" role="status">{etatPosition}</p>}
          {evenement && <p className="text-xs text-texte-3">Rattachée à la déclaration terrain d'origine.</p>}
        </div>
      </SectionFormulaire>
    </PageFormulaire>
  );
};

const Detail = ({ id }: { id: string }) => {
  const { user, hasPermission } = useAuth();
  const atelier = hasPermission('maintenance', 'create');
  const [d, setD] = useState<Demande | null>(null);
  const [erreur, setErreur] = useState('');
  const [annonce] = useState(() => prendreAnnonce());
  const [message, setMessage] = useState('');
  const [erreurAction, setErreurAction] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [titre, setTitre] = useState('');
  const [motif, setMotif] = useState('');

  const lire = useCallback(async () => {
    const { data, error } = await supabase.from('v_demandes_atelier').select(COLONNES).eq('id', id).maybeSingle();
    if (error) { setErreur(error.message); return; }
    if (!data) { setErreur('Demande introuvable ou hors de vos sites autorisés.'); return; }
    setErreur(''); setD(data as Demande);
  }, [id]);
  useEffect(() => { void lire(); }, [lire]);

  const agir = async (fonction: string, args: Record<string, unknown>, succes: string) => {
    if (enCours) return;
    setEnCours(true); setErreurAction(''); setMessage('');
    const { error } = await supabase.rpc(fonction, args);
    setEnCours(false);
    if (error) { setErreurAction(error.message); return; }
    setMessage(succes); setMotif(''); await lire();
  };

  if (erreur) return <div className="mx-auto max-w-3xl p-4"><MessageErreur>{erreur}</MessageErreur></div>;
  if (!d) return <Chargement />;
  const ouverte = demandeOuverte(d.statut);
  const motifOk = motif.trim().length >= 5;

  return (
    <div className="mx-auto max-w-3xl space-y-4 p-4">
      <a href={routeListe(VUE_DEMANDES_ATELIER)} className="text-sm text-action underline">Demandes d'intervention interne</a>
      <header className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-black text-texte">{d.numero} · {d.immatriculation ?? 'camion'}</h1>
        <PuceStatut statut={d.statut} />
      </header>
      {annonce && <p role="status" className="rounded-md bg-surface-2 p-3 text-sm">{annonce}</p>}
      {message && <p role="status" className="rounded-md bg-surface-2 p-3 text-sm">{message}</p>}
      {erreurAction && <MessageErreur>{erreurAction}</MessageErreur>}
      <Panneau titre="Constat">
        <dl className="grid grid-cols-1 gap-2 text-sm sm:grid-cols-2">
          <div><dt className="text-texte-3">Catégorie, gravité</dt><dd>{libelle(CATEGORIES_DEMANDE, d.categorie)}, {libelle(GRAVITES_DEMANDE, d.gravite).toLowerCase()}{d.immobilisant ? ', camion arrêté' : ''}</dd></div>
          <div><dt className="text-texte-3">Constaté le</dt><dd>{quand(d.constate_le)}</dd></div>
          <div><dt className="text-texte-3">Demandé par</dt><dd>{d.demande_par_nom ?? 'inconnu'}, le {quand(d.demande_le)}</dd></div>
          <div><dt className="text-texte-3">Site</dt><dd>{d.site_nom ?? 'non renseigné'}</dd></div>
          <div><dt className="text-texte-3">Position</dt><dd>{d.position_fournie && d.latitude !== null ? `${d.latitude.toFixed(5)}, ${d.longitude?.toFixed(5)}${d.precision_m !== null ? ` (± ${Math.round(d.precision_m)} m)` : ''}` : 'non fournie'}</dd></div>
          {d.evenement_id && <div><dt className="text-texte-3">Déclaration d'origine</dt><dd><a className="text-action underline" href={routeDetail('evenements-terrain', d.evenement_id)}>Ouvrir</a></dd></div>}
          <div className="sm:col-span-2"><dt className="text-texte-3">Description</dt><dd className="whitespace-pre-line">{d.description}</dd></div>
        </dl>
      </Panneau>
      {!ouverte && (
        <Panneau titre="Issue">
          <p className="text-sm">{STATUTS_DEMANDE[d.statut]?.libelle} par {d.traite_par_nom ?? 'inconnu'}, le {quand(d.traite_le)}.</p>
          {d.motif && <p className="text-sm">Motif : {d.motif}</p>}
          {d.ordre_travail_id && <a className="text-sm text-action underline" href={routeDetail('maintenance', d.ordre_travail_id)}>Ordre de travail {d.ordre_travail_numero ?? ''}</a>}
          {d.statut === 'orientee_loueur' && <p className="text-sm"><a className="text-action underline" href={routeListe('immobilisations')}>Immobilisations</a> et <a className="text-action underline" href={routeListe('interventions-loueur')}>interventions Neemba</a>.</p>}
        </Panneau>
      )}
      {ouverte && atelier && (
        <Panneau titre="Traitement par l'atelier">
          <div className="space-y-3">
            {d.statut === 'nouvelle' && (
              <button type="button" disabled={enCours} className={`${BOUTON_SECONDAIRE} ${CIBLE} w-full px-4`}
                onClick={() => void agir('prendre_en_charge_demande_atelier', { p_id: d.id, p_version: d.version }, 'Demande prise en charge.')}>
                Prendre en charge
              </button>
            )}
            {d.pris_en_charge_le && <p className="text-xs text-texte-3">Prise en charge par {d.pris_en_charge_par_nom ?? 'inconnu'} le {quand(d.pris_en_charge_le)}.</p>}
            <label className="block text-sm"><span className="font-medium text-texte-2">Titre de l'ordre de travail</span>
              <input value={titre} onChange={(e) => setTitre(e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`} />
            </label>
            <button type="button" disabled={enCours || !titre.trim()} className={`${BOUTON_PRINCIPAL} ${CIBLE} w-full px-4`}
              onClick={() => void agir('transformer_demande_atelier', { p_id: d.id, p_titre: titre.trim(), p_version: d.version }, 'Ordre de travail créé (atelier interne).')}>
              Créer l'ordre de travail
            </button>
            <label className="block text-sm"><span className="font-medium text-texte-2">Motif (rejet ou orientation vers Neemba, 5 caractères au moins)</span>
              <input value={motif} onChange={(e) => setMotif(e.target.value)} className={`${CHAMP_FENETRE} ${CIBLE}`} />
            </label>
            <div className="flex flex-wrap gap-2">
              <button type="button" disabled={enCours || !motifOk} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}
                onClick={() => void agir('orienter_demande_atelier_loueur', { p_id: d.id, p_motif: motif.trim(), p_version: d.version },
                  'Demande orientée vers Neemba : déclarer l\'immobilisation puis l\'intervention du loueur.')}>
                À la charge de Neemba
              </button>
              <button type="button" disabled={enCours || !motifOk} className={`${BOUTON_SECONDAIRE} ${CIBLE} px-4`}
                onClick={() => void agir('rejeter_demande_atelier', { p_id: d.id, p_motif: motif.trim(), p_version: d.version }, 'Demande rejetée.')}>
                Rejeter
              </button>
            </div>
          </div>
        </Panneau>
      )}
      <Panneau titre={`Photos (${d.nb_pieces})`}>
        <ListePieces objetType="demande_atelier" objetId={d.id}
          peutDeposer={d.demande_par === user?.id || atelier} />
      </Panneau>
    </div>
  );
};

export const DemandesAtelierView = () => {
  const route = useRoute();
  if (route.mode === 'nouveau') return <Nouvelle />;
  if (route.mode === 'detail' && route.id) return <Detail id={route.id} />;
  return <Liste />;
};
