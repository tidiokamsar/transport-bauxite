// Declaration terrain par un compte (D-216) : types de la declaration libre,
// controles de saisie et arguments de `declarer_evenement_compte`. Fonctions
// pures testees par vitest ; le serveur reste seul juge (catalogue
// `evenements_types.declaration_libre`, perimetre, droits).

export const FONCTION_DECLARATION = 'declarer_evenement_compte';

export interface TypeDeclarable { code: string; libelle: string; groupe: 'Technique' | 'Sécurité' | 'Exploitation' }

/**
 * Copie des types `declaration_libre` du catalogue (migration
 * 20261228150000), utilisee avant la lecture du catalogue ou hors connexion.
 * Un test vitest verifie qu'elle egale la migration.
 */
export const TYPES_DECLARABLES: readonly TypeDeclarable[] = [
  { code: 'panne', libelle: 'Panne mécanique', groupe: 'Technique' },
  { code: 'probleme_freinage', libelle: 'Problème de freinage', groupe: 'Technique' },
  { code: 'probleme_direction', libelle: 'Problème de direction', groupe: 'Technique' },
  { code: 'probleme_pneumatique', libelle: 'Problème de pneumatique', groupe: 'Technique' },
  { code: 'probleme_electrique', libelle: 'Problème électrique', groupe: 'Technique' },
  { code: 'probleme_moteur', libelle: 'Problème moteur', groupe: 'Technique' },
  { code: 'fuite', libelle: 'Fuite (huile, carburant, liquide)', groupe: 'Technique' },
  { code: 'immobilisation_signalee', libelle: 'Immobilisation signalée', groupe: 'Technique' },
  { code: 'accident', libelle: 'Accident', groupe: 'Sécurité' },
  { code: 'anomalie_securite', libelle: 'Anomalie de sécurité', groupe: 'Sécurité' },
  { code: 'probleme_chargement', libelle: 'Problème de chargement', groupe: 'Exploitation' },
  { code: 'anomalie', libelle: 'Autre anomalie', groupe: 'Exploitation' },
  { code: 'observation', libelle: 'Observation', groupe: 'Exploitation' },
];

/** Types pour lesquels le serveur exige une description. */
export const DESCRIPTION_REQUISE: readonly string[] = ['anomalie', 'observation'];

export const DESCRIPTION_MAX = 2000;

export type SaisieDeclaration = { type: string; vehicle_id: string; survenu_le: string; description: string };

export const erreursDeclaration = (v: SaisieDeclaration, maintenant: number = Date.now()): Record<string, string> => {
  const e: Record<string, string> = {};
  if (!TYPES_DECLARABLES.some((t) => t.code === v.type)) e.type = 'Choisir le type de problème.';
  if (!v.vehicle_id) e.vehicle_id = 'Choisir le camion concerné.';
  const instant = Date.parse(v.survenu_le);
  if (!v.survenu_le || Number.isNaN(instant)) e.survenu_le = 'Indiquer la date et l\'heure du problème.';
  else if (instant > maintenant + 2 * 60_000) e.survenu_le = 'La date et l\'heure ne peuvent pas être dans le futur.';
  const d = v.description.trim();
  if (DESCRIPTION_REQUISE.includes(v.type) && !d) e.description = 'Décrire le problème (obligatoire pour ce type).';
  if (d.length > DESCRIPTION_MAX) e.description = `Description de ${DESCRIPTION_MAX} caractères au plus.`;
  return e;
};

/** Arguments de `declarer_evenement_compte` ; `clientId` fixe par formulaire (idempotence). */
export const argsDeclaration = (v: SaisieDeclaration, clientId: string): Record<string, unknown> => ({
  p_client_id: clientId,
  p_type: v.type,
  p_vehicle_id: v.vehicle_id,
  p_capture_le: new Date(v.survenu_le).toISOString(),
  p_description: v.description.trim() || null,
});

/** Valeur d'un champ datetime-local pour l'instant donne, a l'heure locale. */
export const heureLocale = (ms: number): string => {
  const d = new Date(ms);
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};
