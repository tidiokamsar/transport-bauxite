// Immatriculations lisibles (D-281, contre-revue du 2026-12-07) : la table
// vehicles exige le droit Flotte ; les roles contrats et finance lisent
// l'annuaire engins_contrats_finance (identifiant, immatriculation). Les deux
// sources sont fusionnees : un ecran de voyages garde la colonne engin pour
// ces roles. Erreur remontee seulement si aucune des deux sources ne repond.

export interface Immatriculation { id: string; registration: string }

export const fusionnerImmatriculations = (flotte: Immatriculation[], annuaire: Immatriculation[]): Immatriculation[] => {
  const parId = new Map<string, string>();
  for (const x of annuaire) parId.set(x.id, x.registration);
  for (const x of flotte) parId.set(x.id, x.registration);
  return [...parId].map(([id, registration]) => ({ id, registration }))
    .sort((a, b) => a.registration.localeCompare(b.registration));
};
