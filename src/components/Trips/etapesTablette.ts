// Etapes de rotation declarees par la tablette du camion (D-213). Lecture de
// v_etapes_voyage_a_confirmer ; la decision passe par confirmer_etape_voyage ou
// rejeter_etape_voyage (serveur seul juge). Ici : libelles et ecarts a signaler,
// sans aucune valeur calculee qui serait presentee comme mesuree.
import { ETATS, estEtat } from './cycle';

export interface EtapeDeclaree {
  id: string;
  trip_id: string;
  trip_reference: string | null;
  etat_voyage: string | null;
  etape: string;
  etat_depuis: string | null;
  confirmable: boolean;
  precedentes_en_attente: number;
  vehicle_id: string | null;
  immatriculation: string | null;
  driver_id: string | null;
  chauffeur_nom: string | null;
  chauffeur_voyage_id: string | null;
  capture_le: string;
  recu_le: string;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  position_capture_le: string | null;
  position_fournie: boolean;
  description: string | null;
  incoherences: string[] | null;
  appareil_identifiant: string | null;
  site_nom: string | null;
}

export const VUE_ETAPES_DECLAREES = 'v_etapes_voyage_a_confirmer';
export const COLONNES_ETAPES_DECLAREES = 'id, trip_id, trip_reference, etat_voyage, etape, etat_depuis, confirmable, precedentes_en_attente, '
  + 'vehicle_id, immatriculation, driver_id, chauffeur_nom, chauffeur_voyage_id, capture_le, recu_le, latitude, longitude, precision_m, '
  + 'position_capture_le, position_fournie, description, incoherences, appareil_identifiant, site_nom';

/** Delai au-dela duquel une reception tardive est signalee (envoi hors ligne). */
export const DELAI_RECEPTION_SIGNALE_MIN = 30;
/** Precision au-dela de laquelle la position est signalee imprecise. */
export const PRECISION_SIGNALEE_M = 100;

export const libelleEtat = (e: string | null | undefined): string => (estEtat(e) ? ETATS[e].libelle : e ?? 'inconnu');

/** Libelle de l'etape declaree, tel que le chauffeur l'a annoncee. */
export const libelleEtapeDeclaree = (e: string): string => (estEtat(e) ? ETATS[e].action : e);

const INCOHERENCES: Record<string, string> = {
  chauffeur_different_du_service: 'Chauffeur annoncé par la tablette différent du service ouvert',
};

/** Minutes entieres entre la capture et la reception ; null si une date est illisible. */
export const delaiReceptionMinutes = (captureLe: string, recuLe: string): number | null => {
  const c = Date.parse(captureLe);
  const r = Date.parse(recuLe);
  if (Number.isNaN(c) || Number.isNaN(r)) return null;
  return Math.floor((r - c) / 60_000);
};

/** Ecarts a montrer au pointeur avant sa decision (le systeme signale, l'humain decide). */
export const ecartsEtape = (l: EtapeDeclaree): string[] => {
  const ecarts: string[] = [];
  if (!l.confirmable) {
    ecarts.push(l.precedentes_en_attente > 0
      ? `Confirmer ou rejeter d'abord ${l.precedentes_en_attente} étape(s) précédente(s)`
      : `Voyage à l'état « ${libelleEtat(l.etat_voyage)} » : cette étape ne peut pas être confirmée`);
  }
  (l.incoherences ?? []).forEach((c) => ecarts.push(INCOHERENCES[c] ?? c));
  if (l.chauffeur_voyage_id && l.driver_id && l.chauffeur_voyage_id !== l.driver_id) {
    ecarts.push('Chauffeur du service différent de celui du voyage');
  }
  const delai = delaiReceptionMinutes(l.capture_le, l.recu_le);
  if (delai !== null && delai >= DELAI_RECEPTION_SIGNALE_MIN) {
    ecarts.push(`Reçue ${delai} min après la déclaration (envoi hors ligne)`);
  }
  if (!l.position_fournie) ecarts.push('Sans position de la tablette');
  else if (l.precision_m !== null && l.precision_m > PRECISION_SIGNALEE_M) ecarts.push(`Position imprécise (± ${Math.round(l.precision_m)} m)`);
  return ecarts;
};

/** Texte de la position : coordonnees si lisibles (D-151), sinon mention sans valeur. */
export const textePosition = (l: EtapeDeclaree): string => {
  if (!l.position_fournie) return 'Aucune';
  if (l.latitude === null || l.longitude === null) return 'Fournie (non visible avec vos droits)';
  const p = l.precision_m !== null ? ` ± ${Math.round(l.precision_m)} m` : '';
  return `${l.latitude.toFixed(5)}, ${l.longitude.toFixed(5)}${p}`;
};

/** Motif de rejet accepte par le serveur (5 a 500 caracteres). */
export const motifRejetValide = (m: string): boolean => {
  const t = m.trim();
  return t.length >= 5 && t.length <= 500;
};
