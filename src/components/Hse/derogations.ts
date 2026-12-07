import type { TeintePuce } from '../ui/Panneau';

// Regles d'affichage et pre-controle des derogations HSE de distribution
// (D-280). Le serveur (accorder_derogation_distribution_hse) reste la seule
// garde : ce pre-controle evite seulement un aller-retour inutile.

export interface Derogation {
  id: string; vehicle_id: string; debut: string; fin: string; motif: string;
  accordee_par: string; accordee_le: string;
  annulee_le: string | null; annulee_par: string | null; motif_annulation: string | null;
}

export type EtatDerogation = 'a_venir' | 'active' | 'terminee' | 'annulee';

export const LIBELLES_ETAT_DEROGATION: Record<EtatDerogation, { texte: string; teinte: TeintePuce }> = {
  a_venir: { texte: 'À venir', teinte: 'bleu' },
  active: { texte: 'Active', teinte: 'orange' },
  terminee: { texte: 'Terminée', teinte: 'gris' },
  annulee: { texte: 'Annulée', teinte: 'rouge' },
};

export const etatDerogation = (d: Pick<Derogation, 'debut' | 'fin' | 'annulee_le'>, maintenant: Date): EtatDerogation => {
  if (d.annulee_le) return 'annulee';
  const t = maintenant.getTime();
  if (t < new Date(d.debut).getTime()) return 'a_venir';
  if (t >= new Date(d.fin).getTime()) return 'terminee';
  return 'active';
};

const HEURE = 3600000;

/** Raison du refus previsible, ou null. Memes bornes que le serveur. */
export const refusDerogation = (s: { vehicle_id: string; motif: string; debut: string; fin: string }, maintenant: Date): string | null => {
  if (!s.vehicle_id) return 'Choisir le camion.';
  if (s.motif.trim().length < 3) return 'Motif requis (3 caractères au moins).';
  const debut = new Date(s.debut).getTime();
  const fin = new Date(s.fin).getTime();
  if (Number.isNaN(debut) || Number.isNaN(fin)) return 'Début et fin requis.';
  if (fin <= debut) return 'La fin doit suivre le début.';
  if (fin - debut > 12 * HEURE) return 'Fenêtre de 12 heures au plus.';
  if (debut < maintenant.getTime() - 24 * HEURE) return 'Début au plus 24 heures dans le passé.';
  return null;
};
