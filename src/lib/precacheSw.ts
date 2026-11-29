/**
 * Generation du precache versionne du service worker (T6-02, TD-06), sans
 * dependance. Fonctions pures, appelees par le plugin de vite.config.ts
 * apres l'ecriture du build, et testees par vitest.
 */

/** Fichiers du build jamais precaches. */
const EXCLUS = [
  /^sw\.js$/,
  /\.map$/,
  /^aide\//, // pages d'aide : copie a la demande, mise a jour en arriere-plan
  /^ocr\//, // moteur OCR (D-243, 12 Mo) : copie a la premiere lecture, pas a l'installation
  /^\.vite\//,
  /(^|\/)\./,
];

/**
 * Liste des chemins a precacher, au format URL (`/assets/x.js`), triee.
 * `index.html` devient `/` : c'est la coquille servie hors ligne.
 */
export function listePrecache(chemins: string[]): string[] {
  const liste = chemins
    .map((c) => c.replace(/\\/g, '/').replace(/^\/+/, ''))
    .filter((c) => c.length > 0 && !EXCLUS.some((r) => r.test(c)))
    .map((c) => (c === 'index.html' ? '/' : `/${c}`));
  return [...new Set(liste)].sort();
}

/**
 * Version du precache : derivee des empreintes du contenu, donc stable pour
 * un meme build et differente des qu'un fichier change.
 */
export function versionPrecache(empreintes: Array<[string, string]>, hacher: (texte: string) => string): string {
  const texte = [...empreintes].sort(([a], [b]) => a.localeCompare(b)).map(([c, e]) => `${c}:${e}`).join('\n');
  return hacher(texte).slice(0, 16);
}

const LIGNE_VERSION = /^const VERSION = '[^']*';.*$/m;
const LIGNE_PRECACHE = /^const PRECACHE = \[.*\];.*$/m;

/** Remplace VERSION et PRECACHE dans le modele `public/sw.js`. Leve une erreur si un marqueur manque. */
export function injecterPrecache(modele: string, version: string, liste: string[]): string {
  if (!LIGNE_VERSION.test(modele) || !LIGNE_PRECACHE.test(modele)) {
    throw new Error('Modele de service worker sans marqueurs VERSION ou PRECACHE');
  }
  if (!/^[a-z0-9-]+$/i.test(version)) throw new Error(`Version de precache invalide : ${version}`);
  return modele
    .replace(LIGNE_VERSION, `const VERSION = '${version}';`)
    .replace(LIGNE_PRECACHE, `const PRECACHE = ${JSON.stringify(liste)};`);
}
