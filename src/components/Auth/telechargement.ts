// Fiche de l'application Android de terrain (D-207), lue sans valeur supposee.

export const ADRESSE_APK = '/telechargements/sigtb-terrain.apk';
export const ADRESSE_FICHE = '/telechargements/sigtb-terrain.json';

export interface FicheApk {
  version: string;
  taille_octets: number;
  sha256: string;
  publie_le: string;
  signature?: string;
  android_minimum?: string;
}

export const lireFiche = (brut: unknown): FicheApk | null => {
  if (!brut || typeof brut !== 'object') return null;
  const f = brut as Record<string, unknown>;
  if (typeof f.version !== 'string' || typeof f.taille_octets !== 'number' || typeof f.sha256 !== 'string'
      || typeof f.publie_le !== 'string') return null;
  return {
    version: f.version, taille_octets: f.taille_octets, sha256: f.sha256, publie_le: f.publie_le,
    signature: typeof f.signature === 'string' ? f.signature : undefined,
    android_minimum: typeof f.android_minimum === 'string' ? f.android_minimum : undefined,
  };
};
