// Messages courts du chauffeur vers le bureau (D-234) : evenements
// `message_chauffeur` lus dans v_evenements_operationnels (droits et perimetre
// du lecteur) ; catalogue messages_courts_chauffeur parametre par
// l'administrateur (definir_message_court).

export const TYPE_MESSAGE = 'message_chauffeur';
export const COLONNES_MESSAGES = 'id, vehicle_id, immatriculation, driver_id, chauffeur_nom, trip_id, trip_reference, site_id, site_nom, donnees, capture_le, recu_le';

export interface MessageChauffeur {
  id: string; vehicle_id: string | null; immatriculation: string | null; driver_id: string | null; chauffeur_nom: string | null;
  trip_id: string | null; trip_reference: string | null; site_id: string | null; site_nom: string | null;
  donnees: { code?: string; libelle?: string; incoherences?: string[] } | null; capture_le: string | null; recu_le: string;
}

export interface MessageCourt { code: string; libelle: string; ordre: number; actif: boolean; modifie_le: string | null }

/** Code du catalogue : minuscules, chiffres et _ (2 a 40 caracteres), comme le serveur. */
export const messageCodeValide = (code: string) => /^[a-z][a-z0-9_]{1,39}$/.test(code.trim());

/** Libelle fige dans l'evenement au moment de l'envoi, sinon le code. */
export const libelleMessage = (d: { code?: string; libelle?: string } | null | undefined) =>
  d?.libelle || d?.code || 'Message sans libellé';
