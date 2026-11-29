import { useEffect, useId, useRef, type FormEvent, type ReactNode } from 'react';
import { MessageErreur } from './Etats';
import { X } from 'lucide-react';

// Fenetre modale commune (D-077 : bibliotheque CreateModal, EditModal,
// ActionDialog). Hauteur bornee a l'ecran : l'en-tete et le pied restent
// visibles, seul le contenu defile. Plein ecran moins 16 px sur telephone.
// Echap et clic sur le fond ferment la fenetre, sauf pendant un envoi.
// Avec `onSubmit`, contenu et pied sont dans un meme <form> : Entree soumet
// et le bouton principal du pied peut etre de type submit.

// Fenetres ouvertes, de la plus ancienne a la plus recente : Echap ne ferme
// que la derniere ; le defilement de la page reste bloque tant qu'il en reste une.
const pile: symbol[] = [];
let debordementInitial = '';

const FOCUSABLES = 'input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), button:not([disabled]), a[href], [tabindex]:not([tabindex="-1"])';

export interface FenetreProps {
  titre: ReactNode;
  sousTitre?: ReactNode;
  /** Icone affichee a gauche du titre. */
  icone?: ReactNode;
  onFermer: () => void;
  /** Boutons du pied, alignes a droite (empiles sur telephone, le dernier en haut). */
  pied?: ReactNode;
  /** Classe max-w-* du dialogue. */
  largeur?: string;
  /** Envoi en cours : Echap, fond et croix ne ferment plus. */
  enCours?: boolean;
  /** Contenu et pied places dans un <form> soumis par Entree. */
  onSubmit?: (e: FormEvent<HTMLFormElement>) => void;
  /** Identifiant du <form> (boutons exterieurs via l'attribut form=). */
  formulaireId?: string;
  /** Marges du contenu (classe Tailwind), par defaut px-4 py-4 sm:px-6 sm:py-5. */
  corpsClassName?: string;
  /** Classe z-index de la superposition (au-dessus d'une carte Leaflet : z-[2000]). */
  zClasse?: string;
  /** Nom accessible quand le titre n'est pas du texte simple. */
  ariaLabel?: string;
  children: ReactNode;
}

export const Fenetre = ({
  titre,
  sousTitre,
  icone,
  onFermer,
  pied,
  largeur = 'max-w-2xl',
  enCours = false,
  onSubmit,
  formulaireId,
  corpsClassName = 'px-4 py-4 sm:px-6 sm:py-5',
  zClasse = 'z-[900]',
  ariaLabel,
  children,
}: FenetreProps) => {
  const idTitre = useId();
  const dialogue = useRef<HTMLDivElement>(null);
  const corps = useRef<HTMLDivElement>(null);
  const fermer = useRef(onFermer);
  const occupe = useRef(enCours);
  fermer.current = onFermer;
  occupe.current = enCours;
  const appuiSurFond = useRef(false);

  useEffect(() => {
    const cle = Symbol('fenetre');
    const origine = document.activeElement instanceof HTMLElement ? document.activeElement : null;
    if (pile.length === 0) {
      debordementInitial = document.body.style.overflow;
      document.body.style.overflow = 'hidden';
    }
    pile.push(cle);

    // Focus initial : premier champ du contenu, sinon premier bouton, sinon le dialogue.
    const cible = corps.current?.querySelector<HTMLElement>(FOCUSABLES)
      ?? dialogue.current?.querySelector<HTMLElement>(FOCUSABLES)
      ?? dialogue.current;
    cible?.focus({ preventScroll: true });

    const clavier = (e: KeyboardEvent) => {
      if (pile[pile.length - 1] !== cle) return;
      if (e.key === 'Escape') {
        if (occupe.current) return;
        e.stopPropagation();
        fermer.current();
        return;
      }
      if (e.key !== 'Tab' || !dialogue.current) return;
      // Le focus reste dans la fenetre.
      const elements = Array.from(dialogue.current.querySelectorAll<HTMLElement>(FOCUSABLES))
        .filter((el) => el.offsetParent !== null || el === document.activeElement);
      if (elements.length === 0) {
        e.preventDefault();
        return;
      }
      const premier = elements[0];
      const dernier = elements[elements.length - 1];
      const actif = document.activeElement;
      if (e.shiftKey && (actif === premier || !dialogue.current.contains(actif))) {
        e.preventDefault();
        dernier.focus();
      } else if (!e.shiftKey && (actif === dernier || !dialogue.current.contains(actif))) {
        e.preventDefault();
        premier.focus();
      }
    };
    document.addEventListener('keydown', clavier);

    return () => {
      document.removeEventListener('keydown', clavier);
      const i = pile.indexOf(cle);
      if (i >= 0) pile.splice(i, 1);
      if (pile.length === 0) document.body.style.overflow = debordementInitial;
      if (origine && document.contains(origine)) origine.focus({ preventScroll: true });
    };
  }, []);

  const contenu = (
    <>
      <div ref={corps} data-fenetre-corps="" className={`min-h-0 flex-1 overflow-y-auto overscroll-contain ${corpsClassName}`}>
        {children}
      </div>
      {pied && (
        <footer className="flex shrink-0 flex-col-reverse gap-2 border-t border-bordure px-4 py-3 sm:flex-row sm:items-center sm:justify-end sm:px-6 sm:py-4 [&>*]:w-full sm:[&>*]:w-auto">
          {pied}
        </footer>
      )}
    </>
  );


  return (
    <div
      className={`fixed inset-0 ${zClasse} flex items-center justify-center bg-black/40 p-4`}
      onMouseDown={(e) => { appuiSurFond.current = e.target === e.currentTarget; }}
      onClick={(e) => {
        if (e.target === e.currentTarget && appuiSurFond.current && !enCours) onFermer();
        appuiSurFond.current = false;
      }}
    >
      <div
        ref={dialogue}
        role="dialog"
        aria-modal="true"
        aria-labelledby={ariaLabel ? undefined : idTitre}
        aria-label={ariaLabel}
        aria-busy={enCours || undefined}
        tabIndex={-1}
        className={`flex max-h-[calc(100dvh-2rem)] w-full ${largeur} flex-col overflow-hidden rounded-xl border border-bordure bg-surface shadow-flottant outline-none sm:max-h-[90vh]`}
      >
        <header className="flex shrink-0 items-start justify-between gap-3 border-b border-bordure px-4 py-3 sm:px-6 sm:py-4">
          <div className="flex min-w-0 items-center gap-3">
            {icone && <span className="shrink-0">{icone}</span>}
            <div className="min-w-0">
              <h2 id={idTitre} className="text-lg font-bold tracking-tight text-texte">{titre}</h2>
              {sousTitre && <div className="mt-0.5 text-sm text-texte-3">{sousTitre}</div>}
            </div>
          </div>
          <button
            type="button"
            onClick={onFermer}
            disabled={enCours}
            className="shrink-0 rounded-lg p-2 text-texte-3 hover:bg-surface-2 disabled:opacity-40"
            aria-label="Fermer"
          >
            <X className="h-5 w-5" />
          </button>
        </header>
        {onSubmit ? (
          <form id={formulaireId} onSubmit={onSubmit} className="flex min-h-0 flex-1 flex-col">
            {contenu}
          </form>
        ) : contenu}
      </div>
    </div>
  );
};

/** Message d'erreur (serveur ou saisie) en haut du contenu. */
export const ErreurFenetre = ({ children, className = '' }: { children: ReactNode; className?: string }) =>
  children ? <MessageErreur className={className}>{children}</MessageErreur> : null;

/** Champ libelle ; `requis` ajoute la marque d'obligation. */
export const ChampFenetre = ({ libelle, requis, aide, className = '', children }: {
  libelle: ReactNode;
  requis?: boolean;
  aide?: ReactNode;
  className?: string;
  children: ReactNode;
}) => (
  <label className={`block text-sm ${className}`}>
    <span className="mb-1 block font-medium text-texte-2">
      {libelle}
      {requis && <span className="ml-0.5 text-danger-texte" aria-hidden="true">*</span>}
    </span>
    {children}
    {aide && <span className="mt-1 block text-xs text-texte-3">{aide}</span>}
  </label>
);

/** Grille des champs : une colonne sur telephone, deux au-dela. */
export const GRILLE_FENETRE = 'grid grid-cols-1 gap-4 sm:grid-cols-2';
export const CHAMP_FENETRE = 'cible-tactile w-full rounded-md border border-bordure-forte bg-surface px-3 py-2 text-sm text-texte shadow-sm placeholder:text-texte-3 focus:border-focus focus:outline-none focus:ring-2 focus:ring-focus/20 disabled:bg-surface-2 disabled:text-texte-3';
// Boutons historiques (D-077), alignes sur classesBouton (refonte visuelle) ;
// nouveau code : composant Bouton ou classesBouton (ui/classesBouton).
// Chaines litterales (rafraichissement rapide) egales a classesBouton(...), verifie par charte.test.ts.
export const BOUTON_PRINCIPAL = 'inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60 bg-action text-action-texte shadow-sm hover:bg-action-survol cible-tactile px-4 py-2 text-sm';
export const BOUTON_SECONDAIRE = 'inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60 border border-bordure-forte bg-surface text-texte-2 shadow-sm hover:border-texte-3/40 hover:bg-surface-2 hover:text-texte cible-tactile px-4 py-2 text-sm';
export const BOUTON_DANGER = 'inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60 bg-danger text-white shadow-sm hover:bg-danger-survol cible-tactile px-4 py-2 text-sm';
