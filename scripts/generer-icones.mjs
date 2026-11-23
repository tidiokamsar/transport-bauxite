// Genere les icones PNG de la PWA (T6-01) a partir de l'embleme du depot
// `public/favicon.svg`, avec le Chromium de Playwright deja installe pour
// les E2E (aucune dependance ajoutee).
//
// Usage : node scripts/generer-icones.mjs
// Sorties : public/icones/icone-192.png, icone-512.png,
//           icone-masquable-512.png (zone sure de 80 %), apple-touch-icon.png (180).
import { chromium } from '@playwright/test';
import { mkdirSync, readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = join(dirname(fileURLToPath(import.meta.url)), '..');
const svg = readFileSync(join(racine, 'public', 'favicon.svg'), 'utf8');
const sortie = join(racine, 'public', 'icones');
mkdirSync(sortie, { recursive: true });

// Fond plein du degrade de l'embleme pour l'icone masquable : le lanceur
// Android decoupe un cercle ou un carre arrondi dans les 80 % centraux.
const page = (taille, masquable) => `<!doctype html><html><body style="margin:0;background:transparent">
<div style="width:${taille}px;height:${taille}px;display:flex;align-items:center;justify-content:center;${masquable ? 'background:linear-gradient(135deg,#f6853a,#c4501a);' : ''}">
<div style="width:${masquable ? Math.round(taille * 0.72) : taille}px;height:${masquable ? Math.round(taille * 0.72) : taille}px">${svg.replace('<svg ', '<svg width="100%" height="100%" ')}</div>
</div></body></html>`;

const icones = [
  ['icone-192.png', 192, false],
  ['icone-512.png', 512, false],
  ['icone-masquable-512.png', 512, true],
  ['apple-touch-icon.png', 180, true],
];

const navigateur = await chromium.launch();
try {
  for (const [nom, taille, masquable] of icones) {
    const p = await navigateur.newPage({ viewport: { width: taille, height: taille } });
    await p.setContent(page(taille, masquable));
    await p.screenshot({ path: join(sortie, nom), omitBackground: !masquable, clip: { x: 0, y: 0, width: taille, height: taille } });
    await p.close();
    console.log(`public/icones/${nom} (${taille} px)`);
  }
} finally {
  await navigateur.close();
}
