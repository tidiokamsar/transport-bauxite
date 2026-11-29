import type { ReactNode } from 'react';
import { ChevronRight } from 'lucide-react';
import type { ElementAriane } from './pages';

// En-tete de page commun (refonte visuelle, D-222 proposee) : fil d'Ariane,
// titre (un seul h1 par page), sous-titre, statut et actions alignees a
// droite, separe du contenu par un filet. Utilise par PageListe,
// PageDetail, PageFormulaire et PageAction ; disponible pour les tableaux de
// bord et les ecrans metier.

export const FilAriane = ({ elements }: { elements: ElementAriane[] }) => (
  <nav aria-label="Fil d'Ariane" className="text-sm text-texte-3">
    <ol className="flex flex-wrap items-center gap-1">
      {elements.map((e, i) => (
        <li key={`${e.libelle}-${i}`} className="flex min-w-0 items-center gap-1">
          {i > 0 && <ChevronRight className="h-3.5 w-3.5 shrink-0 text-bordure-forte" aria-hidden="true" />}
          {e.vers ? <a href={e.vers} className="truncate rounded hover:text-texte hover:underline">{e.libelle}</a>
            : <span aria-current="page" className="truncate font-semibold text-texte-2">{e.libelle}</span>}
        </li>
      ))}
    </ol>
  </nav>
);

export const EnTetePage = ({ titre, sousTitre, aide, ariane, actions, icone, statut, avant, className = '' }: {
  titre: ReactNode;
  sousTitre?: ReactNode;
  /** Aide contextuelle sous le sous-titre (ui/AideEcran, lot S2). */
  aide?: ReactNode;
  /** Fil d'Ariane au-dessus du titre. */
  ariane?: ElementAriane[];
  /** Boutons de la page, deja filtres par les droits. */
  actions?: ReactNode;
  /** Icone du module, dans une pastille. */
  icone?: ReactNode;
  /** Badge de statut a droite du titre. */
  statut?: ReactNode;
  /** Contenu entre le fil d'Ariane et le titre (lien de retour). */
  avant?: ReactNode;
  className?: string;
}) => (
  <header className={`space-y-3 ${className}`}>
    {ariane && ariane.length > 0 && <FilAriane elements={ariane} />}
    {avant}
    <div className="flex flex-wrap items-start justify-between gap-x-6 gap-y-3 border-b border-bordure pb-4">
      <div className="flex min-w-0 items-start gap-3">
        {icone && (
          <span className="mt-0.5 hidden h-10 w-10 shrink-0 items-center justify-center rounded-lg bg-action-doux text-action sm:flex" aria-hidden="true">
            {icone}
          </span>
        )}
        <div className="min-w-0">
          <h1 className="flex flex-wrap items-center gap-x-3 gap-y-1 break-words text-xl font-bold tracking-tight text-texte sm:text-2xl">
            {titre}
            {statut}
          </h1>
          {sousTitre && <div className="mt-1 max-w-3xl text-sm text-texte-3">{sousTitre}</div>}
          {aide && <div className="mt-2">{aide}</div>}
        </div>
      </div>
      {actions && <div className="flex flex-wrap items-center gap-2">{actions}</div>}
    </div>
  </header>
);
