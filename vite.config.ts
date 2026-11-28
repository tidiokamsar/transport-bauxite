import { execSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFileSync, readdirSync, statSync, writeFileSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import { defineConfig, type Plugin } from 'vite';
import react from '@vitejs/plugin-react';
import { injecterPrecache, listePrecache, versionPrecache } from './src/lib/precacheSw';

const fichiersDe = (racine: string, dossier = racine): string[] =>
  readdirSync(dossier).flatMap((nom) => {
    const chemin = join(dossier, nom);
    return statSync(chemin).isDirectory() ? fichiersDe(racine, chemin) : [relative(racine, chemin)];
  });

// Precache versionne du service worker (T6-02, TD-06 : sans dependance).
// Apres l'ecriture du build, `sw.js` recoit la liste des fichiers produits
// et une version derivee de leur contenu.
const precacheServiceWorker = (): Plugin => {
  let sortie = 'dist';
  let racine = process.cwd();
  return {
    name: 'sigtb-precache-service-worker',
    apply: 'build',
    configResolved(config) {
      sortie = resolve(config.root, config.build.outDir);
      racine = config.root;
    },
    closeBundle() {
      const cheminSw = join(sortie, 'sw.js');
      // Le hook de fermeture n'est pas garanti après la copie de publicDir.
      // Lire le modèle source évite de dépendre de l'ordre interne de Vite.
      const modele = readFileSync(join(racine, 'public', 'sw.js'), 'utf8');
      const fichiers = fichiersDe(sortie);
      const liste = listePrecache(fichiers);
      const empreintes = fichiers
        .filter((f) => listePrecache([f]).length > 0)
        .map((f): [string, string] => [f.replace(/\\/g, '/'), createHash('sha256').update(readFileSync(join(sortie, f))).digest('hex')]);
      const version = versionPrecache(empreintes, (t) => createHash('sha256').update(t).digest('hex'));
      writeFileSync(cheminSw, injecterPrecache(modele, version, liste));
    },
  };
};

// Identite de la construction affichee dans l'en-tete (refonte visuelle,
// D-222 proposee) : commit court et date UTC du build, lus au moment de la
// construction ; « inconnu » hors depot git, jamais une valeur supposee.
const commitCourt = (() => {
  try {
    return execSync('git rev-parse --short HEAD', { stdio: ['ignore', 'pipe', 'ignore'] }).toString().trim() || 'inconnu';
  } catch {
    return 'inconnu';
  }
})();
const CONSTRUCTION = { commit: commitCourt, date: new Date().toISOString().slice(0, 10) };

// https://vitejs.dev/config/
export default defineConfig({
  plugins: [react(), precacheServiceWorker()],
  // Les artefacts web distribués ne doivent pas contenir de source maps.
  // Les builds de diagnostic doivent utiliser une configuration séparée et
  // ne jamais être publiés sur le serveur de production.
  build: {
    sourcemap: false,
  },
  define: {
    __SIGTB_CONSTRUCTION__: JSON.stringify(CONSTRUCTION),
  },
  optimizeDeps: {
    exclude: ['lucide-react'],
  },
});
