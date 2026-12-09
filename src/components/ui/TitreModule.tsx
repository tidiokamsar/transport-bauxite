import type { ReactNode } from 'react';
import { useRoute } from './routeur';
import { iconeDeVue } from '../Layout/menu';
import { useBarreOnglets } from '../Layout/ongletsContexte';

// Titre d'ecran des maquettes du proprietaire (D-286) : pastille orange avec
// l'icone du module (celle du menu), titre en gras, sous-titre gris. Remplace
// les titres ecrits a la main des ecrans ; la balise (h1 ou h2) est gardee
// pour ne pas changer la structure des titres de la page.

export const TitreModule = ({ titre, sousTitre, balise = 'h2', icone, className = '' }: {
  titre: ReactNode;
  sousTitre?: ReactNode;
  balise?: 'h1' | 'h2';
  /** Icone propre ; par defaut, celle de l'ecran au menu. */
  icone?: ReactNode;
  className?: string;
}) => {
  const Icone = iconeDeVue(useRoute().vue);
  const Balise = balise;
  const barre = useBarreOnglets();
  return (
    <div className={`min-w-0 ${className}`}>
    <div className="flex min-w-0 items-center gap-4">
      <span className="hidden h-14 w-14 shrink-0 items-center justify-center rounded-2xl bg-action-doux text-action shadow-sm ring-1 ring-action/15 sm:flex [&>svg]:h-7 [&>svg]:w-7" aria-hidden="true">
        {icone ?? <Icone className="h-7 w-7" strokeWidth={2} />}
      </span>
      <div className="min-w-0">
        <Balise className="break-words text-2xl font-extrabold tracking-tight text-texte sm:text-[1.7rem]">{titre}</Balise>
        {sousTitre && <div className="mt-0.5 text-sm text-texte-3">{sousTitre}</div>}
      </div>
    </div>
    {barre && <div className="mt-4">{barre}</div>}
    </div>
  );
};
