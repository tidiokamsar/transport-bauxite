/*
 * Service worker SIGTB (D-154, etendu par T6-02 et T6-03, TD-06 : maison,
 * sans dependance).
 *
 * - Precache versionne : `vite build` remplace VERSION et PRECACHE ci-dessous
 *   par la liste des fichiers du build et leur empreinte (plugin
 *   `precacheServiceWorker` de vite.config.ts, src/lib/precacheSw.ts). Une
 *   navigation hors ligne vers une page jamais ouverte est servie par la
 *   coquille precachee, avec tous ses morceaux charges en differe.
 * - Navigation : reseau d'abord (4 s), coquille precachee en secours. La
 *   coquille en cache n'est jamais remplacee par une version plus recente
 *   que ses fichiers : elle reste coherente avec son precache.
 * - /assets/ (empreintes, immuables) : cache d'abord.
 * - /aide/ : copie servie, mise a jour en arriere-plan.
 * - /ocr/ (moteur OCR, D-243) : hors precache ; cache d'abord, copie a la
 *   premiere lecture d'un ticket (fichiers lies a la version de tesseract.js).
 * - JAMAIS mis en cache : /rest/, /auth/, /storage/, /functions/,
 *   /realtime/, /pg/, /graphql/, toute requete autre que GET et toute autre
 *   origine (dont les tuiles de carte, politique OSMF). Les donnees ne sont
 *   jamais servies depuis le cache ; les saisies hors ligne passent par la
 *   file de l'application (src/lib/offline.ts, IndexedDB).
 * - Mise a jour : la nouvelle version s'installe et ATTEND. L'application
 *   propose « Recharger » ; seul le message SKIP_WAITING de l'utilisateur la
 *   fait passer active. Jamais de rechargement force pendant une saisie.
 */
const VERSION = 'dev'; // remplace au build
const PRECACHE = []; // remplace au build

const PREFIXE = 'sigtb-coquille-';
const CACHE = PREFIXE + VERSION;
const CACHE_AIDE = 'sigtb-aide';
const CACHE_OCR = 'sigtb-ocr';
const CACHE_VERSIONS = 'sigtb-versions';
// telechargements : APK servi par le serveur, jamais intercepte ni mis en cache (D-207).
const EXCLUS = /^\/(rest|auth|storage|functions|realtime|pg|graphql|telechargements)\//;
const DELAI_NAVIGATION_MS = 4000;

self.addEventListener('install', (event) => {
  // Mise a jour silencieuse et automatique (D-261, decision du proprietaire
  // du 2026-12-03, remplaçant T6-03 pour l'application web) : le nouveau
  // service worker prend le controle des qu'il est installe ; la page se
  // recharge toute seule (controllerchange, lib/miseAJour). Les saisies du
  // terrain restent protegees : hors ligne il n'y a pas de detection de mise
  // a jour, et les saisies en cours persistent dans la file locale.
  event.waitUntil(self.skipWaiting().then(() => {
    const fichiers = PRECACHE.length > 0 ? PRECACHE : ['/', '/favicon.svg', '/manifest.webmanifest'];
    return caches.open(CACHE).then((c) => c.addAll(fichiers));
  }));
});

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting();
  if (event.data && event.data.type === 'VERSION' && event.ports && event.ports[0]) {
    event.ports[0].postMessage({ version: VERSION, fichiers: PRECACHE.length });
  }
});

// Conserve la version courante et la precedente : un onglet encore ouvert
// sur l'ancienne version trouve ses morceaux charges en differe.
async function nettoyer() {
  const registre = await caches.open(CACHE_VERSIONS);
  const lu = await registre.match('/__versions');
  const anciennes = lu ? await lu.json().catch(() => []) : [];
  const precedente = Array.isArray(anciennes) ? anciennes.find((v) => v !== CACHE) : undefined;
  const garder = [CACHE, precedente].filter(Boolean);
  await registre.put('/__versions', new Response(JSON.stringify(garder), { headers: { 'content-type': 'application/json' } }));
  const cles = await caches.keys();
  await Promise.all(cles.filter((k) => k.startsWith(PREFIXE) && !garder.includes(k)).map((k) => caches.delete(k)));
}

self.addEventListener('activate', (event) => {
  event.waitUntil(nettoyer().then(() => self.clients.claim()));
});

function reseauAvecDelai(req, delaiMs) {
  return new Promise((ok, ko) => {
    const minuteur = setTimeout(() => ko(new Error('delai')), delaiMs);
    fetch(req).then((rep) => { clearTimeout(minuteur); ok(rep); }, (e) => { clearTimeout(minuteur); ko(e); });
  });
}

async function coquille() {
  const cache = await caches.open(CACHE);
  return (await cache.match('/')) || (await cache.match('/index.html')) || (await caches.match('/')) || Response.error();
}

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || EXCLUS.test(url.pathname)) return;
  if (url.pathname === '/sw.js') return;

  if (req.mode === 'navigate') {
    // Reseau d'abord : la version deployee prime ; la coquille ne sert qu'hors ligne ou serveur muet.
    event.respondWith(reseauAvecDelai(req, DELAI_NAVIGATION_MS).catch(() => coquille()));
    return;
  }

  if (url.pathname.startsWith('/assets/')) {
    // Fichiers a empreinte, immuables : la reponse precachee convient quel que
    // soit l'en-tete Vary (un script module est demande avec Origin, la
    // reponse precachee ne l'avait pas ; constat du lot R0, 2026-12-06).
    event.respondWith(
      caches.match(req, { ignoreVary: true }).then((trouve) => trouve || fetch(req).then((rep) => {
        if (rep.ok) { const copie = rep.clone(); void caches.open(CACHE).then((c) => c.put(req, copie)); }
        return rep;
      })),
    );
    return;
  }

  if (url.pathname.startsWith('/aide/')) {
    event.respondWith(caches.open(CACHE_AIDE).then(async (cache) => {
      const trouve = await cache.match(req);
      const reseau = fetch(req).then((rep) => { if (rep.ok) void cache.put(req, rep.clone()); return rep; });
      if (trouve) { reseau.catch(() => undefined); return trouve; }
      return reseau;
    }));
    return;
  }

  if (url.pathname.startsWith('/ocr/')) {
    event.respondWith(caches.open(CACHE_OCR).then(async (cache) => {
      const trouve = await cache.match(req);
      if (trouve) return trouve;
      const rep = await fetch(req);
      if (rep.ok) void cache.put(req, rep.clone());
      return rep;
    }));
    return;
  }

  if (PRECACHE.includes(url.pathname)) {
    event.respondWith(caches.match(req).then((trouve) => trouve || fetch(req)));
  }
});
