/**
 * Version de l'application web (PWA) et version minimale imposee par le
 * serveur (D-210, doc 22 section 6.4).
 *
 * - `VERSION_PWA` : numero de cette construction de la PWA, envoye a chaque
 *   requete dans l'en-tete `X-SIGTB-App-Version` (meme en-tete que
 *   l'application Android, `Routes.ENTETE_VERSION`). A relever a chaque
 *   livraison qui change le protocole des saisies hors ligne ; les versions
 *   anterieures a D-210 n'envoient aucun numero.
 * - Le serveur compare a `versions_application_minimales` (vide tant que
 *   l'administrateur n'a rien saisi : aucun blocage). Refus : exception
 *   `version_application_refusee` des portes de synchronisation, ou reponse
 *   `accepte = false` de `verifier_version_application`.
 * - Un refus est publie ici ; l'ecran bloquant (`GardeVersion`) l'affiche.
 *   La file hors ligne est conservee : elle repartira apres la mise a jour.
 */

export const VERSION_PWA = '2.0.0';
export const PLATEFORME_PWA = 'pwa';
export const ENTETE_VERSION = 'X-SIGTB-App-Version';
export const PREFIXE_REFUS = 'version_application_refusee';

export interface RefusVersion {
  /** Motif du serveur, en clair. */
  motif: string;
  versionMinimale: string | null;
  version: string;
}

/** Rang comparable (miroir de `version_application_rang`) : null si illisible. */
export function rangVersion(v: string | null | undefined): number[] | null {
  const m = /^[0-9]{1,6}(?:\.[0-9]{1,6}){0,3}/.exec((v ?? '').trim());
  if (!m) return null;
  const r = m[0].split('.').map(Number);
  while (r.length < 4) r.push(0);
  return r;
}

/** -1, 0 ou 1 ; une version illisible est inferieure a toute version lisible. */
export function comparerVersions(a: string | null | undefined, b: string | null | undefined): number {
  const ra = rangVersion(a); const rb = rangVersion(b);
  if (!ra || !rb) return ra === rb ? 0 : ra ? 1 : -1;
  for (let i = 0; i < 4; i++) if (ra[i] !== rb[i]) return ra[i] < rb[i] ? -1 : 1;
  return 0;
}

/** Message d'une erreur serveur de version refusee, ou null. */
export function refusDepuisErreur(message: string | null | undefined, hint?: string | null): RefusVersion | null {
  const texte = message ?? '';
  const i = texte.indexOf(PREFIXE_REFUS);
  if (i < 0) return null;
  const motif = texte.slice(i + PREFIXE_REFUS.length).replace(/^\s*:\s*/, '').trim() || 'Version de l\'application refusée par le serveur.';
  const min = /version_minimale=([0-9.]+)/.exec(hint ?? '')?.[1] ?? null;
  return { motif, versionMinimale: min, version: VERSION_PWA };
}

/** Reponse de `verifier_version_application` traduite, ou null si acceptee ou illisible. */
export function refusDepuisControle(reponse: unknown): RefusVersion | null {
  if (!reponse || typeof reponse !== 'object') return null;
  const r = reponse as Record<string, unknown>;
  if (r.accepte !== false) return null;
  return {
    motif: typeof r.motif === 'string' && r.motif ? r.motif : 'Version de l\'application refusée par le serveur.',
    versionMinimale: typeof r.version_minimale === 'string' ? r.version_minimale : null,
    version: VERSION_PWA,
  };
}

type Ecouteur = (refus: RefusVersion | null) => void;
const ecouteurs = new Set<Ecouteur>();
let refusCourant: RefusVersion | null = null;

/** Publie (ou leve, avec null) le refus de version. */
export function signalerRefusVersion(refus: RefusVersion | null): void {
  refusCourant = refus;
  ecouteurs.forEach((cb) => cb(refus));
}

export function onRefusVersion(cb: Ecouteur): () => void {
  ecouteurs.add(cb);
  cb(refusCourant);
  return () => { ecouteurs.delete(cb); };
}
