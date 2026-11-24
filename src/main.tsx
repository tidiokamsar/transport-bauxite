import { StrictMode } from 'react';
import { createRoot } from 'react-dom/client';
import App from './App.tsx';
import { rechargerApresEchecModule } from './lib/rechargementModule';
import { enregistrerServiceWorker } from './lib/miseAJour';
import { initialiserTheme } from './lib/theme';
import './index.css';

// Un onglet ouvert avant un deploiement peut demander un fichier de l'ancienne
// version : la page est rechargee une fois pour prendre la version servie.
// Hors connexion, pas de rechargement : il viderait la page sans la recharger (T6).
window.addEventListener('vite:preloadError', (evenement) => {
  if (navigator.onLine && rechargerApresEchecModule(window.sessionStorage, Date.now(), () => window.location.reload())) {
    evenement.preventDefault();
  }
});

// Coquille hors ligne (D-154, T6-02) : en production seulement, jamais de
// donnees en cache ; mise a jour proposee, jamais imposee (T6-03).
if (import.meta.env.PROD) enregistrerServiceWorker();

// Theme (D-252) : applique avant le premier rendu, sans eclair clair.
initialiserTheme();

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>
);
