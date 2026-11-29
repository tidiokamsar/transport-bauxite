// Copie les fichiers du moteur OCR (D-243) dans public/ocr/ pour qu'ils soient
// servis par le serveur SIGTB (meme origine, aucun CDN pour le code execute) :
// script du worker tesseract.js et coeurs WebAssembly LSTM (trois variantes :
// sans SIMD, SIMD, SIMD relache ; le worker choisit selon l'appareil).
// Lance par `predev` et `prebuild` ; public/ocr/ n'est pas versionne.
//
// Usage : node scripts/copier-ocr.mjs
import { copyFileSync, existsSync, mkdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const racine = join(dirname(fileURLToPath(import.meta.url)), '..');
const sortie = join(racine, 'public', 'ocr');
const fichiers = [
  ['tesseract.js/dist/worker.min.js', 'worker.min.js'],
  ['tesseract.js-core/tesseract-core-lstm.wasm.js', 'tesseract-core-lstm.wasm.js'],
  ['tesseract.js-core/tesseract-core-simd-lstm.wasm.js', 'tesseract-core-simd-lstm.wasm.js'],
  ['tesseract.js-core/tesseract-core-relaxedsimd-lstm.wasm.js', 'tesseract-core-relaxedsimd-lstm.wasm.js'],
];

mkdirSync(sortie, { recursive: true });
let manquants = 0;
for (const [source, cible] of fichiers) {
  const chemin = join(racine, 'node_modules', source);
  if (!existsSync(chemin)) { console.error(`OCR : fichier absent ${source} (npm ci ?)`); manquants += 1; continue; }
  copyFileSync(chemin, join(sortie, cible));
}
if (manquants > 0) process.exit(1);
console.log(`OCR : ${fichiers.length} fichiers copies dans public/ocr/`);
