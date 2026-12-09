import { formatNombre } from '../Dashboard/indicateurs';
import { Donut } from '../Dashboard/Graphiques';
import { Panneau, SansDonnees } from './Panneau';

const COULEURS = ['#087aea', '#139f42', '#f5a409', '#9450da', '#ec680a', '#d33d50', '#66758c'];

export const BarresTableauDeBord = ({ titre, valeurs, unite = '', anneau = false }: {
  titre: string;
  valeurs: readonly { libelle: string; valeur: number }[];
  unite?: string;
  anneau?: boolean;
}) => {
  const maximum = Math.max(1, ...valeurs.map(({ valeur }) => Math.abs(valeur)));
  const segments = valeurs.map((v, i) => ({ ...v, couleur: COULEURS[i % COULEURS.length] }));
  return <Panneau titre={titre}>
    {valeurs.length === 0 ? <SansDonnees message="Données insuffisantes" /> : (
      <div className={anneau ? 'flex flex-wrap items-center gap-4' : undefined}>
      {anneau && <Donut segments={segments} total={valeurs.reduce((s, v) => s + v.valeur, 0)} libelleTotal="Total" />}
      <ul className="min-w-32 flex-1 space-y-3">
        {segments.map(({ libelle, valeur, couleur }) => <li key={libelle}>
          <div className="mb-1 flex justify-between gap-3 text-sm">
            <span>{anneau && <span aria-hidden="true" className="mr-2 inline-block h-2 w-2 rounded-full" style={{ backgroundColor: couleur }} />}{libelle}</span>
            <strong>{formatNombre(valeur, Number.isInteger(valeur) ? 0 : 1)} {unite}</strong>
          </div>
          {!anneau && <div aria-hidden="true" className="h-2 overflow-hidden rounded-full bg-surface-2">
            <div className="h-full rounded-full bg-action" style={{ width: `${Math.abs(valeur) / maximum * 100}%` }} />
          </div>}
        </li>)}
      </ul>
      </div>
    )}
  </Panneau>;
};
