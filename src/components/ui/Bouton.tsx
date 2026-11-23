import type { ButtonHTMLAttributes, ReactNode } from 'react';
import { Loader2 } from 'lucide-react';
import { classesBouton, type TailleBouton, type VarianteBouton } from './classesBouton';

// Boutons de la charte (lot T4, doc 18 section 6.1). Un seul bouton
// `principal` par zone, au verbe exact de l'action serveur. Les couleurs
// sont des roles (tokens de src/index.css) : texte blanc sur action #ad4212
// = 5,89:1 (AA), au lieu de 3,14:1 sur l'ancien degrade orange 500.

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
