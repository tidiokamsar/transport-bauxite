import { useEffect, useState, type ReactNode } from 'react';
import { ChevronDown } from 'lucide-react';

// Champs avances replies (lot S3, D-262 proposee ; mandat 5.4 : masquer ce
// qui n'est pas necessaire a l'operation). A placer dans une
// SectionFormulaire : le bloc occupe toute la largeur et reprend la grille
// des champs. Repli natif <details> : rien n'est retire du formulaire, une
// valeur deja saisie reste envoyee. `ouvert` deplie le bloc (valeur avancee
// deja renseignee, modification) ; il ne le replie jamais de lui-meme.

export const PlusDOptions = ({ children, nombre, ouvert = false, libelle = 'Plus d\'options' }: {
  children: ReactNode;
  /** Nombre de champs replies, affiche dans le libelle. */
  nombre?: number;
  ouvert?: boolean;
  libelle?: string;
}) => {
  const [deplie, setDeplie] = useState(ouvert);
  useEffect(() => { if (ouvert) setDeplie(true); }, [ouvert]);
  return (
    <details open={deplie} onToggle={(e) => setDeplie((e.currentTarget as HTMLDetailsElement).open)} className="group sm:col-span-2" data-plus-options="">
      <summary className="cible-tactile flex cursor-pointer list-none items-center gap-2 rounded-md text-sm font-semibold text-lien [&::-webkit-details-marker]:hidden">
        <ChevronDown className="h-4 w-4 transition-transform group-open:rotate-180" aria-hidden="true" />
        {libelle}{nombre ? ` (${nombre} champ${nombre > 1 ? 's' : ''} facultatif${nombre > 1 ? 's' : ''})` : ''}
      </summary>
      <div className="mt-3 grid grid-cols-1 gap-4 sm:grid-cols-2">{children}</div>
    </details>
  );
};
