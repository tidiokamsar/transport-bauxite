// Adaptateur du transfert JSON de Traccar (`forward.type json`), R5 (D-282).
//
// Format verifie le 2026-12-08 dans le code source de Traccar (branche
// master) : `PositionForwarderJson` envoie en POST le JSON d'un
// `PositionData` { position, device } ; un objet absent n'est pas envoye
// (seul le premier niveau omet les nuls ; le code accepte aussi un champ
// nul) ; les dates sont en texte ISO 8601 (`WRITE_DATES_AS_TIMESTAMPS`
// desactive) ; `position.speed` est en noeuds ; `position.accuracy` est un
// nombre primitif (0 = inconnue) ; `position.valid` indique un point valide ;
// `device.uniqueId` est l'identifiant du terminal declare dans Traccar. Les
// en-tetes de `forward.header` ne sont envoyes que vers l'URL globale
// `forward.url`.
//
// Vitesse et cap : 0 est aussi la valeur primitive par defaut de Traccar ;
// un 0 recu est conserve tel quel (impossible a distinguer d'un arret ou
// d'un cap nord reels). Altitude et precision a 0 deviennent « inconnues »
// (un 0 reel n'a pas de sens pour la precision ; altitude nulle en terrain
// minier improbable). Les bornes des colonnes (vitesse, precision, altitude)
// sont controlees par le serveur (gps_recevoir_passerelle), qui garde la
// valeur recue au journal brut.
//
// Module pur (sans API Deno) : teste par vitest
// (src/lib/iotIngestionTraccar.test.ts).

export const NOEUD_EN_KMH = 1.852;

/** Message normalise transmis a `gps_recevoir_passerelle`. */
export interface MessagePasserelle {
  identifiant_terminal: string | null;
  capture_le: string | null;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  vitesse_kmh: number | null;
  cap_deg: number | null;
  altitude_m: number | null;
  odometre_km: number | null;
  fix_valide: boolean | null;
  brut: Record<string, unknown>;
}

const objet = (v: unknown): Record<string, unknown> | null =>
  v !== null && typeof v === 'object' && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
const nombreFini = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);
const dateIso = (v: unknown): string | null =>
  typeof v === 'string' && v.trim() !== '' && !Number.isNaN(Date.parse(v)) ? v : null;
const arrondi2 = (v: number) => Math.round(v * 100) / 100;

// Journal brut : liste blanche des champs techniques utiles au diagnostic
// (revue R5, M3). Le nom, le telephone, le contact et les attributs du
// terminal, l'adresse et l'identifiant du conducteur ne sont jamais gardes.
const CHAMPS_POSITION = ['id', 'deviceId', 'protocol', 'serverTime', 'deviceTime', 'fixTime', 'outdated', 'valid',
  'latitude', 'longitude', 'altitude', 'speed', 'course', 'accuracy'] as const;
const ATTRIBUTS_POSITION = ['sat', 'hdop', 'odometer', 'totalDistance', 'distance', 'motion', 'ignition', 'event',
  'alarm', 'batteryLevel', 'power'] as const;
const CHAMPS_TERMINAL = ['id', 'uniqueId', 'status', 'model'] as const;

const garder = (source: Record<string, unknown> | null, champs: readonly string[]): Record<string, unknown> | null => {
  if (!source) return null;
  const resultat: Record<string, unknown> = {};
  for (const c of champs) if (c in source) resultat[c] = source[c];
  return resultat;
};

/**
 * Message conserve au journal brut : champs techniques de la liste blanche
 * seulement. Le serveur retire en plus les coordonnees d'un message refuse.
 */
export function messageBrutReduit(corps: unknown): Record<string, unknown> {
  const racine = objet(corps);
  if (!racine) return { type: Array.isArray(corps) ? 'tableau' : corps === null ? 'nul' : typeof corps };
  const position = garder(objet(racine.position), CHAMPS_POSITION);
  const attributs = garder(objet(objet(racine.position)?.attributes), ATTRIBUTS_POSITION);
  if (position && attributs && Object.keys(attributs).length > 0) position.attributes = attributs;
  const terminal = garder(objet(racine.device), CHAMPS_TERMINAL);
  const brut: Record<string, unknown> = {};
  if (position) brut.position = position;
  if (terminal) brut.device = terminal;
  return brut;
}

/** Un message Traccar vers le message normalise ; rien n'est invente. */
export function lireMessageTraccar(corps: unknown): MessagePasserelle {
  const racine = objet(corps);
  const position = objet(racine?.position);
  const terminal = objet(racine?.device);
  const attributs = objet(position?.attributes);
  const identifiant = typeof terminal?.uniqueId === 'string' && terminal.uniqueId.trim() !== '' ? terminal.uniqueId.trim() : null;
  const vitesse = nombreFini(position?.speed);
  // Cap arrondi au centieme AVANT le test 360 (revue R5, M1 : 359.996
  // arrondi a 360.00 par la colonne violait sa contrainte).
  const capBrut = nombreFini(position?.course);
  const cap = capBrut === null ? null : arrondi2(capBrut);
  const precision = nombreFini(position?.accuracy);
  const altitude = nombreFini(position?.altitude);
  const odometre = nombreFini(attributs?.odometer);
  return {
    identifiant_terminal: identifiant,
    // Heure du point GPS ; jamais remplacee par l'heure du serveur Traccar.
    capture_le: dateIso(position?.fixTime),
    latitude: nombreFini(position?.latitude),
    longitude: nombreFini(position?.longitude),
    // 0 = precision non fournie par le terminal, jamais « 0 m ».
    precision_m: precision !== null && precision > 0 ? arrondi2(precision) : null,
    vitesse_kmh: vitesse !== null && vitesse >= 0 ? arrondi2(vitesse * NOEUD_EN_KMH) : null,
    cap_deg: cap !== null && cap >= 0 && cap <= 360 ? (cap === 360 ? 0 : cap) : null,
    // 0 = altitude non fournie (valeur primitive par defaut de Traccar).
    altitude_m: altitude !== null && altitude !== 0 ? arrondi2(altitude) : null,
    // attributes.odometer : compteur du terminal, en metres.
    odometre_km: odometre !== null && odometre >= 0 ? Math.round(odometre) / 1000 : null,
    fix_valide: typeof position?.valid === 'boolean' ? position.valid : null,
    brut: messageBrutReduit(corps),
  };
}

/**
 * Corps recu : un message (Traccar) ou un tableau de messages (adaptateur de
 * test sur fichier). `null` si le lot est vide ou depasse `maximum`.
 */
export function lireMessagesTraccar(corps: unknown, maximum: number): MessagePasserelle[] | null {
  const liste = Array.isArray(corps) ? corps : [corps];
  if (liste.length === 0 || liste.length > maximum) return null;
  return liste.map(lireMessageTraccar);
}

/** Comparaison de cles a duree independante du contenu. */
export function clesEgales(recue: string, attendue: string): boolean {
  const a = new TextEncoder().encode(recue);
  const b = new TextEncoder().encode(attendue);
  let difference = a.length ^ b.length;
  for (let i = 0; i < Math.max(a.length, b.length); i++) difference |= (a[i] ?? 0) ^ (b[i] ?? 0);
  return difference === 0;
}

/** Longueur minimale d'une cle de passerelle (contre-verification R5, constat 4). */
export const CLE_PASSERELLE_MIN = 32;

/**
 * Acces a une route de passerelle : 503 si la cle n'est pas reglee sur le
 * serveur, trop courte (moins de CLE_PASSERELLE_MIN caracteres) ou identique
 * a la cle de l'autre passerelle (route fermee), 401 si l'en-tete est absent
 * ou faux, sinon null.
 */
export function refusAccesPasserelle(attendue: string | undefined, recue: string | null | undefined,
  autre?: string | undefined): { status: 503 | 401; erreur: string } | null {
  const cle = attendue?.trim();
  if (!cle) return { status: 503, erreur: 'Passerelle non configurée sur ce serveur' };
  if (cle.length < CLE_PASSERELLE_MIN) {
    return { status: 503, erreur: `Passerelle fermée : clé du serveur trop courte (${CLE_PASSERELLE_MIN} caractères au moins)` };
  }
  const cleAutre = autre?.trim();
  if (cleAutre && clesEgales(cleAutre, cle)) {
    return { status: 503, erreur: 'Passerelle fermée : les deux passerelles ont la même clé sur le serveur' };
  }
  const fournie = recue?.trim();
  if (!fournie || !clesEgales(fournie, cle)) return { status: 401, erreur: 'En-tête X-SIGTB-Passerelle absent ou invalide' };
  return null;
}
