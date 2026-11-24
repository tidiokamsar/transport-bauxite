import { useEffect, useState } from 'react';
import { SansDonnees } from '../ui/Panneau';
import { BadgeVerite } from '../ui/Verite';
import { jourFr, lireTonnage, SOURCE_TONNAGE, type LigneTonnage } from '../Pilotage/tonnage';
import { serieJournaliere, type PointTonnage } from './tendance';

// Tendance du tonnage jour par jour (D-223 proposee), en SVG maison : deux
// barres par jour, retenu et provisoire, cote a cote et jamais empilees
// (D-203 : retenu et provisoire ne sont jamais additionnes). Chargee a la
// demande (React.lazy) : la vue par role s'affiche sans attendre ce panneau.

export const TendanceTonnage = ({ debut, fin, site, engin, objectifJour }: {
  debut: string; fin: string; site: string; engin: string;
  /** Objectif moyen par jour (objectifs_production / jours), ligne pointillee ; null = non defini. */
  objectifJour: number | null;
}) => {
  const [lignes, setLignes] = useState<LigneTonnage[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [lu, setLu] = useState<Date | null>(null);

  useEffect(() => {
    let actif = true;
    setLignes(null);
    lireTonnage(debut, fin, site, [engin ? 'camion' : 'total']).then((r) => {
      if (!actif) return;
      setErreur(r.erreur);
      setLignes((r.lignes ?? []).filter((l) => !engin || l.cle === engin));
      setLu(new Date());
    });
    return () => { actif = false; };
  }, [debut, fin, site, engin]);

  if (lignes === null) return <div className="h-48 animate-pulse rounded-xl bg-surface-2" aria-label="Chargement de la tendance" />;
  const serie = serieJournaliere(lignes, debut, fin);
  const vide = serie.every((p) => p.retenu === null && p.provisoire === null);
  return (
    <div>
      {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte">{erreur}</p>}
      {vide ? (
        <SansDonnees message="Aucun tonnage sur la période"
          detail="La tendance apparaît dès qu'un voyage livré porte un poids (ticket CBG, pesée d'arrivée ou relevé KOGON)." />
      ) : <Barres serie={serie} objectifJour={objectifJour} />}
      <p className="mt-2 flex flex-wrap items-center gap-2 text-xs text-texte-3">
        <span className="inline-flex items-center gap-1"><span className="h-2.5 w-2.5 rounded-sm bg-verite-valide-texte" aria-hidden="true" /> <BadgeVerite niveau="valide" libelle="Retenu" /></span>
        <span className="inline-flex items-center gap-1"><span className="h-2.5 w-2.5 rounded-sm bg-verite-provisoire-texte" aria-hidden="true" /> <BadgeVerite niveau="provisoire" /></span>
        {objectifJour !== null && <span>Pointillé : objectif moyen par jour</span>}
        <span>· Période du {jourFr(debut)} au {jourFr(fin)} · Source : {SOURCE_TONNAGE}{lu ? ` · lu à ${lu.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}` : ''}</span>
      </p>
    </div>
  );
};

const Barres = ({ serie, objectifJour }: { serie: PointTonnage[]; objectifJour: number | null }) => {
  const L = 720; const H = 200; const m = { g: 44, d: 8, h: 10, b: 24 };
  const max = Math.max(1, objectifJour ?? 0, ...serie.flatMap((p) => [p.retenu ?? 0, p.provisoire ?? 0]));
  const pas = Math.pow(10, Math.floor(Math.log10(max)));
  const plafond = Math.ceil(max / pas) * pas;
  const hauteur = H - m.h - m.b;
  const col = (L - m.g - m.d) / serie.length;
  const y = (v: number) => m.h + hauteur - (v / plafond) * hauteur;
  const etiquetteTous = Math.max(1, Math.ceil(serie.length / 12));
  return (
    <svg viewBox={`0 0 ${L} ${H}`} className="h-48 w-full" role="img" aria-label="Tonnes retenues et provisoires par jour">
      {[0, 0.5, 1].map((k) => (
        <g key={k}>
          <line x1={m.g} x2={L - m.d} y1={y(plafond * k)} y2={y(plafond * k)} className="stroke-bordure" />
          <text x={m.g - 6} y={y(plafond * k) + 4} textAnchor="end" fontSize="11" className="fill-texte-3">{(plafond * k).toLocaleString('fr-FR')}</text>
        </g>
      ))}
      {serie.map((p, i) => {
        const x = m.g + i * col; const w = Math.max(1, col * 0.36);
        return (
          <g key={p.jour}>
            <title>{`${jourFr(p.jour)} : retenu ${p.retenu ?? 'sans données'} t, provisoire ${p.provisoire ?? 'sans données'} t`}</title>
            {p.retenu !== null && p.retenu > 0 && <rect x={x + col * 0.12} y={y(p.retenu)} width={w} height={y(0) - y(p.retenu)} rx="2" className="fill-verite-valide-texte" />}
            {p.provisoire !== null && p.provisoire > 0 && <rect x={x + col * 0.52} y={y(p.provisoire)} width={w} height={y(0) - y(p.provisoire)} rx="2" className="fill-verite-provisoire-texte" />}
            {i % etiquetteTous === 0 && <text x={x + col / 2} y={H - 6} textAnchor="middle" fontSize="10" className="fill-texte-3">{p.jour.slice(8, 10)}/{p.jour.slice(5, 7)}</text>}
          </g>
        );
      })}
      {objectifJour !== null && <line x1={m.g} x2={L - m.d} y1={y(objectifJour)} y2={y(objectifJour)} strokeDasharray="6 5" strokeWidth="2" className="stroke-texte-2" />}
    </svg>
  );
};

export default TendanceTonnage;
