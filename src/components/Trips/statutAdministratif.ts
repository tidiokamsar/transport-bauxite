import type { TeintePuce } from '../ui/Panneau';

// Statut administratif calcule d'une rotation (lot T3, KD-06), lu dans la vue
// serveur v_rotations_statut, a cote de l'etat physique du voyage. Lecture
// seule : aucun statut ne se modifie a l'ecran.

export const STATUTS_ADMIN = {
  ouverte: { libelle: 'Ouverte', teinte: 'gris' },
  en_cours: { libelle: 'En cours', teinte: 'bleu' },
  interrompue: { libelle: 'Interrompue', teinte: 'rouge' },
  incomplete: { libelle: 'Incomplète', teinte: 'orange' },
  a_controler: { libelle: 'À contrôler', teinte: 'orange' },
  rapprochee: { libelle: 'Rapprochée', teinte: 'violet' },
  validee: { libelle: 'Validée', teinte: 'vert' },
  cloturee: { libelle: 'Clôturée', teinte: 'gris' },
} as const satisfies Record<string, { libelle: string; teinte: TeintePuce }>;

export type StatutAdmin = keyof typeof STATUTS_ADMIN;

export const estStatutAdmin = (s: string | null | undefined): s is StatutAdmin => !!s && s in STATUTS_ADMIN;

export interface StatutRotation {
  trip_id: string;
  statut_administratif: string;
  pieces_manquantes: string[] | null;
  controles_ouverts: string[] | null;
  cloture_possible?: boolean | null;
}

/** Explication courte du statut : pieces manquantes puis controles ouverts. */
export const motifsStatut = (s: StatutRotation | undefined): string =>
  s ? [...(s.pieces_manquantes ?? []), ...(s.controles_ouverts ?? [])].join(' · ') : '';
