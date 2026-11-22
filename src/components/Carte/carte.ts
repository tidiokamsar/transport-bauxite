// Service cartographique commun (D-156, CDC 7) : types de la vue
// v_dernieres_positions, couleurs d'etat GPS configurables, fond de carte
// configurable, formats. La couleur GPS n'est pas l'etat operationnel.

export type EtatGps = 'mouvement' | 'arret' | 'ancienne' | 'non_qualifiee' | 'anomalie';
export type Fraicheur = 'recente' | 'ancienne' | 'hors_ligne';

export interface PositionCamion {
  vehicle_id: string;
  immatriculation: string;
  site_id: string | null;
  site_nom: string | null;
  etat_operationnel: string | null;
  position_id: number;
  latitude: number;
  longitude: number;
  precision_m: number | null;
  vitesse_kmh: number | null;
  cap_deg: number | null;
  altitude_m: number | null;
  capture_le: string | null;
  recu_le: string;
  age_s: number | null;
  fraicheur: Fraicheur;
  est_actuelle: boolean;
  qualite: string;
  motifs_qualite: string[];
  source: string;
  etat_gps: EtatGps;
  appareil_id: string | null;
  appareil_identifiant: string | null;
  type_appareil: string | null;
  appareil_statut: string | null;
  appareil_derniere_communication: string | null;
  appareil_batterie: number | null;
  driver_id: string | null;
  chauffeur_nom: string | null;
  service_id: string | null;
  service_ouvert_le: string | null;
  service_fin_prevue_le: string | null;
  service_en_cours: boolean | null;
  poste_libelle: string | null;
  trip_id: string | null;
  trip_reference: string | null;
  trip_etat: string | null;
}

export type CouleursCarte = Record<EtatGps | 'selection', string>;

/** Couleurs du CDC 7.1, remplacees par le reglage serveur `carte_couleurs`. */
export const COULEURS_DEFAUT: CouleursCarte = {
  mouvement: '#16a34a',
  arret: '#ea580c',
  ancienne: '#9ca3af',
  non_qualifiee: '#7c3aed',
  anomalie: '#dc2626',
  selection: '#2563eb',
};

export const LIBELLES_ETAT_GPS: Record<EtatGps, string> = {
  mouvement: 'En mouvement, position récente',
  arret: 'À l\'arrêt, GPS actif',
  ancienne: 'Position ancienne ou terminal hors ligne',
  non_qualifiee: 'Position non qualifiée ou GPS indisponible',
  anomalie: 'Anomalie de position',
};

export const LIBELLES_QUALITE: Record<string, string> = {
  bonne: 'Bonne',
  imprecise: 'Imprécise',
  ancienne: 'Transmise en différé',
  aberrante: 'Aberrante',
  non_qualifiee: 'Non qualifiée (heure de capture inconnue)',
};

export const LIBELLES_FRAICHEUR: Record<Fraicheur, string> = {
  recente: 'Récente',
  ancienne: 'Ancienne',
  hors_ligne: 'Hors ligne',
};

/** Fond de carte : public OSM tant qu'aucune source auto-hebergee n'est configuree. */
export const TUILES_OSM = 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png';
export const ATTRIBUTION_OSM = '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>';

export interface ParametresCarte {
  fraicheur_recente_s: number;
  fraicheur_hors_ligne_s: number;
  rafraichissement_s: number;
  tuiles_url: string | null;
  couleurs: Partial<CouleursCarte>;
}

const HEX = /^#[0-9a-fA-F]{6}$/;

/** Ordre : variable de build VITE_CARTE_TUILES_URL, reglage serveur, OSM public. */
export const urlTuiles = (serveur: string | null | undefined, build: string | undefined): string =>
  (build && build.startsWith('https://') ? build : null) ?? (serveur && serveur.startsWith('https://') ? serveur : null) ?? TUILES_OSM;

/** Couleurs par defaut completees par le reglage ; une valeur invalide est ignoree. */
export const fusionnerCouleurs = (reglage: Partial<Record<string, unknown>> | null | undefined): CouleursCarte => {
  const sortie = { ...COULEURS_DEFAUT };
  for (const cle of Object.keys(sortie) as (keyof CouleursCarte)[]) {
    const v = reglage?.[cle];
    if (typeof v === 'string' && HEX.test(v)) sortie[cle] = v;
  }
  return sortie;
};

/** Age lisible d'une position (heure de capture) ; null = inconnu, jamais « maintenant » par defaut. */
export const formaterAge = (age_s: number | null): string => {
  if (age_s === null || age_s === undefined) return 'heure de capture inconnue';
  if (age_s < 60) return `il y a ${Math.round(age_s)} s`;
  if (age_s < 3600) return `il y a ${Math.floor(age_s / 60)} min`;
  if (age_s < 86400) return `il y a ${Math.floor(age_s / 3600)} h ${Math.floor((age_s % 3600) / 60)} min`;
  return `il y a ${Math.floor(age_s / 86400)} j`;
};

export const formaterHeure = (iso: string | null): string =>
  iso ? new Date(iso).toLocaleString('fr-FR', { day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', second: '2-digit' }) : '—';

/** Cap en degres et point cardinal ; absent = « non fourni », jamais 0. */
export const formaterCap = (cap: number | null): string => {
  if (cap === null || cap === undefined) return 'non fourni';
  const points = ['N', 'NE', 'E', 'SE', 'S', 'SO', 'O', 'NO'];
  return `${Math.round(cap)}° ${points[Math.round(cap / 45) % 8]}`;
};
