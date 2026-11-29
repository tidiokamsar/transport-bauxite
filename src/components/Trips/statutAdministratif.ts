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

/** Contexte d'un voyage pour construire le lien de l'action a faire. */
export interface ContexteAction {
  tripId: string;
  vehiculeId?: string | null;
  ficheId?: string | null;
}

/**
 * Page ou se fait l'action qui leve une piece manquante ou un controle ouvert
 * (memes pages que la file serveur `mes_validations`, D-196 (3)). Forme `#/`
 * convertie par le routeur ; `null` si aucune page n'est connue.
 */
export const actionDePiece = (piece: string, c: ContexteAction): { libelle: string; lien: string } | null => {
  const fiche = c.ficheId ? `#/fiches/${c.ficheId}` : '#/mes-validations';
  switch (piece) {
    case 'FR non validée': return { libelle: c.ficheId ? 'Ouvrir la fiche de rotation (FR)' : 'Voir les fiches à valider', lien: fiche };
    case 'FR saisie à valider': return { libelle: 'Contrôler la fiche de rotation (FR)', lien: fiche };
    case 'Ticket CBG absent': return { libelle: 'Saisir le ticket (pesée CBG)', lien: '#/tickets-cbg' };
    case 'Distance non validée': return { libelle: 'Valider la distance', lien: '#/kilometrage' };
    case 'Tare non figée': return c.vehiculeId
      ? { libelle: 'Tare de l\'engin', lien: `#/vehicles/${c.vehiculeId}?onglet=tare` } : null;
    case 'Écart de rotation (FER) à traiter': return { libelle: 'Voir le dossier', lien: `#/trips/${c.tripId}?onglet=dossier` };
    case 'Anomalie de pesée ouverte': return { libelle: 'Anomalies de pesée', lien: '#/tickets-cbg/anomalies' };
    case 'Voyage en litige': return { libelle: 'Réconciliation', lien: '#/reconciliation' };
    default: return null;
  }
};
