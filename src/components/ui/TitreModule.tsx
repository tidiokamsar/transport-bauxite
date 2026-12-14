import type { ReactNode } from 'react';
import { useRoute } from './routeur';
import { iconeDeVue } from '../Layout/menu';
import { useBarreOnglets } from '../Layout/ongletsContexte';

// Titre d'ecran des maquettes du proprietaire (D-286) : icone orange du
// module (celle du menu), au trait, sans pastille ; titre en gras, sous-titre
// gris (image Carburant). Remplace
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
    <div className="flex min-w-0 items-center gap-3.5">
      <span className="hidden h-11 w-11 shrink-0 items-center justify-center text-action sm:flex [&>svg]:h-10 [&>svg]:w-10" aria-hidden="true">
        {icone ?? <Icone strokeWidth={1.6} />}
      </span>
      <div className="min-w-0">
        <Balise className="break-words text-2xl font-extrabold leading-tight tracking-tight text-texte sm:text-[26px]">{titre}</Balise>
        {sousTitre && <div className="text-[15px] leading-snug text-texte-2">{sousTitre}</div>}
      </div>
    </div>
    {barre && <div className="mt-3">{barre}</div>}
    </div>
  );
};
