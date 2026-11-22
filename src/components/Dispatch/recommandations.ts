import type { Recommandation, ResultatRecommandation } from './PanneauRecommandations';

/** Valide la réponse de `recommander_affectations` : une forme inattendue ne fait jamais planter l'écran. */
export const normaliserResultat = (data: unknown): ResultatRecommandation | null => {
  const brut = Array.isArray(data) ? data[0] : data;
  if (!brut || typeof brut !== 'object') return null;
  const o = brut as Record<string, unknown>;
  const liste = <T,>(v: unknown): T[] => (Array.isArray(v) ? (v as T[]) : []);
  return {
    calcule_le: typeof o.calcule_le === 'string' ? o.calcule_le : '',
    journalise: o.journalise === true,
    poids_a_confirmer: o.poids_a_confirmer === true,
    recommandations: liste<Recommandation>(o.recommandations).filter((r) => r && typeof r === 'object' && typeof (r as Recommandation).trip_id === 'string'),
    sans_recommandation: liste(o.sans_recommandation),
    camions_ecartes: liste(o.camions_ecartes),
  };
};

