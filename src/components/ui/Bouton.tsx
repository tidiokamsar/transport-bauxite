import type { ButtonHTMLAttributes, ReactNode } from 'react';
import { Loader2 } from 'lucide-react';

// Boutons de la charte (lot T4, doc 18 section 6.1). Un seul bouton
// `principal` par zone, au verbe exact de l'action serveur. Les couleurs
// sont des roles (tokens de src/index.css) : texte blanc sur action #ad4212
// = 5,89:1 (AA), au lieu de 3,14:1 sur l'ancien degrade orange 500.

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

export const Bouton = ({
  variante = 'secondaire', taille = 'md', icone, chargement = false, type = 'button', className = '', disabled, children, ...reste
}: ButtonHTMLAttributes<HTMLButtonElement> & {
  variante?: VarianteBouton;
  taille?: TailleBouton;
  icone?: ReactNode;
  /** Envoi en cours : spinner, libelle conserve, bouton desactive. */
  chargement?: boolean;
}) => (
  <button
    type={type}
    disabled={disabled || chargement}
    aria-busy={chargement || undefined}
    className={`${classesBouton(variante, taille)} ${className}`}
    {...reste}
  >
    {chargement ? <Loader2 className="h-4 w-4 animate-spin" aria-hidden="true" /> : icone}
    {children}
  </button>
);

// Constantes historiques (D-077), conservees pour les ecrans qui les importent
// depuis ui/Fenetre ; elles suivent maintenant les tokens.
export const BOUTON_PRINCIPAL = 'rounded-lg bg-action px-5 py-2 text-sm font-bold text-action-texte shadow-sm hover:bg-action-survol disabled:opacity-60';
export const BOUTON_SECONDAIRE = 'rounded-lg px-4 py-2 text-sm font-medium text-texte-2 hover:bg-surface-2 disabled:opacity-50';
export const BOUTON_DANGER = 'rounded-lg bg-danger px-5 py-2 text-sm font-bold text-white hover:bg-danger-survol disabled:opacity-50';
