import { aideEcran } from '../../lib/aideEcrans';

// Aide contextuelle sous le titre d'un ecran quotidien (lot S2, D-260
// proposee) : « A quoi sert cet ecran » et « Prochaine etape ». Deux lignes
// au plus, toujours visibles au meme endroit ; ni fenetre, ni bulle qui
// revient. Rien si l'ecran n'a pas d'aide (lib/aideEcrans.ts).

export const AideEcran = ({ vue, className = '' }: { vue: string; className?: string }) => {
  const aide = aideEcran(vue);
  if (!aide) return null;
  return (
    <div data-aide-ecran={vue} className={`max-w-3xl space-y-0.5 text-sm text-texte-2 ${className}`}>
      <p><span className="font-semibold">À quoi sert cet écran :</span> {aide.aQuoiSert}</p>
      {aide.prochaineEtape && <p><span className="font-semibold">Prochaine étape :</span> {aide.prochaineEtape}</p>}
    </div>
  );
};
