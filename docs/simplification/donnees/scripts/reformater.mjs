// Reecrit un fichier JSON de docs/simplification/donnees au format compact de
// outils.mjs (meme contenu, moins de lignes). Sert aux fichiers extraits de la
// base rejouee quand le conteneur n'existe plus.
//
//   node docs/simplification/donnees/scripts/reformater.mjs matrice-roles.json gabarits-fiches.json
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, ecrireJson } from './outils.mjs';

for (const nom of process.argv.slice(2)) {
  const avant = JSON.parse(readFileSync(join(DONNEES, nom), 'utf-8'));
  ecrireJson(nom, avant);
  const apres = JSON.parse(readFileSync(join(DONNEES, nom), 'utf-8'));
  if (JSON.stringify(avant) !== JSON.stringify(apres)) throw new Error(`${nom} : contenu modifie par le reformatage`);
  console.log(`${nom} reformate, contenu identique`);
}
