// Citernes mobiles et aires de distribution (D-280). Le serveur
// (stationner_citerne, retirer_citerne_aire) est la seule garde ; ces
// pre-controles reprennent ses bornes pour eviter un aller-retour inutile.

export interface Citerne { id: string; code: string; libelle: string; site_id: string | null; vehicle_id: string | null }
export interface PositionCiterne { id: string; stockage_id: string; aire_id: string; depuis: string; jusqu_a: string | null; note: string | null }
export interface Aire { id: string; site_id: string; code: string; libelle: string; type: string; statut: string; aire_distribution: boolean }

export const positionOuverte = (positions: PositionCiterne[], stockageId: string): PositionCiterne | null =>
  positions.find((p) => p.stockage_id === stockageId && p.jusqu_a === null) ?? null;

const temps = (v: string) => new Date(v).getTime();

export const refusStationnement = (
  s: { stockage_id: string; aire_id: string; depuis: string }, positions: PositionCiterne[], maintenant: Date,
): string | null => {
  if (!s.stockage_id) return 'Choisir la citerne.';
  if (!s.aire_id) return "Choisir l'aire de distribution.";
  const t = temps(s.depuis);
  if (Number.isNaN(t)) return "Heure réelle d'arrivée requise.";
  if (t > maintenant.getTime()) return "L'heure d'arrivée ne peut pas être dans le futur.";
  const o = positionOuverte(positions, s.stockage_id);
  if (o && o.aire_id === s.aire_id) return 'Citerne déjà stationnée dans cette aire.';
  if (positions.some((p) => p.stockage_id === s.stockage_id && (temps(p.depuis) >= t || (p.jusqu_a !== null && temps(p.jusqu_a) > t)))) {
    return "Heure antérieure à un stationnement déjà enregistré : saisir l'heure réelle, après le dernier mouvement.";
  }
  return null;
};

export const refusSortieAire = (
  s: { stockage_id: string; jusqu_a: string }, positions: PositionCiterne[], maintenant: Date,
): string | null => {
  if (!s.stockage_id) return 'Choisir la citerne.';
  const o = positionOuverte(positions, s.stockage_id);
  if (!o) return "Cette citerne n'est stationnée dans aucune aire.";
  const t = temps(s.jusqu_a);
  if (Number.isNaN(t)) return 'Heure réelle de départ requise.';
  if (t > maintenant.getTime()) return "L'heure de départ ne peut pas être dans le futur.";
  if (t <= temps(o.depuis)) return "L'heure de départ doit suivre l'arrivée dans l'aire.";
  return null;
};
