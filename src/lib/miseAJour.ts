/**
 * Enregistrement du service worker et mise a jour proposee (T6-03, doc 22
 * section 6). La nouvelle version s'installe et attend ; elle ne prend la
 * main que sur demande de l'utilisateur (message SKIP_WAITING), puis la page
 * est rechargee a `controllerchange`. Aucun rechargement force : la garde de
 * sortie des formulaires (`beforeunload` de PageFormulaire) reste active au
 * moment du rechargement demande.
 */

type Ecouteur = (disponible: boolean) => void;

const ecouteurs = new Set<Ecouteur>();
let enAttente: ServiceWorker | null = null;
let rechargementDemande = false;

const signaler = (sw: ServiceWorker | null) => {
  enAttente = sw;
  ecouteurs.forEach((cb) => cb(sw !== null));
};

/** Motif d'attente avant rechargement, ou null si le rechargement est sans risque (fonction pure, testee). */
export function motifReportMiseAJour(etat: { envoye: number; enEnvoi: boolean }): string | null {
  if (etat.enEnvoi || etat.envoye > 0) {
    return 'Envoi de saisies en cours : rechargez quand les accusés du serveur sont reçus.';
  }
  return null;
}

export function onMiseAJour(cb: Ecouteur): () => void {
  ecouteurs.add(cb);
  cb(enAttente !== null);
  return () => { ecouteurs.delete(cb); };
}

/** Active la version en attente puis recharge la page (sur action explicite seulement). */
export function appliquerMiseAJour(): void {
  if (!enAttente) return;
  rechargementDemande = true;
  enAttente.postMessage({ type: 'SKIP_WAITING' });
}

const INTERVALLE_VERIFICATION_MS = 30 * 60_000;

/** Production seulement ; sans service worker l'application fonctionne en ligne comme avant. */
export function enregistrerServiceWorker(): void {
  if (!('serviceWorker' in navigator)) return;
  navigator.serviceWorker.addEventListener('controllerchange', () => {
    if (rechargementDemande) window.location.reload();
  });
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/sw.js').then((reg) => {
      if (reg.waiting && navigator.serviceWorker.controller) signaler(reg.waiting);
      reg.addEventListener('updatefound', () => {
        const nouveau = reg.installing;
        nouveau?.addEventListener('statechange', () => {
          // Premiere installation (aucun controleur) : rien a proposer.
          if (nouveau.state === 'installed' && navigator.serviceWorker.controller) signaler(nouveau);
        });
      });
      const verifier = () => { void reg.update().catch(() => undefined); };
      window.setInterval(verifier, INTERVALLE_VERIFICATION_MS);
      window.addEventListener('focus', verifier);
    }).catch(() => {
      // Echec silencieux : l'application reste utilisable en ligne.
    });
  });
}
