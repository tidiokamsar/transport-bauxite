import { Printer, ScanLine } from 'lucide-react';
import { TitreModule } from '../../ui/TitreModule';

// Saisie par fiche seulement (D-180) : les operations couvertes par une
// fiche ne se saisissent plus directement dans les ecrans. Cette mention dit
// ou se fait desormais la saisie, avec les deux gestes « Imprimer » et
// « Saisir une fiche » du module. Les fonctions serveur restent : la fiche
// les appelle a sa validation par une autre personne.

export interface LienRenvoi { libelle: string; vers: string }

/** Phrase courte et liens « Imprimer » / « Saisir une fiche » du module. */
export const MentionFiche = ({ texte, imprimer, saisir }: { texte: string; imprimer?: LienRenvoi | LienRenvoi[]; saisir?: string }) => {
  const impressions = imprimer ? (Array.isArray(imprimer) ? imprimer : [imprimer]) : [];
  return (
    <div role="note" className="flex flex-wrap items-center gap-2 rounded-lg border border-info-point/20 bg-info-doux p-3 text-sm text-info-texte">
      <span className="mr-1">{texte}</span>
      {impressions.map((l) => (
        <a key={l.vers} href={l.vers} className="flex items-center gap-1 rounded border border-info-point/30 bg-surface px-2 py-1 text-xs font-semibold text-info-texte hover:bg-info-doux">
          <Printer className="h-3 w-3" /> {l.libelle}
        </a>
      ))}
      {saisir && (
        <a href={saisir} className="flex items-center gap-1 rounded border border-info-point/30 bg-surface px-2 py-1 text-xs font-semibold text-info-texte hover:bg-info-doux">
          <ScanLine className="h-3 w-3" /> Saisir une fiche
        </a>
      )}
    </div>
  );
};

/** Page affichee a l'ancienne adresse d'une saisie directe retiree. */
export const RenvoiFiche = ({ titre, texte, imprimer, saisir, retour }: {
  titre: string; texte: string; imprimer?: LienRenvoi | LienRenvoi[]; saisir?: string; retour?: LienRenvoi;
}) => (
  <div className="space-y-4">
    {retour && <a href={retour.vers} className="text-sm font-semibold text-action-doux-texte hover:underline">← {retour.libelle}</a>}
    <TitreModule balise="h1" titre={<>{titre}</>} />
    <MentionFiche texte={texte} imprimer={imprimer} saisir={saisir} />
  </div>
);
