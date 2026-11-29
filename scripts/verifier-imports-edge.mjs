import { readdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = join(dirname(fileURLToPath(import.meta.url)), '..', 'supabase', 'functions');
const fichiers = [];

function parcourir(repertoire) {
  for (const entree of readdirSync(repertoire, { withFileTypes: true })) {
    const chemin = join(repertoire, entree.name);
    if (entree.isDirectory()) parcourir(chemin);
    else if (/\.[cm]?[jt]sx?$/.test(entree.name)) fichiers.push(chemin);
  }
}

parcourir(racine);

const motifsImports = /\b(?:from\s*|import\s*(?:\(\s*)?|export\s+[^;\n]*?\s+from\s*)['"]([^'"]+)['"]/g;
const versionExacte = /^\d+\.\d+\.\d+(?:-[0-9A-Za-z.-]+)?(?:\+[0-9A-Za-z.-]+)?$/;
const erreurs = [];
let total = 0;

for (const fichier of fichiers) {
  const texte = readFileSync(fichier, 'utf8');
  for (const match of texte.matchAll(motifsImports)) {
    const spec = match[1];
    if (!spec.startsWith('npm:') && !spec.startsWith('jsr:')) continue;
    total += 1;
    const version = spec.match(/^(?:npm|jsr):(?:@[^/]+\/)?[^@/]+@([^/]+)(?:\/.*)?$/)?.[1];
    if (!version || !versionExacte.test(version)) {
      const relatif = fichier.slice(racine.length + 1).replaceAll('\\', '/');
      erreurs.push(`${relatif}: import externe non épinglé: ${spec}`);
    }
  }
}

if (erreurs.length) {
  console.error(erreurs.join('\n'));
  process.exit(1);
}

console.log(`${total} imports npm/jsr avec versions exactes.`);
