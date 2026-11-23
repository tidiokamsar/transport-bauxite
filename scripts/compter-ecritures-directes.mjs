#!/usr/bin/env node
// Compte les ecritures directes du navigateur sur les tables
// (`supabase.from(<table>)` suivi de `.insert(`, `.update(`, `.upsert(` ou
// `.delete(`), lot T2-16 (D-195 proposee). Toute ecriture metier passe par
// une fonction serveur (droit, perimetre de site, motif, journal) ; ce
// compteur est un cliquet : scripts/ci-qualite.sh echoue s'il depasse
// ECRITURES_DIRECTES_BASELINE (.github/ci-baseline.env), a baisser a chaque
// table migree.
//
// Usage : node scripts/compter-ecritures-directes.mjs [--liste] [racine]
//   --liste  affiche chaque ecriture (fichier:ligne table operation)
//   racine   dossier a analyser (defaut : src)
//
// Detection : chaque appel `.from(` (hors `storage.from(`, API des pieces
// jointes) est suivi jusqu'au prochain `;`, au prochain `.from(` ou sur 600
// caracteres au plus ; une operation d'ecriture dans ce segment compte une
// ecriture. Les fichiers de test (*.test.ts, *.test.tsx) sont exclus.
import { readdirSync, readFileSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

// Ecritures directes admises, avec leur raison (documentees dans
// docs/transformation-directrice-sigtb/livraisons/T2_ECRITURES.md).
const AUTORISEES = {
  // Preference d'affichage (langue) de l'utilisateur, sur sa propre ligne
  // (RLS user_id = auth.uid()) : aucune donnee metier, aucun journal requis.
  user_preferences: 'preference d\'affichage propre a l\'utilisateur',
};

const args = process.argv.slice(2);
const liste = args.includes('--liste');
const racine = args.find((a) => !a.startsWith('--')) ?? 'src';

const fichiers = [];
const parcourir = (dossier) => {
  for (const nom of readdirSync(dossier)) {
    const chemin = join(dossier, nom);
    if (statSync(chemin).isDirectory()) parcourir(chemin);
    else if (/\.(ts|tsx)$/.test(nom) && !/\.test\.(ts|tsx)$/.test(nom)) fichiers.push(chemin);
  }
};
parcourir(racine);

const ecritures = [];
const admises = [];
for (const fichier of fichiers) {
  const texte = readFileSync(fichier, 'utf8');
  const appels = [...texte.matchAll(/\.from\(\s*([^)]*?)\s*\)/g)];
  appels.forEach((m, i) => {
    const avant = texte.slice(Math.max(0, m.index - 20), m.index);
    if (/storage\s*$/.test(avant)) return;
    const debut = m.index + m[0].length;
    const suivant = i + 1 < appels.length ? appels[i + 1].index : texte.length;
    const pointVirgule = texte.indexOf(';', debut);
    const fin = Math.min(suivant, pointVirgule === -1 ? texte.length : pointVirgule, debut + 600);
    const op = texte.slice(debut, fin).match(/\.(insert|update|upsert|delete)\(/);
    if (!op) return;
    const table = m[1].replace(/^['"`]|['"`]$/g, '');
    const ligne = texte.slice(0, m.index).split('\n').length;
    const entree = { fichier: relative('.', fichier).replace(/\\/g, '/'), ligne, table, operation: op[1] };
    (AUTORISEES[table] ? admises : ecritures).push(entree);
  });
}

if (liste) {
  for (const e of ecritures) console.log(`${e.fichier}:${e.ligne} ${e.table} ${e.operation}`);
  for (const e of admises) console.log(`${e.fichier}:${e.ligne} ${e.table} ${e.operation} (admise : ${AUTORISEES[e.table]})`);
  const tables = new Set(ecritures.map((e) => e.table));
  console.log(`total : ${ecritures.length} ecriture(s) directe(s) sur ${tables.size} table(s), ${admises.length} admise(s)`);
} else {
  console.log(ecritures.length);
}
