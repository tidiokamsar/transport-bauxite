import { useRef, useState, type FormEvent, type ReactNode } from 'react';
import { Save } from 'lucide-react';
import { BOUTON_PRINCIPAL, BOUTON_SECONDAIRE } from './Fenetre';
import { EnTetePage } from './EnTetePage';
import { arianeModule } from './pages';
import { naviguer, routeDetail, routeListe, useGardeSortie } from './routeur';
import { Chargement, MessageErreur } from './Etats';
import { useNecessiteConnexion } from './horsConnexion';
import { LIBELLE_CONNEXION_REQUISE } from '../../lib/connexionRequise';

// Creation et modification en pleine page (D-090, remplace CreateModal et
// EditModal) : validation en temps reel (le module calcule `erreurs`),
// erreur du serveur affichee telle quelle, soumission unique. Saisie modifiee :
// la garde unique du routeur (lot T4) confirme toute sortie (Annuler, menu,
// lien, bouton precedent du navigateur, fermeture de l'onglet).

/** Champ libelle ; l'erreur s'affiche sous le champ, hors du nom accessible. */
export const ChampPage = ({ libelle, aide, erreur, className = '', children }: {
  libelle: string;
  aide?: ReactNode;
  erreur?: string | null;
  className?: string;
  children: ReactNode;
}) => (
  <div className={className}>
    <label className="block text-sm">
      <span className="mb-1.5 block font-medium text-texte-2">{libelle}</span>
      {children}
    </label>
    {aide && <p className="mt-1 text-xs text-texte-3">{aide}</p>}
    {erreur && <p className="mt-1 text-xs text-danger-texte">{erreur}</p>}
  </div>
);

export const SectionFormulaire = ({ titre, children }: { titre: string; children: ReactNode }) => (
  <fieldset className="min-w-0 rounded-xl border border-bordure bg-surface shadow-carte">
    <legend className="sr-only">{titre}</legend>
    <p aria-hidden="true" className="border-b border-bordure px-4 py-3 text-sm font-semibold uppercase tracking-wide text-texte-2 sm:px-5">{titre}</p>
    <div className="grid grid-cols-1 gap-4 p-4 sm:grid-cols-2 sm:p-5">{children}</div>
  </fieldset>
);

export const PageFormulaire = ({
  vue, module, titre, reference, id, description, modifie, erreurs = [], onSoumettre, libelleSoumettre, children, chargement, erreurChargement,
  fonctionHorsLigne,
}: {
  vue: string;
  module: string;
  titre: string;
  /** Reference de l'objet modifie (fil d'Ariane) ; absente en creation. */
  reference?: string;
  id?: string;
  description?: ReactNode;
  modifie: boolean;
  /** Erreurs de saisie courantes : tant qu'il y en a, l'envoi est bloque. */
  erreurs?: string[];
  /**
   * Ecriture (fonction serveur ou table sous RLS). Renvoie le message
   * d'erreur du serveur, ou la route a ouvrir apres succes.
   */
  onSoumettre: () => Promise<{ erreur: string } | { vers: string }>;
  libelleSoumettre: string;
  children: ReactNode;
  chargement?: boolean;
  erreurChargement?: string;
  /**
   * Fonction de la liste blanche hors ligne appelee par `saisirHorsLigne`
   * (T6-06) ; absente, l'enregistrement est desactive hors connexion.
   */
  fonctionHorsLigne?: string;
}) => {
  const [enCours, setEnCours] = useState(false);
  const [erreurServeur, setErreurServeur] = useState('');
  const connexionRequise = useNecessiteConnexion(fonctionHorsLigne);
  const [tente, setTente] = useState(false);
  const verrou = useRef(false);

  useGardeSortie(modifie);

  const retour = id ? routeDetail(vue, id) : routeListe(vue);
  const annuler = () => naviguer(retour);

  const soumettre = async (e: FormEvent<HTMLFormElement>) => {
    e.preventDefault();
    setTente(true);
    if (verrou.current || erreurs.length > 0 || connexionRequise) return;
    verrou.current = true;
    setEnCours(true);
    setErreurServeur('');
    try {
      const r = await onSoumettre();
      if ('erreur' in r) { setErreurServeur(r.erreur); return; }
      naviguer(r.vers, { remplacer: true, forcer: true });
    } finally {
      verrou.current = false;
      setEnCours(false);
    }
  };

  const ariane = arianeModule(vue, module, ...(reference && id ? [{ libelle: reference, vers: routeDetail(vue, id) }] : []), { libelle: titre });

  return (
    <div className="space-y-5">
      <EnTetePage ariane={ariane} titre={titre} sousTitre={description} />
      {erreurChargement ? <MessageErreur>{erreurChargement}</MessageErreur>
        : chargement ? <Chargement />
          : (
            <form aria-label={titre} onSubmit={soumettre} noValidate aria-busy={enCours || undefined} className="space-y-5">
              {erreurServeur && <MessageErreur>Enregistrement refusé par le serveur : {erreurServeur}</MessageErreur>}
              {tente && erreurs.length > 0 && (
                <div role="alert" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
                  <p className="font-semibold">Saisie à compléter :</p>
                  <ul className="list-disc pl-5">{erreurs.map((m) => <li key={m}>{m}</li>)}</ul>
                </div>
              )}
              {children}
              {connexionRequise && <p role="status" data-testid="connexion-requise" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{connexionRequise} Votre saisie reste à l'écran : enregistrez-la au retour du réseau.</p>}
              <div className="sticky bottom-0 z-10 -mx-4 flex flex-col-reverse gap-2 border-t border-bordure bg-surface/95 px-4 py-3 shadow-[0_-4px_12px_-6px_rgba(24,23,22,0.12)] backdrop-blur sm:mx-0 sm:flex-row sm:justify-end sm:rounded-b-xl sm:px-5">
                <button type="button" onClick={annuler} disabled={enCours} className={BOUTON_SECONDAIRE}>Annuler</button>
                <button type="submit" disabled={enCours || Boolean(connexionRequise)} title={connexionRequise ?? undefined}
                  className={BOUTON_PRINCIPAL}>
                  <Save className="h-4 w-4" />{connexionRequise ? LIBELLE_CONNEXION_REQUISE : enCours ? 'Enregistrement…' : libelleSoumettre}
                </button>
              </div>
            </form>
          )}
    </div>
  );
};
