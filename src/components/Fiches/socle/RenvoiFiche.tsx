import { Printer, ScanLine } from 'lucide-react';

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
    <div role="note" className="flex flex-wrap items-center gap-2 rounded-lg border border-blue-100 bg-blue-50 p-3 text-sm text-blue-900">
      <span className="mr-1">{texte}</span>
      {impressions.map((l) => (
        <a key={l.vers} href={l.vers} className="flex items-center gap-1 rounded border border-blue-200 bg-white px-2 py-1 text-xs font-semibold text-blue-900 hover:bg-blue-100">
          <Printer className="h-3 w-3" /> {l.libelle}
        </a>
      ))}
      {saisir && (
        <a href={saisir} className="flex items-center gap-1 rounded border border-blue-200 bg-white px-2 py-1 text-xs font-semibold text-blue-900 hover:bg-blue-100">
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
    {retour && <a href={retour.vers} className="text-sm font-semibold text-orange-800 hover:underline">← {retour.libelle}</a>}
    <h1 className="text-2xl font-black text-stone-900">{titre}</h1>
    <MentionFiche texte={texte} imprimer={imprimer} saisir={saisir} />
  </div>
);
