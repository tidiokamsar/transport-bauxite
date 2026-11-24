// Charge par rotation (D-234) : lecture de v_charge_rotations. L'ecart et le
// taux portent sur le tonnage retenu seul (D-256) ; le provisoire est montre a
// part et jamais additionne. Aucune valeur par defaut : absent = sans donnees.

export const VUE_CHARGE = 'v_charge_rotations';
export const COLONNES_CHARGE = 'trip_id, reference, jour, etat, vehicle_id, immatriculation, vehicle_type, driver_id, departure_site_id, arrival_site_id, '
  + 'retenu_lisible, statut_ligne, source_tonnage, tonnes_retenues, tonnes_provisoires, charge_cible_id, charge_cible_tonnes, charge_cible_depuis, '
  + 'ecart_tonnes, taux_pct, ecart_provisoire_tonnes, taux_provisoire_pct, motif_sans_donnees, maj_le';

export interface ChargeRotation {
  trip_id: string; reference: string; jour: string | null; etat: string; vehicle_id: string | null; immatriculation: string | null;
  vehicle_type: string | null; driver_id: string | null; departure_site_id: string | null; arrival_site_id: string | null;
  retenu_lisible: boolean; statut_ligne: string | null; source_tonnage: string;
  tonnes_retenues: number | null; tonnes_provisoires: number | null;
  charge_cible_id: string | null; charge_cible_tonnes: number | null; charge_cible_depuis: string | null;
  ecart_tonnes: number | null; taux_pct: number | null; ecart_provisoire_tonnes: number | null; taux_provisoire_pct: number | null;
  motif_sans_donnees: string | null; maj_le: string | null;
}

export interface ChargeCible {
  id: string; vehicle_id: string; charge_tonnes: number; applicable_depuis: string; motif: string;
  definie_par: string | null; definie_le: string; annulee_le: string | null; motif_annulation: string | null;
}

const nombre = (v: number, decimales: number) => v.toLocaleString('fr-FR', { minimumFractionDigits: decimales, maximumFractionDigits: decimales });

/** Ecart signe en tonnes (« +1,50 t », « -2,00 t ») ; null = sans donnees. */
export const formatEcart = (v: number | null | undefined): string | null => {
  if (v === null || v === undefined || !Number.isFinite(Number(v))) return null;
  const n = Number(v);
  return `${n > 0 ? '+' : ''}${nombre(n, 2)} t`;
};

/** Taux de charge en pourcentage de la cible ; null = sans donnees. */
export const formatTaux = (v: number | null | undefined): string | null => {
  if (v === null || v === undefined || !Number.isFinite(Number(v))) return null;
  return `${nombre(Number(v), 1)} %`;
};

/** Sens de l'ecart retenu, sans seuil invente : seul le signe compte. */
export const sensEcart = (v: number | null | undefined): 'sous' | 'sur' | 'egal' | null => {
  if (v === null || v === undefined || !Number.isFinite(Number(v))) return null;
  const n = Number(v);
  return n < 0 ? 'sous' : n > 0 ? 'sur' : 'egal';
};

/** Charge cible saisie : nombre strictement positif inferieur a 1000 (regle serveur), virgule acceptee. */
export const lireChargeSaisie = (texte: string): number | null => {
  const n = Number(texte.trim().replace(',', '.'));
  return texte.trim() !== '' && Number.isFinite(n) && n > 0 && n < 1000 ? n : null;
};

/** Motif obligatoire, 5 a 500 caracteres (regle serveur). */
export const motifValide = (m: string) => m.trim().length >= 5 && m.trim().length <= 500;
