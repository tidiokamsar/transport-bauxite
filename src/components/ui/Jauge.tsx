// Jauge en demi-cercle (maquettes D-286 : « Performance carburant »,
// « Performance des rotations »). `pct` remplit l'arc (0 a 100) ; null =
// arc vide, la valeur affichee reste celle passee dans `texte`.

export const Jauge = ({ pct, texte, legende, couleur = '#16a34a' }: { pct: number | null; texte: string; legende: string; couleur?: string }) => {
  const r = 42;
  const longueur = Math.PI * r;
  const p = pct === null ? 0 : Math.max(0, Math.min(100, pct));
  return (
    <figure className="flex w-[132px] flex-col items-center text-center">
      <svg viewBox="0 0 100 58" className="h-[70px] w-[122px]" aria-hidden="true">
        <path d="M 8 52 A 42 42 0 0 1 92 52" fill="none" strokeWidth="10" strokeLinecap="round" className="stroke-[#e6ebf2] dark:stroke-surface-2" />
        {pct !== null && p > 0 && (
          <path d="M 8 52 A 42 42 0 0 1 92 52" fill="none" stroke={couleur} strokeWidth="10" strokeLinecap="round"
            strokeDasharray={`${(p / 100) * longueur} ${longueur}`} />
        )}
      </svg>
      <span className="-mt-9 text-[24px] font-extrabold leading-tight tabular-nums text-texte">{texte}</span>
      <figcaption className="mt-1.5 text-[15px] leading-tight text-texte">{legende}</figcaption>
    </figure>
  );
};
