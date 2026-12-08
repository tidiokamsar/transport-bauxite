// Adaptateur du transfert JSON de Traccar (`forward.type json`), R5 (D-282).
//
// Format verifie le 2026-12-08 dans le code source de Traccar (branche
// master) : `PositionForwarderJson` envoie en POST le JSON d'un
// `PositionData` { position, device } (champs nuls omis) ; les dates sont en
// texte ISO 8601 (`WRITE_DATES_AS_TIMESTAMPS` desactive) ; `position.speed`
// est en noeuds ; `position.accuracy` est un nombre primitif (0 = inconnue) ;
// `position.valid` indique un point valide ; `device.uniqueId` est
// l'identifiant du terminal declare dans Traccar. Les en-tetes de
// `forward.header` ne sont envoyes que vers l'URL globale `forward.url`.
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

/**
 * Message conserve au journal brut : tel que recu, sans le telephone ni le
 * contact du terminal (donnees personnelles inutiles au diagnostic).
 */
export function messageBrutSansDonneesPersonnelles(corps: unknown): Record<string, unknown> {
  const racine = objet(corps);
  if (!racine) return { valeur: corps ?? null };
  const terminal = objet(racine.device);
  if (!terminal) return { ...racine };
  const reste = { ...terminal };
  delete reste.phone;
  delete reste.contact;
  return { ...racine, device: reste };
}

/** Un message Traccar vers le message normalise ; rien n'est invente. */
export function lireMessageTraccar(corps: unknown): MessagePasserelle {
  const racine = objet(corps);
  const position = objet(racine?.position);
  const terminal = objet(racine?.device);
  const attributs = objet(position?.attributes);
  const identifiant = typeof terminal?.uniqueId === 'string' && terminal.uniqueId.trim() !== '' ? terminal.uniqueId.trim() : null;
  const vitesse = nombreFini(position?.speed);
  const cap = nombreFini(position?.course);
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
    precision_m: precision !== null && precision > 0 ? precision : null,
    vitesse_kmh: vitesse !== null && vitesse >= 0 ? Math.round(vitesse * NOEUD_EN_KMH * 100) / 100 : null,
    cap_deg: cap !== null && cap >= 0 && cap <= 360 ? (cap === 360 ? 0 : cap) : null,
    // 0 = altitude non fournie (valeur primitive par defaut de Traccar).
    altitude_m: altitude !== null && altitude !== 0 ? altitude : null,
    // attributes.odometer : compteur du terminal, en metres.
    odometre_km: odometre !== null && odometre >= 0 ? Math.round(odometre) / 1000 : null,
    fix_valide: typeof position?.valid === 'boolean' ? position.valid : null,
    brut: messageBrutSansDonneesPersonnelles(corps),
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
