// Outils communs des scripts de l'audit de complexite (mandat de
// simplification du 2026-11-29, phase 1). Lecture seule du depot : aucun
// script ne modifie le code applicatif.
import { mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const RACINE = resolve(dirname(fileURLToPath(import.meta.url)), '..', '..', '..', '..');
export const DONNEES = join(RACINE, 'docs', 'simplification', 'donnees');

/** Fichiers d'un dossier (recursif) dont le nom satisfait le filtre. */
export const fichiers = (dossier, filtre) => readdirSync(dossier).flatMap((n) => {
  const p = join(dossier, n);
  return statSync(p).isDirectory() ? fichiers(p, filtre) : filtre(n) ? [p] : [];
});

export const rel = (p) => relative(RACINE, p).replaceAll('\\', '/');
export const lireTexte = (p) => readFileSync(p, 'utf-8');
/** JSON indente, ou les petits objets et tableaux (160 caracteres au plus) tiennent sur une ligne. */
const formater = (valeur, retrait = '') => {
  if (valeur === undefined) return 'null';
  const court = JSON.stringify(valeur);
  if (valeur === null || typeof valeur !== 'object' || court.length <= 160) return court;
  const suite = `${retrait}  `;
  if (Array.isArray(valeur)) return `[\n${valeur.map((v) => `${suite}${formater(v, suite)}`).join(',\n')}\n${retrait}]`;
  return `{\n${Object.entries(valeur).filter(([, v]) => v !== undefined).map(([k, v]) => `${suite}${JSON.stringify(k)}: ${formater(v, suite)}`).join(',\n')}\n${retrait}}`;
};

export const ecrireJson = (nom, objet) => {
  const cible = join(DONNEES, nom);
  writeFileSync(cible, `${formater(objet)}\n`);
  return rel(cible);
};

/**
 * Charge un module TypeScript du depot (et ses imports relatifs) en le
 * regroupant avec esbuild (deja present : dependance de vite). React et
 * lucide-react restent externes : ils ne sont pas executes par les fichiers
 * purs lus ici (catalogue des routes, espaces de Mon travail).
 */
export const chargerTs = async (chemin) => {
  const { build } = await import('esbuild');
  const cache = join(RACINE, 'node_modules', '.cache', 'sigtb-audit');
  mkdirSync(cache, { recursive: true });
  const sortie = join(cache, `${chemin.replace(/[^a-zA-Z0-9]/g, '_')}.mjs`);
  await build({
    entryPoints: [join(RACINE, chemin)], bundle: true, format: 'esm', platform: 'node', outfile: sortie,
    external: ['react', 'react-dom', 'lucide-react', '@supabase/supabase-js'], logLevel: 'silent',
  });
  return import(`${pathToFileURL(sortie).href}?t=${Date.now()}`);
};
