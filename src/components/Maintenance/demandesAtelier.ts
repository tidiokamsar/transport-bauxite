// Demandes d'intervention interne a l'atelier KOGON (lot M7, D-240) : regles
// pures de l'ecran (libelles, controles de saisie, arguments), sans React.
// Testees par vitest. Le serveur (creer_demande_atelier) reste juge.

export const VUE_DEMANDES_ATELIER = 'demandes-atelier';
export const FONCTION_DEMANDE_ATELIER = 'creer_demande_atelier';

/** Copie des listes fermees de la migration 20270113090000 (verifiee par vitest). */
export const CATEGORIES_DEMANDE: readonly [string, string][] = [
  ['moteur', 'Moteur'], ['freinage', 'Freinage'], ['direction', 'Direction'], ['pneumatique', 'Pneumatique'],
  ['electrique', 'Électrique'], ['hydraulique', 'Hydraulique'], ['carrosserie', 'Carrosserie'], ['eclairage', 'Éclairage'],
  ['fuite', 'Fuite'], ['autre', 'Autre'],
];
export const GRAVITES_DEMANDE: readonly [string, string][] = [
  ['faible', 'Faible'], ['moyenne', 'Moyenne'], ['elevee', 'Élevée'], ['critique', 'Critique'],
];

export const STATUTS_DEMANDE = {
  nouvelle: { libelle: 'Nouvelle', teinte: 'orange' },
  prise_en_charge: { libelle: 'Prise en charge', teinte: 'bleu' },
  transformee: { libelle: 'Ordre de travail créé', teinte: 'vert' },
  rejetee: { libelle: 'Rejetée', teinte: 'gris' },
  orientee_loueur: { libelle: 'Orientée vers Neemba', teinte: 'violet' },
} as const;
export type StatutDemande = keyof typeof STATUTS_DEMANDE;

export const demandeOuverte = (statut: string) => statut === 'nouvelle' || statut === 'prise_en_charge';

export type SaisieDemande = {
  vehicle_id: string; categorie: string; gravite: string; description: string; constate_le: string; immobilisant: boolean;
};

export interface Position { latitude: number; longitude: number; precision_m: number | null; capture_le: string }

export const DESCRIPTION_MIN = 5;
export const DESCRIPTION_MAX = 2000;

export const erreursDemande = (v: SaisieDemande, maintenant: number = Date.now()): Record<string, string> => {
  const e: Record<string, string> = {};
  if (!v.vehicle_id) e.vehicle_id = 'Choisir le camion concerné.';
  if (!CATEGORIES_DEMANDE.some(([c]) => c === v.categorie)) e.categorie = 'Choisir la catégorie de la panne.';
  if (!GRAVITES_DEMANDE.some(([g]) => g === v.gravite)) e.gravite = 'Choisir la gravité.';
  const d = v.description.trim().length;
  if (d < DESCRIPTION_MIN || d > DESCRIPTION_MAX) e.description = `Description de ${DESCRIPTION_MIN} à ${DESCRIPTION_MAX} caractères.`;
  const t = Date.parse(v.constate_le);
  if (!v.constate_le || Number.isNaN(t)) e.constate_le = 'Indiquer la date et l\'heure du constat.';
  else if (t > maintenant + 5 * 60_000) e.constate_le = 'Le constat ne peut pas être dans le futur.';
  return e;
};

/** Arguments de creer_demande_atelier ; `clientId` fixe par formulaire (idempotence, file hors ligne). */
export const argsDemande = (v: SaisieDemande, clientId: string, position: Position | null, evenementId: string | null): Record<string, unknown> => ({
  p_client_id: clientId,
  p_vehicle_id: v.vehicle_id,
  p_categorie: v.categorie,
  p_gravite: v.gravite,
  p_description: v.description.trim(),
  p_constate_le: new Date(v.constate_le).toISOString(),
  p_immobilisant: v.immobilisant,
  p_latitude: position?.latitude ?? null,
  p_longitude: position?.longitude ?? null,
  p_precision_m: position?.precision_m ?? null,
  p_position_capture_le: position?.capture_le ?? null,
  p_evenement_id: evenementId,
});
