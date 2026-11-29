// Classes des boutons de la charte (lot T4, doc 18 section 6.1 ; refonte
// visuelle D-222 proposee : angles plus droits, hauteur tactile 40 px en
// taille md), hors du fichier composant (rafraichissement rapide de Vite).

export type VarianteBouton = 'principal' | 'secondaire' | 'danger' | 'danger-contour' | 'fantome' | 'lien';
export type TailleBouton = 'sm' | 'md' | 'lg';

const BASE = 'inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-md font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60';

const VARIANTES: Record<VarianteBouton, string> = {
  principal: 'bg-action text-action-texte shadow-sm hover:bg-action-survol',
  secondaire: 'border border-bordure-forte bg-surface text-texte-2 shadow-sm hover:border-texte-3/40 hover:bg-surface-2 hover:text-texte',
  danger: 'bg-danger text-white shadow-sm hover:bg-danger-survol',
  'danger-contour': 'border border-danger-point/50 bg-surface text-danger-texte shadow-sm hover:bg-danger-doux',
  fantome: 'text-texte-2 hover:bg-surface-2 hover:text-texte',
  lien: 'text-lien underline-offset-2 hover:underline',
};

const TAILLES: Record<TailleBouton, string> = {
  sm: 'cible-tactile-sm px-3 py-1 text-sm',
  md: 'cible-tactile px-4 py-2 text-sm',
  lg: 'min-h-12 px-5 py-3 text-base',
};

/** Classes d'un bouton ou d'un lien presente comme un bouton. */
export const classesBouton = (variante: VarianteBouton = 'secondaire', taille: TailleBouton = 'md') =>
  `${BASE} ${VARIANTES[variante]} ${variante === 'lien' ? 'text-sm' : TAILLES[taille]}`;

