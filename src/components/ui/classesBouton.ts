// Classes des boutons de la charte (lot T4, doc 18 section 6.1), hors du
// fichier composant (rafraichissement rapide de Vite).

export type VarianteBouton = 'principal' | 'secondaire' | 'danger' | 'fantome' | 'lien';
export type TailleBouton = 'sm' | 'md' | 'lg';

const BASE = 'inline-flex items-center justify-center gap-2 rounded-lg font-semibold transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus focus-visible:ring-offset-2 disabled:cursor-not-allowed disabled:opacity-60';

const VARIANTES: Record<VarianteBouton, string> = {
  principal: 'bg-action font-bold text-action-texte shadow-sm hover:bg-action-survol',
  secondaire: 'border border-bordure-forte bg-surface text-texte-2 hover:bg-surface-2',
  danger: 'bg-danger font-bold text-white hover:bg-danger-survol',
  fantome: 'text-texte-2 hover:bg-surface-2',
  lien: 'text-lien underline-offset-2 hover:underline',
};

const TAILLES: Record<TailleBouton, string> = {
  sm: 'min-h-8 px-3 py-1 text-sm',
  md: 'min-h-10 px-4 py-2 text-sm',
  lg: 'min-h-12 px-5 py-3 text-base',
};

/** Classes d'un bouton ou d'un lien presente comme un bouton. */
export const classesBouton = (variante: VarianteBouton = 'secondaire', taille: TailleBouton = 'md') =>
  `${BASE} ${VARIANTES[variante]} ${variante === 'lien' ? 'text-sm' : TAILLES[taille]}`;

