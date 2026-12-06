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
  /** Statut administratif de la flotte (vehicles.status, D-277) ; absent hors de v_dernieres_positions. */
  statut_flotte?: string | null;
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
/** Cadrage initial des cartes : zone de la mine de Sangaredi (prefecture de
 * Boke), precisee par le proprietaire le 2026-11-23 (erratum de D-011 qui
 * citait les monts Nimba). Ce n'est pas une donnee : seulement le point de vue
 * d'ouverture quand aucune position ni zone n'est connue. */
export const CENTRE_REFERENCE: [number, number] = [11.08, -13.8];
export const ZOOM_REFERENCE = 11;

export const TUILES_OSM = 'https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png';
export const ATTRIBUTION_OSM = '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>';

/**
 * Attribution du fond de carte. Des tuiles servies par SIGTB sont generees
 * depuis les donnees OSM (T6-14, docs/SIGTB_CARTES_TUILES_SITE.md) : la
 * licence ODbL impose de garder la mention OpenStreetMap.
 */
export const attributionTuiles = (url: string): string =>
  url === TUILES_OSM ? ATTRIBUTION_OSM : `Fond de carte SIGTB, données ${ATTRIBUTION_OSM}`;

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

// ---------------------------------------------------------------------------
// Lots 6 et 7 (D-158) : formes du referentiel geographique, durees, etats.

/** Geometrie GeoJSON telle que renvoyee par le serveur (st_asgeojson). */
export interface Geometrie { type: string; coordinates: unknown }

export const LIBELLES_DEPLACEMENT: Record<string, string> = {
  mouvement: 'En mouvement',
  arret: 'À l’arrêt',
  immobilisation_prolongee: 'Immobilisation prolongée',
  inconnu: 'Inconnu',
};

export const LIBELLES_GPS_COMMUNICATION: Record<string, string> = {
  actif: 'GPS actif',
  imprecis: 'GPS imprécis',
  ancien: 'Position ancienne',
  indisponible: 'GPS indisponible',
  hors_ligne: 'Terminal hors ligne',
};

// Etat operationnel calcule (D-277) : defini dans ./etats, reexporte ici.
export {
  ETATS_NON_AFFECTABLES, LIBELLES_ETAT_OPERATIONNEL, LIBELLES_MOTIF_ETAT, LIBELLES_STATUT_FLOTTE, TEINTES_ETAT_OPERATIONNEL,
  formaterDepuis, libelleEtatOperationnel, libelleMotifEtat,
} from './etats';
export type { EtatCalcule } from './etats';

export const LIBELLES_ECART: Record<string, string> = {
  immobilise_en_mouvement: 'Déclaré immobilisé ou indisponible, mais en mouvement',
  voyage_immobile: 'Voyage en route, mais immobilisation prolongée',
  mouvement_hors_service: 'En mouvement sans voyage ni poste',
  bloque_en_mouvement: 'Bloqué HSE, mais en mouvement',
};

/** Duree lisible ; null = inconnue (jamais 0 par defaut). */
export const formaterDuree = (s: number | null | undefined): string => {
  if (s === null || s === undefined) return 'inconnue';
  if (s < 60) return `${Math.round(s)} s`;
  if (s < 3600) return `${Math.floor(s / 60)} min`;
  return `${Math.floor(s / 3600)} h ${String(Math.floor((s % 3600) / 60)).padStart(2, '0')}`;
};

type Resultat = { geometrie: Geometrie; erreur?: undefined } | { geometrie?: undefined; erreur: string };

/**
 * Liste de coordonnees saisies, une par ligne « latitude, longitude »
 * (separateur virgule, point-virgule ou espace), en GeoJSON (longitude,
 * latitude). Polygone ferme automatiquement. Aucune coordonnee completee.
 */
export const coordonneesVersGeoJSON = (texte: string, nature: 'polygone' | 'ligne'): Resultat => {
  const points: [number, number][] = [];
  const lignes = texte.split(/\r?\n/).map((l) => l.trim()).filter(Boolean);
  for (const [i, l] of lignes.entries()) {
    const m = l.match(/^(-?\d+(?:\.\d+)?)\s*[,; \t]\s*(-?\d+(?:\.\d+)?)$/);
    if (!m) return { erreur: `Ligne ${i + 1} illisible : « latitude, longitude » attendu (ex. 7.6125, -8.4210).` };
    const lat = Number(m[1]);
    const lng = Number(m[2]);
    if (Math.abs(lat) > 90 || Math.abs(lng) > 180) return { erreur: `Ligne ${i + 1} : coordonnées hors du domaine WGS 84.` };
    points.push([lng, lat]);
  }
  if (nature === 'ligne') {
    if (points.length < 2) return { erreur: 'Une ligne demande au moins 2 points.' };
    return { geometrie: { type: 'LineString', coordinates: points } };
  }
  const distincts = new Set(points.map((p) => p.join(' '))).size;
  if (distincts < 3) return { erreur: 'Un polygone demande au moins 3 sommets distincts.' };
  const [x0, y0] = points[0];
  const [xn, yn] = points[points.length - 1];
  const anneau = x0 === xn && y0 === yn ? points : [...points, points[0]];
  return { geometrie: { type: 'Polygon', coordinates: [anneau] } };
};

const TYPES_GEOMETRIE = ['Point', 'LineString', 'MultiLineString', 'Polygon', 'MultiPolygon'];

/** GeoJSON importe : geometrie, Feature ou entite unique d'une FeatureCollection. */
export const lireGeoJSON = (texte: string): Resultat => {
  let objet: unknown;
  try { objet = JSON.parse(texte); } catch { return { erreur: 'Fichier GeoJSON illisible (JSON invalide).' }; }
  let g = objet as { type?: string; coordinates?: unknown; geometry?: unknown; features?: unknown[] } | null;
  if (g?.type === 'FeatureCollection') {
    if (!g.features?.length) return { erreur: 'La collection ne contient aucune entité.' };
    if (g.features.length > 1) return { erreur: `La collection contient ${g.features.length} entités : importez une zone à la fois.` };
    g = g.features[0] as typeof g;
  }
  if (g?.type === 'Feature') g = g.geometry as typeof g;
  if (!g || typeof g.type !== 'string' || !TYPES_GEOMETRIE.includes(g.type) || !Array.isArray(g.coordinates)) {
    return { erreur: 'Géométrie GeoJSON attendue (Polygon, LineString ou Multi*).' };
  }
  return { geometrie: { type: g.type, coordinates: g.coordinates } };
};

/** Premier anneau ou premiere ligne en texte « latitude, longitude » (edition). */
export const geoJSONVersTexte = (g: Geometrie | null | undefined): string => {
  if (!g) return '';
  const c = g.coordinates;
  const ligne: number[][] = g.type === 'Polygon' ? (c as number[][][])[0]
    : g.type === 'LineString' ? (c as number[][])
      : g.type === 'MultiPolygon' ? (c as number[][][][])[0][0]
        : g.type === 'MultiLineString' ? (c as number[][][])[0] : [];
  const pts = g.type === 'Polygon' || g.type === 'MultiPolygon' ? ligne.slice(0, -1) : ligne;
  return pts.map(([lng, lat]) => `${lat}, ${lng}`).join('\n');
};

/** Points [lat, lng] d'une geometrie, pour le cadrage de la carte. */
export const pointsDe = (g: Geometrie | null | undefined): [number, number][] => {
  const sortie: [number, number][] = [];
  const parcourir = (x: unknown) => {
    if (Array.isArray(x) && x.length >= 2 && typeof x[0] === 'number' && typeof x[1] === 'number') sortie.push([x[1], x[0]]);
    else if (Array.isArray(x)) x.forEach(parcourir);
  };
  if (g) parcourir(g.coordinates);
  return sortie;
};

/** Couleurs par defaut des types, remplacees par la couleur saisie de l'objet. */
export const COULEURS_TYPES: Record<string, string> = {
  point_chargement: '#b45309', depot_reception: '#0369a1', pont_bascule: '#4b5563', station_carburant: '#ca8a04',
  atelier: '#7c3aed', zone_securite: '#059669', zone_attente: '#0891b2', depot_engins: '#475569',
  zone_interdite: '#dc2626', zone_temporaire: '#db2777', perimetre_site: '#78716c', poste_controle: '#9333ea',
  route: '#57534e', troncon: '#a8a29e',
};

export const LIBELLES_TYPES_ZONE: Record<string, string> = {
  point_chargement: 'Point ou zone de chargement',
  depot_reception: 'Dépôt de réception (déchargement)',
  pont_bascule: 'Pont-bascule',
  station_carburant: 'Station carburant',
  atelier: 'Atelier',
  zone_securite: 'Zone de sécurité',
  zone_attente: 'Zone d’attente',
  depot_engins: 'Dépôt d’engins',
  zone_interdite: 'Zone interdite',
  zone_temporaire: 'Zone temporaire',
  perimetre_site: 'Périmètre de site',
  poste_controle: 'Poste de contrôle',
  route: 'Route',
  troncon: 'Tronçon',
};
