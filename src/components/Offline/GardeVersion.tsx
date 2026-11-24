import { useEffect, useState } from 'react';
import { RefreshCw, ShieldAlert } from 'lucide-react';
import { controlerVersionApplication, etatHorsLigne } from '../../lib/offline';
import { appliquerMiseAJour, onMiseAJour } from '../../lib/miseAJour';
import { VERSION_PWA, onRefusVersion, type RefusVersion } from '../../lib/versionApplication';
import { TelechargementAndroid } from '../Auth/TelechargementAndroid';
import { classesBouton } from '../ui/classesBouton';
import { useAuth } from '../../contexts/AuthContext';
import { useRoute } from '../ui/routeur';

// Ecran bloquant « Mettre a jour » (D-210, doc 22 section 6.4). Affiche quand
// le serveur refuse la version de l'application : au controle periodique
// (`verifier_version_application`) ou au refus d'un envoi de la file
// (`version_application_refusee`). Rien n'est perdu : les saisies non
// envoyees restent sur le poste et partiront apres la mise a jour. Sans
// version minimale fixee par l'administrateur, cet ecran n'apparait jamais.
// L'administrateur n'est pas bloque sur l'ecran des versions minimales : il
// doit pouvoir corriger un minimum (le serveur refuse deja un minimum web
// superieur a sa propre version).

const INTERVALLE_CONTROLE_MS = 30 * 60_000;

export const GardeVersion = () => {
  const { profile } = useAuth();
  const route = useRoute();
  const [refus, setRefus] = useState<RefusVersion | null>(null);
  const [nouvelleVersion, setNouvelleVersion] = useState(false);
  const [verification, setVerification] = useState(false);

  useEffect(() => onRefusVersion(setRefus), []);
  useEffect(() => onMiseAJour(setNouvelleVersion), []);
  useEffect(() => {
    const controler = () => { if (navigator.onLine) void controlerVersionApplication(); };
    controler();
    const minuterie = window.setInterval(controler, INTERVALLE_CONTROLE_MS);
    window.addEventListener('focus', controler);
    return () => { window.clearInterval(minuterie); window.removeEventListener('focus', controler); };
  }, []);

  if (!refus) return null;
  if (profile?.role === 'admin' && route.vue === 'versions-application') return null;
  const file = etatHorsLigne();

  const verifier = async () => {
    setVerification(true);
    try { await controlerVersionApplication(); } finally { setVerification(false); }
  };

  return (
    <div className="fixed inset-0 z-[100] flex items-center justify-center overflow-y-auto bg-black/60 p-4">
      <div role="alertdialog" aria-modal="true" aria-labelledby="garde-version-titre" aria-describedby="garde-version-motif"
        data-testid="garde-version" className="w-full max-w-lg rounded-2xl bg-surface p-6 shadow-xl">
        <h2 id="garde-version-titre" className="flex items-center gap-2 text-xl font-black text-texte">
          <ShieldAlert className="h-6 w-6 text-danger-texte" aria-hidden="true" /> Mettre à jour l'application
        </h2>
        <p id="garde-version-motif" className="mt-3 text-sm text-texte-2">{refus.motif}</p>
        <dl className="mt-3 grid grid-cols-2 gap-2 text-sm">
          <dt className="text-texte-3">Version de cette application</dt><dd className="font-mono font-semibold">{VERSION_PWA}</dd>
          <dt className="text-texte-3">Version minimale exigée</dt><dd className="font-mono font-semibold">{refus.versionMinimale ?? 'fixée par le serveur'}</dd>
        </dl>
        <p className="mt-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">
          {file.enAttente + file.refuse + file.aArbitrer > 0
            ? `${file.enAttente} saisie(s) en attente et ${file.refuse + file.aArbitrer} à traiter restent enregistrées sur ce poste : elles ne sont pas perdues et partiront après la mise à jour.`
            : 'Aucune saisie en attente sur ce poste.'}
          {' '}Aucune saisie n'est envoyée tant que l'application n'est pas à jour.
        </p>
        <div className="mt-4 flex flex-wrap gap-2">
          {nouvelleVersion ? (
            <button type="button" onClick={appliquerMiseAJour} className={classesBouton('principal')}>
              <RefreshCw className="h-4 w-4" aria-hidden="true" /> Installer la nouvelle version
            </button>
          ) : (
            <button type="button" onClick={() => window.location.reload()} className={classesBouton('principal')}>
              <RefreshCw className="h-4 w-4" aria-hidden="true" /> Recharger l'application
            </button>
          )}
          <button type="button" onClick={() => { void verifier(); }} disabled={verification} className={classesBouton('secondaire')}>
            {verification ? 'Vérification…' : 'Vérifier à nouveau'}
          </button>
        </div>
        <p className="mt-4 text-xs text-texte-3">Tablette avec l'application Android de terrain : installer la dernière version ci-dessous.</p>
        <TelechargementAndroid />
      </div>
    </div>
  );
};
