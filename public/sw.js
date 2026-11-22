/*
 * Service worker SIGTB (D-154) : coquille hors ligne seulement.
 *
 * - Mis en cache : la page d'accueil (reseau d'abord, copie en secours pour
 *   ouvrir l'application sans reseau) et les fichiers statiques empreintes
 *   de /assets/ (immuables).
 * - JAMAIS mis en cache : /rest/, /auth/, /storage/, /functions/, /realtime/
 *   et toute requete autre que GET ou d'une autre origine. Les donnees ne
 *   sont jamais servies depuis le cache comme actuelles ; les saisies hors
 *   ligne passent par la file de l'application (src/lib/offline.ts).
 */
const CACHE = 'sigtb-coquille-v1';
const COQUILLE = ['/', '/favicon.svg', '/manifest.webmanifest'];
const EXCLUS = /^\/(rest|auth|storage|functions|realtime|graphql)\//;

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(COQUILLE)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((cles) => Promise.all(cles.filter((k) => k !== CACHE).map((k) => caches.delete(k))))
      .then(() => self.clients.claim()),
  );
});

self.addEventListener('fetch', (event) => {
  const req = event.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);
  if (url.origin !== self.location.origin || EXCLUS.test(url.pathname)) return;

  if (req.mode === 'navigate') {
    // Reseau d'abord : la version deployee prime ; la copie ne sert qu'hors ligne.
    event.respondWith(
      fetch(req)
        .then((rep) => {
          if (rep.ok) { const copie = rep.clone(); void caches.open(CACHE).then((c) => c.put('/', copie)); }
          return rep;
        })
        .catch(() => caches.match('/').then((r) => r || Response.error())),
    );
    return;
  }

  if (url.pathname.startsWith('/assets/')) {
    event.respondWith(
      caches.match(req).then((trouve) => trouve || fetch(req).then((rep) => {
        if (rep.ok) { const copie = rep.clone(); void caches.open(CACHE).then((c) => c.put(req, copie)); }
        return rep;
      })),
    );
  }
});
