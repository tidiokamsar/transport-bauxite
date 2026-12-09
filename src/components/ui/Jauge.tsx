// Jauge en demi-cercle (maquettes D-286 : « Performance carburant »,
// « Performance des rotations »). `pct` remplit l'arc (0 a 100) ; null =
// arc vide, la valeur affichee reste celle passee dans `texte`.

export const Jauge = ({ pct, texte, legende, couleur = '#16a34a' }: { pct: number | null; texte: string; legende: string; couleur?: string }) => {
  const r = 42;
  const longueur = Math.PI * r;
  const p = pct === null ? 0 : Math.max(0, Math.min(100, pct));
  return (
    <figure className="flex w-32 flex-col items-center text-center">
      <svg viewBox="0 0 100 58" className="h-16 w-28" aria-hidden="true">
        <path d="M 8 52 A 42 42 0 0 1 92 52" fill="none" stroke="rgb(var(--surface-2, 241 245 249))" strokeWidth="9" strokeLinecap="round" style={{ stroke: '#e8edf2' }} />
        {pct !== null && p > 0 && (
          <path d="M 8 52 A 42 42 0 0 1 92 52" fill="none" stroke={couleur} strokeWidth="9" strokeLinecap="round"
            strokeDasharray={`${(p / 100) * longueur} ${longueur}`} />
        )}
      </svg>
      <span className="-mt-7 text-xl font-black tabular-nums text-texte">{texte}</span>
      <figcaption className="mt-1 text-xs leading-tight text-texte-2">{legende}</figcaption>
    </figure>
  );
};
