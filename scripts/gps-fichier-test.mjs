#!/usr/bin/env node
// Adaptateur de test sur fichier anonymise (R5, D-282) : envoie un tableau de
// messages au format Traccar (PositionData { position, device }) a la route
// /fichier-test de la fonction iot-ingestion, par lots de 500 au plus.
// Les positions recues par cette route sont toujours marquees simulees
// (qualite aberrante, motif position_simulee) : jamais melangees au reel.
//
// Usage :
//   SIGTB_PASSERELLE_FICHIER_TEST_CLE=<cle> node scripts/gps-fichier-test.mjs \
//     https://<adresse>/functions/v1/iot-ingestion <fichier.json>
// La cle n'est jamais affichee. Guide : docs/SIGTB_GPS_PASSERELLE_TRACCAR.md.
import { readFile, stat } from 'node:fs/promises';

const LOT_MAX = 500;
const FICHIER_OCTETS_MAX = 20 * 1024 * 1024;

const [base, fichier] = process.argv.slice(2);
const cle = process.env.SIGTB_PASSERELLE_FICHIER_TEST_CLE?.trim();
if (!base || !fichier) {
  console.error('Usage : node scripts/gps-fichier-test.mjs <url de iot-ingestion> <fichier.json>');
  process.exit(2);
}
if (!cle) {
  console.error('Variable SIGTB_PASSERELLE_FICHIER_TEST_CLE absente.');
  process.exit(2);
}
let url;
try {
  url = new URL(base.replace(/\/+$/, '') + '/fichier-test');
} catch {
  console.error('URL invalide.');
  process.exit(2);
}
if (url.search || url.username || url.password) {
  console.error("L'URL ne doit contenir ni parametre ni identifiant.");
  process.exit(2);
}

const taille = (await stat(fichier)).size;
if (taille > FICHIER_OCTETS_MAX) {
  console.error(`Fichier trop volumineux (${taille} octets, ${FICHIER_OCTETS_MAX} au plus).`);
  process.exit(2);
}
let messages;
try {
  messages = JSON.parse(await readFile(fichier, 'utf8'));
} catch {
  console.error('Fichier JSON illisible.');
  process.exit(2);
}
if (!Array.isArray(messages) || messages.length === 0) {
  console.error('Le fichier doit contenir un tableau non vide de messages Traccar.');
  process.exit(2);
}

const totaux = { acceptee: 0, deja_recue: 0, refusee: 0, terminal_inconnu: 0, terminal_inactif: 0, invalide: 0 };
for (let i = 0; i < messages.length; i += LOT_MAX) {
  const lot = messages.slice(i, i + LOT_MAX);
  const reponse = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-SIGTB-Passerelle': cle },
    body: JSON.stringify(lot),
  });
  const corps = await reponse.json().catch(() => ({}));
  if (!reponse.ok) {
    console.error(`Lot ${i / LOT_MAX + 1} : HTTP ${reponse.status} ${corps.erreur ?? ''}`.trim());
    process.exit(1);
  }
  for (const k of Object.keys(totaux)) totaux[k] += Number(corps[k] ?? 0);
}
console.log(`${messages.length} message(s) envoye(s) :`, totaux);
