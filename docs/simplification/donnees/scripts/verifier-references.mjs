// Audit de complexite : relit chaque reference `fichier:ligne` citee dans
// 01_AUDIT_COMPLEXITE.md et affiche la ligne du code correspondante, pour
// verifier a l'oeil qu'une preuve pointe toujours au bon endroit apres une
// fusion de main. Sort en erreur si un fichier ou une ligne n'existe pas.
//
//   node docs/simplification/donnees/scripts/verifier-references.mjs
import { existsSync, readFileSync } from 'node:fs';
import { basename, join } from 'node:path';
import { RACINE, fichiers } from './outils.mjs';

const texte = readFileSync(join(RACINE, 'docs', 'simplification', '01_AUDIT_COMPLEXITE.md'), 'utf-8');
// Les tableaux generes ont leurs propres lignes, calculees par les scripts : seules les references ecrites a la main sont relues.
const manuel = texte.replace(/<!-- debut:[\s\S]*?<!-- fin:[a-z-]+ -->/g, '');
const RACINES = ['', 'src/', 'src/components/', 'android/app/src/main/java/gn/sigtb/terrain/', 'supabase/migrations/'];
const refs = new Set([...manuel.matchAll(/`?((?:[A-Za-z0-9_./-]+\/)?[A-Za-z0-9_.-]+\.(?:tsx?|kt|sql|mjs)):(\d+)`?/g)].map((m) => `${m[1].replace(/^android\/\.\.\.\//, '')}:${m[2]}`));

// Reference abregee (nom de fichier seul, apres une premiere citation complete) : retrouvee par son nom s'il est unique.
const parNom = new Map();
for (const p of [...fichiers(join(RACINE, 'src'), (n) => /\.tsx?$/.test(n)), ...fichiers(join(RACINE, 'android', 'app', 'src', 'main'), (n) => n.endsWith('.kt'))]) {
  const nom = basename(p);
  parNom.set(nom, parNom.has(nom) ? null : p);
}

let erreurs = 0;
for (const ref of [...refs].sort()) {
  const [fichier, ligne] = [ref.slice(0, ref.lastIndexOf(':')), Number(ref.slice(ref.lastIndexOf(':') + 1))];
  const chemin = RACINES.map((r) => join(RACINE, r, fichier)).find((p) => existsSync(p)) ?? (fichier.includes('/') ? null : parNom.get(fichier));
  if (!chemin) { console.log(`INTROUVABLE  ${ref}`); erreurs += 1; continue; }
  const lignes = readFileSync(chemin, 'utf-8').split('\n');
  if (ligne > lignes.length) { console.log(`HORS FICHIER ${ref}`); erreurs += 1; continue; }
  console.log(`${ref.padEnd(46)} | ${lignes[ligne - 1].trim().slice(0, 110)}`);
}
console.log(`${refs.size} references relues, ${erreurs} introuvable(s)`);
process.exit(erreurs ? 1 : 0);
