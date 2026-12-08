// Colonnes de `iot_devices` lisibles depuis le navigateur (D-071). La cle
// d'authentification du boitier (`api_key`) n'est lisible que par la fonction
// Edge d'ingestion : un `select('*')` serait refuse par le serveur.
export const COLONNES_BOITIER =
  'id, device_id, device_type, manufacturer, model, vehicle_id, installation_date, status, configuration, created_at, updated_at';

// R5 (D-282) : libelle de la qualite d'une position ; une position de
// l'adaptateur de test (motif position_simulee) est toujours dite simulee.
const LIBELLE_QUALITE: Record<string, string> = {
  bonne: 'Bonne', ancienne: 'Transmise en différé', imprecise: 'Imprécise', aberrante: 'Aberrante', non_qualifiee: 'Non qualifiée',
};
export const libelleQualitePosition = (l: { qualite: string; motifs_qualite: string[] | null }) =>
  (l.motifs_qualite ?? []).includes('position_simulee') ? 'Simulée (fichier de test), jamais réelle' : (LIBELLE_QUALITE[l.qualite] ?? l.qualite);

/** Terminal qui envoie des positions : boitier ou traceur (type D-152), ou boitier GPS herite. */
export const estTerminalGps = (d: { type_appareil: string | null; device_type: string | null }) =>
  d.type_appareil === 'boitier_gps' || d.type_appareil === 'traceur' || d.device_type === 'gps_tracker';
