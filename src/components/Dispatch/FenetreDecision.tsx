import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { PageAction } from '../ui/PageAction';
import { camionRefuseParServeur, enginNonAffectable, enginRefuseParServeur, etatNonAffectable, instantane, type Chauffeur, type Engin, type Recommandation } from './recommandation';
import { detailControle, libelleControle, messageErreur } from './controle';
import { libelleEtatOperationnel, type EtatCalcule } from '../Carte/carte';
import { EtatOperationnelDetaille } from '../Carte/EtatOperationnel';
import { OrigineChiffre } from '../ui/InfoBulle';
import { TexteErreur } from '../ui/Etats';

const CONFIANCE = { elevee: 'élevée', moyenne: 'moyenne', faible: 'faible' } as const;

// Decision du dispatcher sur une recommandation (CDC 11.5) : modifier
// (autre camion, chauffeur ou engin), refuser, ou reaffecter un voyage
// affecte. Le motif est obligatoire ; le serveur controle les contraintes
// et historise la decision. D-087 : appel par affecter_voyage avec la version
// lue par l'ecran (conflit concurrent refuse avec un message clair) ; detail
// de la recommandation (contraintes, capacite, duree, confiance).
// Page d'action commune (PageAction, D-090 ; lot T4, D-211 proposee) : motif,
// etats chargement et erreur, refus du serveur affiche tel quel. Nom de
// fichier conserve (references documentaires). Lot R1 (D-277) : etat
// operationnel calcule de chaque camion et engin propose ; un camion
// immobilise, bloque HSE, indisponible ou sans statut, un engin immobilise
// ou bloque HSE, n'est pas selectionnable (le serveur le refuse ; blocage HSE
// et statut absent seulement pour un voyage du jour ou a venir) ; un camion
// ecarte sans refus serveur reste selectionnable, marque non recommande.

type Controle = {
  code: string;
  libelle: string;
  ok: boolean;
  bloquant: boolean;
  detail: string;
  source: string;
};

export type ModeDecision = 'modifiee' | 'refusee' | 'reaffectation';

const TITRES: Record<ModeDecision, string> = {
  refusee: 'Refuser la recommandation',
  reaffectation: 'Réaffecter le voyage',
  modifiee: 'Modifier l\'affectation',
};

export const FenetreDecision = ({
  mode,
  voyageId,
  reference,
  recommandation,
  raison,
  camions,
  chauffeurs,
  engins,
  version,
  versRetour,
  chargement,
  interdit,
  onDecide,
  etats,
  voyagePasse = false,
}: {
  mode: ModeDecision;
  voyageId: string;
  /** Version du voyage pour le dispatch (decisions et suspensions connues). */
  version: number;
  reference: string;
  /** Absente pendant le chargement ou si le voyage n'est pas propose (voir `interdit`). */
  recommandation: Recommandation | null;
  /** Raison de la reaffectation, reprise comme motif propose. */
  raison?: string;
  camions: Engin[];
  chauffeurs: Chauffeur[];
  engins: Engin[];
  /** Sous-page du Dispatch d'ou vient la decision (retour et apres succes). */
  versRetour: string;
  chargement?: boolean;
  interdit?: string | null;
  /** Relecture des donnees du Dispatch apres succes. */
  onDecide: () => void;
  /** Etat calcule par engin (v_etats_flotte) ; undefined = non lu. */
  etats?: Map<string, EtatCalcule>;
  /** Voyage dont la date prevue est passee : le serveur ne le juge pas sur l'etat courant (D-277). */
  voyagePasse?: boolean;
}) => {
  const [camion, setCamion] = useState(recommandation?.camion?.id ?? '');
  const [chauffeur, setChauffeur] = useState(recommandation?.chauffeur?.id ?? '');
  const [engin, setEngin] = useState(recommandation?.engin?.id ?? '');
  const [controles, setControles] = useState<Controle[]>([]);
  const [controlesErreur, setControlesErreur] = useState('');
  const [controlesEnCours, setControlesEnCours] = useState(false);
  const refus = mode === 'refusee';

  // Choix initialises a l'ouverture : la relecture periodique du Dispatch ne
  // remplace jamais un choix en cours (l'ecran remonte la page une fois les
  // donnees lues, cle `key`, quand l'adresse est ouverte directement).
  const recoCamion = recommandation?.camion?.id ?? '';
  const recoChauffeur = recommandation?.chauffeur?.id ?? '';
  const recoEngin = recommandation?.engin?.id ?? '';

  useEffect(() => {
    let actif = true;
    if (refus || !camion || !chauffeur) {
      setControles([]);
      setControlesErreur('');
      setControlesEnCours(false);
      return () => { actif = false; };
    }
    setControlesEnCours(true);
    supabase.rpc('controles_avant_affectation', {
      p_trip: voyageId,
      p_vehicle: camion,
      p_driver: chauffeur,
      p_loader: engin || null,
    }).then(({ data, error }) => {
      if (!actif) return;
      setControlesEnCours(false);
      if (error) {
        setControles([]);
        setControlesErreur(`Contrôles indisponibles (${messageErreur(error)}) : aucune décision ne doit être prise sur cette base.`);
        return;
      }
      setControles((data ?? []) as Controle[]);
      setControlesErreur('');
    });
    return () => { actif = false; };
  }, [refus, camion, chauffeur, engin, voyageId]);

  const modifie = camion !== recoCamion || chauffeur !== recoChauffeur || engin !== recoEngin;
  // Option d'un engin : immatriculation et etat calcule ; refuse par le serveur = non selectionnable ;
  // ecarte de la recommandation sans refus serveur = selectionnable, marque « non recommandé ».
  const option = (e: Engin, refuse: (x: EtatCalcule | undefined) => boolean, ecarte: (etat: string | null | undefined) => boolean) => {
    const x = etats?.get(e.id);
    const refuseServeur = refuse(x);
    return (
      <option key={e.id} value={e.id} disabled={refuseServeur}>
        {e.registration}{etats ? ` · ${libelleEtatOperationnel(x?.etat)}` : ''}
        {refuseServeur ? ' (refusé par le serveur)' : ecarte(x?.etat) ? ' (non recommandé)' : ''}
      </option>
    );
  };
  const etatChoisi = camion ? etats?.get(camion) : undefined;

  return (
    <PageAction
      vue="dispatch"
      module="Dispatch"
      reference={reference}
      id={voyageId}
      titre={TITRES[mode]}
      motif="obligatoire"
      motifInitial={raison ?? ''}
      libelleConfirmer={refus ? 'Refuser' : 'Enregistrer la décision'}
      danger={refus}
      pret={refus || Boolean(camion && chauffeur)}
      modifie={modifie}
      chargement={chargement}
      interdit={interdit}
      versRetour={versRetour}
      messageSucces="Décision enregistrée."
      onExecuter={async (motif) => {
        if (!recommandation) return 'Recommandation absente : revenir au Dispatch.';
        const { error } = await supabase.rpc('affecter_voyage', {
          p_trip_id: voyageId,
          p_decision: refus ? 'refusee' : modifie ? 'modifiee' : 'acceptee',
          p_vehicle_id: refus ? null : camion || null,
          p_driver_id: refus ? null : chauffeur || null,
          p_loader_vehicle_id: refus ? null : engin || null,
          p_recommandation: instantane(recommandation),
          p_motif: motif,
          p_version_attendue: version,
          p_derogation_motif: motif,
        });
        if (error) return messageErreur(error);
        onDecide();
        return null;
      }}
    >
      {recommandation && (
        <div className="space-y-3 text-sm">
          <div className="rounded-lg bg-surface-2 p-3 text-texte-2">
            <p className="font-medium text-texte">Recommandation</p>
            <p>{[recommandation.camion?.registration, recommandation.chauffeur?.name, recommandation.engin?.registration].filter(Boolean).join(' · ') || 'Aucune'}</p>
            <details className="mt-1">
              <summary className="cursor-pointer text-xs font-medium text-texte">Détail de la recommandation (confiance {CONFIANCE[recommandation.confiance]})</summary>
              <ul className="mt-1 list-disc space-y-0.5 pl-4 text-xs">
                {recommandation.explications.map((e) => <li key={e}>{e}</li>)}
                {recommandation.contraintes.map((c) => <li key={c}>Contrainte vérifiée : {c}</li>)}
                <li>Capacité retenue : {recommandation.capacite === null ? 'inconnue' : `${recommandation.capacite} t`}</li>
                <li>Durée estimée : {recommandation.dureeEstimeeMin === null ? 'non mesurée' : `${recommandation.dureeEstimeeMin} min (cycle observé)`}</li>
                {recommandation.manques.map((m) => <li key={m}>Donnée manquante : {m}</li>)}
              </ul>
            </details>
          </div>
          {!refus && controlesEnCours && <p role="status" className="text-xs text-texte-3">Contrôles avant affectation en cours…</p>}
          {!refus && (controlesErreur || controles.length > 0) && (
            <div className="rounded-lg border border-bordure p-3">
              <p className="mb-1 font-medium text-texte">Contrôles avant affectation</p>
              {controlesErreur && <p role="alert" className="text-xs text-danger-texte"><TexteErreur>{controlesErreur}</TexteErreur></p>}
              <ul className="space-y-0.5 text-xs">
                {controles.map((c) => (
                  <li key={c.code}>
                    <span className={c.ok ? 'font-medium text-succes-texte' : c.bloquant ? 'font-medium text-danger-texte' : 'font-medium text-attention-texte'}>
                      {c.ok ? 'OK' : c.bloquant ? 'BLOQUANT' : 'À VÉRIFIER'}
                    </span>
                    {' '}{libelleControle(c)} · {detailControle(c)} <OrigineChiffre source={c.source} question="D'où vient ce contrôle ?" />
                  </li>
                ))}
              </ul>
              {controles.some((c) => c.code === 'tare_validee' && !c.ok) && (
                <p className="mt-1 text-xs text-attention-texte">
                  Tare de référence absente : le motif saisi ci-dessous vaut dérogation journalisée. Aucune tare ne sera inventée.
                </p>
              )}
            </div>
          )}
          {!refus && <p className="text-xs text-texte-3">Un choix différent de la recommandation est enregistré comme « modifiée », avec le motif et les ressources remplacées.</p>}
          {!refus && (
            <>
              <label className="block">
                <span className="mb-1 block font-medium text-texte-2">Camion</span>
                <select value={camion} onChange={(e) => setCamion(e.target.value)} className={CHAMP_FENETRE}>
                  <option value="">Choisir</option>
                  {camions.map((c) => option(c, (x) => camionRefuseParServeur(x, voyagePasse), etatNonAffectable))}
                </select>
              </label>
              {camion && etats && (
                <div className="text-xs text-texte-2">
                  <span className="mb-1 block font-medium text-texte-2">État opérationnel du camion (calculé)</span>
                  {etatChoisi ? <EtatOperationnelDetaille etat={etatChoisi.etat} depuis={etatChoisi.depuis} motif={etatChoisi.motif} /> : 'Sans données'}
                </div>
              )}
              <label className="block">
                <span className="mb-1 block font-medium text-texte-2">Chauffeur</span>
                <select value={chauffeur} onChange={(e) => setChauffeur(e.target.value)} className={CHAMP_FENETRE}>
                  <option value="">Choisir</option>
                  {chauffeurs.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
                </select>
              </label>
              <label className="block">
                <span className="mb-1 block font-medium text-texte-2">Chargeuse ou pelle</span>
                <select value={engin} onChange={(e) => setEngin(e.target.value)} className={CHAMP_FENETRE}>
                  <option value="">Aucune</option>
                  {engins.map((c) => option(c, (x) => enginRefuseParServeur(x, voyagePasse), enginNonAffectable))}
                </select>
              </label>
            </>
          )}
        </div>
      )}
    </PageAction>
  );
};
