import { aideEcran } from '../../lib/aideEcrans';

// Aide contextuelle sous le titre d'un ecran quotidien (lot S2, D-261) :
// « A quoi sert cet ecran » et « Prochaine etape ». Refonte D-286 : les
// maquettes n'ont pas ce bloc sous le titre ; il reste au meme endroit,
// replie derriere un lien discret, sans fenetre ni bulle. Rien si l'ecran
// n'a pas d'aide (lib/aideEcrans.ts).

export const AideEcran = ({ vue, className = '' }: { vue: string; className?: string }) => {
  const aide = aideEcran(vue);
  if (!aide) return null;
  return (
    <details data-aide-ecran={vue} className={`group max-w-3xl text-sm text-texte-2 ${className}`}>
      <summary className="inline-flex cursor-pointer list-none items-center gap-1 text-xs font-semibold text-lien hover:underline [&::-webkit-details-marker]:hidden">
        À quoi sert cet écran ?
      </summary>
      <div className="mt-1 space-y-0.5">
        <p><span className="font-semibold">À quoi sert cet écran :</span> {aide.aQuoiSert}</p>
        {aide.prochaineEtape && <p><span className="font-semibold">Prochaine étape :</span> {aide.prochaineEtape}</p>}
      </div>
    </details>
  );
};
