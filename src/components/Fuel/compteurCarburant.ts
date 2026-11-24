// Carburant par QR camion (D-233) : regles pures de la distribution au
// pompiste. Le camion scanne est place sur une ligne de la fiche FC ; le
// compteur de l'engin (km, ou heures pour une chargeuse ou une pelle) est
// exige a chaque nouvelle distribution (meme regle que la garde serveur
// fiches_carburant_lignes_garde_compteur) ; un compteur inferieur au dernier
// releve est signale, jamais refuse ni corrige. Aucune valeur n'est deduite.

export type UniteCompteur = 'km' | 'heures';

/** Unite du compteur d'un engin : heures pour une chargeuse ou une pelle, km sinon (y compris engin inconnu). */
export const uniteCompteur = (vehicleType: string | null | undefined): UniteCompteur =>
  vehicleType === 'loader' || vehicleType === 'excavator' ? 'heures' : 'km';

export const LIBELLE_UNITE: Record<UniteCompteur, string> = { km: 'compteur kilométrique (km)', heures: 'horamètre (heures)' };

type Ligne = Record<string, string>;

/**
 * Place l'engin scanne sur la premiere ligne sans engin ni litres ; sinon
 * ajoute une ligne. Renvoie les lignes et l'indice de la ligne choisie.
 */
export const placerEngin = (lignes: readonly Ligne[], engin: { id: string; registration: string }): { lignes: Ligne[]; index: number } => {
  const vide = (l: Ligne) => !(l.engin ?? '').trim() && !(l.litres ?? '').trim();
  const i = lignes.findIndex(vide);
  if (i >= 0) {
    return { lignes: lignes.map((l, k) => (k === i ? { ...l, engin: engin.registration, vehicle_id: engin.id } : { ...l })), index: i };
  }
  const rang = lignes.reduce((m, l) => Math.max(m, Number(l.rang) || 0), 0) + 1;
  return { lignes: [...lignes.map((l) => ({ ...l })), { rang: String(rang), trip_id: '', engin: engin.registration, vehicle_id: engin.id }], index: lignes.length };
};

const nombre = (t: string | undefined): number | null => {
  const s = (t ?? '').trim().replace(',', '.');
  if (!s) return null;
  return /^\d+(\.\d+)?$/.test(s) ? Number(s) : Number.NaN;
};

export type EtatCompteur = 'absent' | 'illisible' | 'recul' | 'ok';

/** Etat du compteur saisi face au dernier releve connu (null : aucun releve). */
export const etatCompteur = (saisi: string | undefined, precedent: number | null): EtatCompteur => {
  const n = nombre(saisi);
  if (n === null) return 'absent';
  if (Number.isNaN(n)) return 'illisible';
  return precedent !== null && n < precedent ? 'recul' : 'ok';
};

/**
 * Rangs des NOUVELLES distributions remplies (engin ou litres) sans compteur
 * lisible ; les lignes deja enregistrees (`dejaSaisis`) ne sont pas exigees
 * (saisies avant D-233, corrigees sans compteur).
 */
export const rangsSansCompteur = (lignes: readonly Ligne[], dejaSaisis: readonly number[]): number[] =>
  lignes
    .filter((l) => ((l.engin ?? '').trim() || (l.litres ?? '').trim()) && !dejaSaisis.includes(Number(l.rang)))
    .filter((l) => {
      const e = etatCompteur(l.compteur, null);
      return e === 'absent' || e === 'illisible';
    })
    .map((l) => Number(l.rang));

/** Message de refus cote ecran (le serveur refuse de meme, ligne par ligne). */
export const messageCompteurManquant = (rangs: readonly number[]) =>
  `Compteur de l'engin requis à chaque distribution (km, ou heures pour une chargeuse ou une pelle), lu au tableau de bord, jamais estimé : ${rangs.length > 1 ? 'lignes' : 'ligne'} ${rangs.join(', ')}.`;
