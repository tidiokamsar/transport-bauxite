#!/usr/bin/env node
// Adaptateur de test sur fichier anonymise (R5, D-282) : envoie un tableau de
// messages au format Traccar (PositionData { position, device }) a la route
// /fichier-test de la fonction iot-ingestion, par lots de 500 messages et
// 900 000 octets au plus (Caddy refuse au-dela de 1 Mo ; revue R5, m9).
// Les positions recues par cette route sont toujours marquees simulees
// (qualite aberrante, motif position_simulee) : jamais melangees au reel.
// Le serveur n'accepte que des terminaux dont l'identifiant commence par
// TEST- (revue R5, M2) ; les autres sont refuses (terminal_non_test).
//
// Usage :
//   SIGTB_PASSERELLE_FICHIER_TEST_CLE=<cle> node scripts/gps-fichier-test.mjs \
//     https://<adresse>/functions/v1/iot-ingestion <fichier.json>
// La cle n'est jamais affichee. Guide : docs/SIGTB_GPS_PASSERELLE_TRACCAR.md.
import { readFile, stat } from 'node:fs/promises';

const LOT_MAX = 500;
const LOT_OCTETS_MAX = 900_000;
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

const nonTest = new Set(messages.map((m) => m?.device?.uniqueId).filter((u) => typeof u === 'string' && !/^TEST-/i.test(u)));
if (nonTest.size > 0) {
  console.error(`Attention : ${nonTest.size} terminal(aux) sans prefixe TEST- seront refuses par le serveur (terminal_non_test).`);
}

// Lots bornes en nombre et en octets ; un message seul trop gros arrete l'envoi.
const lots = [];
let courant = [];
let octets = 2;
for (const m of messages) {
  const taille = Buffer.byteLength(JSON.stringify(m)) + 1;
  if (taille + 2 > LOT_OCTETS_MAX) {
    console.error(`Message de ${taille} octets : au-dela de la limite d'un lot (${LOT_OCTETS_MAX}).`);
    process.exit(2);
  }
  if (courant.length > 0 && (courant.length >= LOT_MAX || octets + taille > LOT_OCTETS_MAX)) {
    lots.push(courant);
    courant = [];
    octets = 2;
  }
  courant.push(m);
  octets += taille;
}
if (courant.length > 0) lots.push(courant);

const totaux = { acceptee: 0, deja_recue: 0, refusee: 0, terminal_inconnu: 0, terminal_inactif: 0, invalide: 0 };
for (const [n, lot] of lots.entries()) {
  const reponse = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', 'X-SIGTB-Passerelle': cle },
    body: JSON.stringify(lot),
  });
  const corps = await reponse.json().catch(() => ({}));
  if (!reponse.ok) {
    console.error(`Lot ${n + 1} sur ${lots.length} : HTTP ${reponse.status} ${corps.erreur ?? ''}`.trim());
    process.exit(1);
  }
  for (const k of Object.keys(totaux)) totaux[k] += Number(corps[k] ?? 0);
}
console.log(`${messages.length} message(s) envoye(s) en ${lots.length} lot(s) :`, totaux);
