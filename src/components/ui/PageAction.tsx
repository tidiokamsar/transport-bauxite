import { useRef, useState, type FormEvent, type ReactNode } from 'react';
import { BOUTON_DANGER, BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, CHAMP_FENETRE } from './Fenetre';
import { FilAriane } from './PageDetail';
import { arianeModule, motifValide, type ExigenceMotif } from './pages';
import { SansDonnees } from './Panneau';
import { naviguer, poserAnnonce, routeDetail, useGardeSortie } from './routeur';
import { Chargement, MessageErreur } from './Etats';
import { useNecessiteConnexion } from './horsConnexion';
import { LIBELLE_CONNEXION_REQUISE } from '../../lib/connexionRequise';

// Action metier en pleine page (D-090, remplace ActionDialog et les
// window.prompt) : suspendre, desactiver, valider, rejeter... Le motif est
// obligatoire quand la regle l'exige ; l'ecriture est la fonction serveur
// existante ; apres succes, retour a la fiche avec un message.

export const PageAction = ({
  vue, module, reference, id, titre, description, motif: exigence, motifMinimum = 3, libelleConfirmer, danger = false,
  interdit, onExecuter, messageSucces, children, pret = true, chargement, erreurChargement, versApres, fonctionHorsLigne,
  versRetour, motifInitial = '', libelleMotif = 'Motif', modifie = false,
}: {
  vue: string;
  module: string;
  reference: string;
  id: string;
  titre: string;
  description?: ReactNode;
  motif: ExigenceMotif;
  motifMinimum?: number;
  libelleConfirmer: string;
  danger?: boolean;
  /** Raison pour laquelle l'action n'est pas possible (droit ou etat) ; null = possible. */
  interdit?: string | null;
  /** Renvoie le message d'erreur du serveur, ou null en cas de succes. */
  onExecuter: (motif: string) => Promise<string | null>;
  messageSucces: string;
  /** Champs supplementaires propres a l'action. */
  children?: ReactNode;
  pret?: boolean;
  chargement?: boolean;
  erreurChargement?: string;
  /** Page ouverte apres succes ; par defaut la fiche (ex. liste apres une suppression). */
  versApres?: string;
  /** Fonction de la liste blanche hors ligne, si l'action passe par `saisirHorsLigne` (T6-06). */
  fonctionHorsLigne?: string;
  /**
   * Page de retour (Annuler, fil d'Ariane, action impossible) quand l'action
   * n'a pas de fiche propre (ex. decision du Dispatch : sous-page d'origine) ;
   * c'est aussi la page ouverte apres succes si `versApres` est absent.
   */
  versRetour?: string;
  /** Motif propose a l'ouverture (ex. raison d'une reaffectation), modifiable. */
  motifInitial?: string;
  /** Libelle du champ motif (ex. « Consignes ») ; la marque d'obligation est ajoutee. */
  libelleMotif?: string;
  /** Champs propres a l'action modifies : la sortie est confirmee comme pour le motif. */
  modifie?: boolean;
}) => {
  const connexionRequise = useNecessiteConnexion(fonctionHorsLigne);
  const [motif, setMotif] = useState(motifInitial);
  const retour = versRetour ?? routeDetail(vue, id);
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const verrou = useRef(false);
  const valide = motifValide(motif, exigence, motifMinimum) && pret;
  // Motif saisi et non envoye : la garde unique du routeur confirme la sortie.
  useGardeSortie((modifie || motif.trim() !== motifInitial.trim()) && !enCours);

  const executer = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    if (verrou.current || !valide || interdit || connexionRequise) return;
    verrou.current = true;
    setEnCours(true);
    setErreur('');
    try {
      const echec = await onExecuter(motif.trim());
      if (echec) { setErreur(echec); return; }
      poserAnnonce(messageSucces);
      naviguer(versApres ?? retour, { remplacer: true, forcer: true });
    } finally {
      verrou.current = false;
      setEnCours(false);
    }
  };

  return (
    <div className="max-w-3xl space-y-5">
      <FilAriane elements={arianeModule(vue, module, { libelle: reference, vers: retour }, { libelle: titre })} />
      <h1 className="text-2xl font-black text-texte">{titre}</h1>
      {erreurChargement ? <MessageErreur>{erreurChargement}</MessageErreur>
        : chargement ? <Chargement />
          : interdit ? (
            <div className="space-y-3">
              <SansDonnees message="Action impossible" detail={interdit} />
              <a href={retour} className={BOUTON_SECONDAIRE}>{versRetour ? 'Retour' : 'Retour à la fiche'}</a>
            </div>
          ) : (
            <form aria-label={titre} onSubmit={executer} aria-busy={enCours || undefined} className="space-y-4 rounded-2xl border border-bordure bg-surface p-4 shadow-carte sm:p-5">
              {description && <div className="text-sm text-texte-2">{description}</div>}
              {erreur && <MessageErreur>Action refusée par le serveur : {erreur}</MessageErreur>}
              {children}
              {exigence !== 'aucun' && (
                <div>
                  <label className="block text-sm">
                    <span className="mb-1 block font-medium text-texte-2">{exigence === 'obligatoire' ? `${libelleMotif} *` : `${libelleMotif} (facultatif)`}</span>
                    <textarea value={motif} onChange={(e) => setMotif(e.target.value)} rows={3} className={CHAMP_FENETRE} />
                  </label>
                  {exigence === 'obligatoire' && !motifValide(motif, exigence, motifMinimum) && (
                    <p className="mt-1 text-xs text-texte-3">{libelleMotif} obligatoire ({motifMinimum} caractères au moins), conservé au journal.</p>
                  )}
                </div>
              )}
              {connexionRequise && <p role="status" data-testid="connexion-requise" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{connexionRequise}</p>}
              <div className="flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
                <a href={retour} className={`${BOUTON_SECONDAIRE} text-center`}>Annuler</a>
                <button type="submit" disabled={!valide || enCours || Boolean(connexionRequise)} title={connexionRequise ?? undefined}
                  className={danger ? BOUTON_DANGER : BOUTON_PRINCIPAL}>
                  {connexionRequise ? LIBELLE_CONNEXION_REQUISE : enCours ? 'En cours…' : libelleConfirmer}
                </button>
              </div>
            </form>
          )}
    </div>
  );
};
