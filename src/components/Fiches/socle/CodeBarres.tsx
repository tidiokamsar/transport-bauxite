import { barresCode128, encodable } from './code128';

// Code-barres Code 128 en SVG (D-138), noir sur blanc, numero lisible dessous.
export const CodeBarres = ({ valeur, hauteur = 40, module = 1.4 }: { valeur: string; hauteur?: number; module?: number }) => {
  if (!encodable(valeur)) return <span className="font-mono text-sm">{valeur}</span>;
  const { barres, largeur } = barresCode128(valeur);
  return (
    <span className="inline-flex flex-col items-center">
      <svg role="img" aria-label={`Code-barres ${valeur}`} width={largeur * module} height={hauteur}
        viewBox={`0 0 ${largeur} ${hauteur}`} preserveAspectRatio="none" shapeRendering="crispEdges">
        <rect x={0} y={0} width={largeur} height={hauteur} fill="#fff" />
        {barres.map((b, i) => <rect key={i} x={b.x} y={0} width={b.l} height={hauteur} fill="#000" />)}
      </svg>
      <span className="font-mono text-[10px] tracking-widest">{valeur}</span>
    </span>
  );
};
