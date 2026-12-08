// Fonctions pures de lecture du tonnage (testees dans tonnage.test.ts).
// Tonnage d'un voyage lu a la source unique (D-192) : v_tonnage_voyages.
// Retenu = ligne de reconciliation facturable ; provisoire = releve CBG
// rapproche, ticket CBG, pesee d'arrivee ou releve KOGON declare. Aucun calcul
// de repli dans le navigateur : un voyage sans poids reste sans poids.

export interface LigneTonnageVue {
  trip_id: string;
  tonnes_retenues: number | null;
  tonnes_provisoires: number | null;
  source_tonnage: string | null;
  statut_ligne?: string | null;
}

export interface TonnageVoyage {
  valeur: number | null;
  niveau: 'retenu' | 'provisoire' | 'exclu' | 'sans_poids';
  source: string;
}

/** Nombre fini lu dans la vue ; absent, vide ou illisible = null (jamais NaN a l'ecran). */
const fini = (v: unknown): number | null => (v === null || v === undefined || v === '' || !Number.isFinite(Number(v)) ? null : Number(v));

export const tonnageDepuisVue = (l: LigneTonnageVue): TonnageVoyage => {
  const retenu = fini(l.tonnes_retenues);
  const provisoire = fini(l.tonnes_provisoires);
  if (retenu !== null) return { valeur: retenu, niveau: 'retenu', source: l.source_tonnage ?? '' };
  if (l.statut_ligne === 'exclue') return { valeur: null, niveau: 'exclu', source: l.source_tonnage ?? '' };
  if (provisoire !== null) return { valeur: provisoire, niveau: 'provisoire', source: l.source_tonnage ?? '' };
  return { valeur: null, niveau: 'sans_poids', source: l.source_tonnage ?? 'sans poids' };
};
