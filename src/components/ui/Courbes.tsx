import { formatNombre } from '../Dashboard/indicateurs';

// Courbes des maquettes (D-286) en SVG maison, sans bibliotheque : une ou
// plusieurs series sur les memes abscisses, points marques, aire sous la
// derniere serie. Une valeur null n'est pas tracee (jamais remplacee par 0) :
// la ligne s'interrompt. Aucun calcul de donnee ici.

export interface SerieCourbe {
  nom: string;
  /** Couleur CSS du trait (presentation). */
  couleur: string;
  valeurs: (number | null)[];
}

export const Courbes = ({ abscisses, series, unite = '', hauteur = 220, titreAccessible }: {
  abscisses: string[];
  series: SerieCourbe[];
  unite?: string;
  hauteur?: number;
  titreAccessible: string;
}) => {
  const L = 720; const H = hauteur; const m = { g: 52, d: 12, h: 12, b: 28 };
  const tout = series.flatMap((s) => s.valeurs.filter((v): v is number => v !== null));
  const max = Math.max(1, ...tout);
  const min = Math.min(0, ...tout);
  const pas = Math.pow(10, Math.floor(Math.log10(max - min || 1)));
  const plafond = Math.ceil(max / pas) * pas;
  const plancher = Math.floor(min / pas) * pas;
  const hauteurUtile = H - m.h - m.b;
  const n = Math.max(1, abscisses.length);
  const x = (i: number) => m.g + (n === 1 ? (L - m.g - m.d) / 2 : (i * (L - m.g - m.d)) / (n - 1));
  const y = (v: number) => m.h + hauteurUtile - ((v - plancher) / (plafond - plancher || 1)) * hauteurUtile;
  const etiquetteTous = Math.max(1, Math.ceil(n / 10));
  const segments = (vals: (number | null)[]) => {
    const parts: { i: number; v: number }[][] = [];
    let courant: { i: number; v: number }[] = [];
    vals.forEach((v, i) => {
      if (v === null) { if (courant.length) parts.push(courant); courant = []; } else courant.push({ i, v });
    });
    if (courant.length) parts.push(courant);
    return parts;
  };
  return (
    <div>
      <ul className="mb-2 flex flex-wrap justify-end gap-x-4 gap-y-1 text-xs text-texte-2">
        {series.map((s) => (
          <li key={s.nom} className="inline-flex items-center gap-1.5">
            <span className="h-2.5 w-2.5 rounded-full" style={{ backgroundColor: s.couleur }} aria-hidden="true" />{s.nom}
          </li>
        ))}
      </ul>
      <svg viewBox={`0 0 ${L} ${H}`} className="w-full" style={{ height: H }} role="img" aria-label={titreAccessible}>
        {[0, 0.25, 0.5, 0.75, 1].map((k) => {
          const v = plancher + (plafond - plancher) * k;
          return (
            <g key={k}>
              <line x1={m.g} x2={L - m.d} y1={y(v)} y2={y(v)} className="stroke-bordure" strokeDasharray={k === 0 ? undefined : '3 4'} />
              <text x={m.g - 8} y={y(v) + 4} textAnchor="end" fontSize="11" className="fill-texte-3">{formatNombre(v)}</text>
            </g>
          );
        })}
        {abscisses.map((a, i) => (i % etiquetteTous === 0 ? (
          <text key={a + i} x={x(i)} y={H - 8} textAnchor="middle" fontSize="11" className="fill-texte-3">{a}</text>
        ) : null))}
        {series.map((s, k) => {
          const parts = segments(s.valeurs);
          const derniere = k === series.length - 1;
          return (
            <g key={s.nom}>
              {derniere && parts.map((p) => (
                <path key={`a${p[0].i}`} d={`M${x(p[0].i)},${y(plancher)} ${p.map((q) => `L${x(q.i)},${y(q.v)}`).join(' ')} L${x(p[p.length - 1].i)},${y(plancher)} Z`}
                  fill={s.couleur} opacity="0.12" />
              ))}
              {parts.map((p) => (
                <polyline key={`l${p[0].i}`} points={p.map((q) => `${x(q.i)},${y(q.v)}`).join(' ')} fill="none" stroke={s.couleur} strokeWidth="2.5" strokeLinejoin="round" />
              ))}
              {s.valeurs.map((v, i) => (v === null ? null : (
                <circle key={i} cx={x(i)} cy={y(v)} r="4" fill="white" stroke={s.couleur} strokeWidth="2">
                  <title>{`${abscisses[i]} : ${s.nom} ${formatNombre(v)} ${unite}`}</title>
                </circle>
              )))}
            </g>
          );
        })}
      </svg>
    </div>
  );
};
