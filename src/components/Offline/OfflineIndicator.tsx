import { useState, useEffect } from 'react';
import { demanderConfirmation } from '../ui/confirmation';
import { Wifi, WifiOff, RefreshCw, AlertCircle, Clock, Send, X, Ban } from 'lucide-react';
import { offlineManager, ABANDON_PERMIS, type OfflineTransaction, type StatutFile } from '../../lib/offline';
import { routeListe } from '../ui/routeur';
import { VoyantReseau } from '../Layout/EtatReseau';

// Libelles des etats de la file (D-154). Aucun etat ne dit « synchronise » :
// une operation confirmee par le serveur quitte la file.
const LIBELLES: Record<StatutFile, string> = {
  en_attente: 'En attente d\'envoi',
  envoye: 'Envoyée, accusé attendu',
  refuse: 'Refusée par le serveur',
  a_arbitrer: 'À arbitrer',
  abandonne: 'Abandonnée',
  remplacee: 'Corrigée par une nouvelle saisie',
};

const icone = (status: StatutFile) => {
  switch (status) {
    case 'en_attente': return <Clock className="w-4 h-4 text-attention-texte" />;
    case 'envoye': return <Send className="w-4 h-4 text-info-texte" />;
    case 'refuse': return <Ban className="w-4 h-4 text-danger-texte" />;
    case 'a_arbitrer': return <AlertCircle className="w-4 h-4 text-danger-texte" />;
    case 'abandonne': return <X className="w-4 h-4 text-texte-3" />;
  }
};

const depuis = (timestamp: number) => {
  const minutes = Math.floor((Date.now() - timestamp) / 60000);
  if (minutes < 1) return 'à l\'instant';
  if (minutes < 60) return `il y a ${minutes} min`;
  if (minutes < 1440) return `il y a ${Math.floor(minutes / 60)} h`;
  return `il y a ${Math.floor(minutes / 1440)} j`;
};

/** JJ/MM HH:MM, heure locale du poste. */
const formaterCopie = (ms: number) => new Date(ms).toLocaleString('fr-FR', {
  day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit',
});

const LIBELLES_STOCKAGE: Record<string, string> = {
  indexeddb: 'IndexedDB',
  localstorage: 'stockage local de secours',
  memoire: 'mémoire seulement (perdue à la fermeture)',
  chargement: 'chargement',
};

/**
 * `entete` (shell, refonte visuelle) : le bouton de la file est pose dans
 * l'en-tete et son detail s'ouvre en dessous ; sans rien a signaler, le
 * voyant reseau prend sa place. `flottant` : bouton en bas a droite (ancien
 * rendu, conserve pour un usage hors shell).
 */
export default function OfflineIndicator({ variante = 'flottant' }: { variante?: 'flottant' | 'entete' }) {
  const enTete = variante === 'entete';
  const [connexion, setConnexion] = useState({ enLigne: navigator.onLine, fileActive: false });
  const [queue, setQueue] = useState<OfflineTransaction[]>([]);
  const [showDetails, setShowDetails] = useState(false);

  useEffect(() => {
    const unsubscribeConnection = offlineManager.onConnectionChange(setConnexion);
    const unsubscribeSync = offlineManager.onSyncUpdate(setQueue);
    void offlineManager.chargerListeBlanche();
    return () => {
      unsubscribeConnection();
      unsubscribeSync();
    };
  }, []);

  const status = offlineManager.getQueueStatus();
  const aEnvoyer = status.enAttente + status.envoye;
  const aTraiter = status.refuse + status.aArbitrer;
  // Le voyant suit la file reelle : une operation non confirmee reste visible
  // meme si le navigateur annonce « en ligne ».
  const fileActive = connexion.fileActive || status.fileActive;
  const toutConfirme = connexion.enLigne && !fileActive;
  // Teintes de la charte (refonte visuelle) : texte blanc AA sur chaque fond.
  const couleur = toutConfirme ? 'bg-menu-haut hover:bg-menu-survol' : aTraiter > 0 ? 'bg-danger hover:bg-danger-survol' : 'bg-action hover:bg-action-survol';
  const libelle = !connexion.enLigne ? 'Hors ligne' : toutConfirme ? 'En ligne' : aTraiter > 0 ? 'Saisies à traiter' : 'Saisies non confirmées';

  const diag = offlineManager.diagnostic();
  // Abandon trace (T6-07) : jamais de suppression ; la saisie reste visible
  // dans la page « Saisies hors connexion ».
  const abandonner = async (t: OfflineTransaction) => {
    if (await demanderConfirmation({ titre: 'Abandonner la saisie', message: `Abandonner cette saisie ? Elle n'a pas été acceptée par le serveur (${LIBELLES[t.status]}) et ne sera jamais envoyée. Elle reste tracée sur ce poste (page « Saisies hors connexion »).`, confirmer: 'Abandonner', danger: true })) {
      const r = await offlineManager.abandonner(t.id);
      if (!r.ok) void demanderConfirmation({ titre: 'Abandon impossible', message: r.motif, information: true });
    }
  };

  return (
    <>
    {!connexion.enLigne && (
      <div className="fixed left-1/2 top-[4.5rem] z-50 flex w-[min(42rem,calc(100vw-2rem))] -translate-x-1/2 flex-col gap-2">
        {!connexion.enLigne && (
          <div role="status" data-testid="bandeau-hors-ligne" className="rounded-lg border border-attention-point/60 bg-attention-doux px-4 py-2 text-sm text-attention-texte shadow-flottant">
            <strong>Hors connexion.</strong>{' '}
            {diag.dernierContact
              ? <>Données du {formaterCopie(diag.dernierContact)} au plus tard (dernier contact avec le serveur) : elles ne sont pas actualisées.</>
              : <>Aucune donnée reçue du serveur depuis l'ouverture de cette page.</>}
            {' '}Seules les saisies de fiches et les déclarations terrain sont mises en file ; les décisions exigent une connexion.
          </div>
        )}
      </div>
    )}
    {/* Bouton de la file : seulement quand il y a quelque chose a dire (hors
        connexion, saisies en file) ; sinon, dans l'en-tete, le voyant reseau. */}
    {enTete && toutConfirme && status.total === 0 && !showDetails && <VoyantReseau />}
    {(!toutConfirme || status.total > 0 || showDetails) && (
    <div className={enTete ? 'relative' : 'fixed bottom-4 right-4 z-50'}>
      <button
        type="button"
        onClick={() => setShowDetails(!showDetails)}
        aria-expanded={showDetails}
        className={`flex items-center gap-2 text-white transition-colors ${enTete ? 'min-h-10 rounded-md px-2.5 py-1.5 text-sm' : 'min-h-11 rounded-lg px-4 py-2 shadow-flottant'} ${couleur}`}
      >
        {connexion.enLigne ? <Wifi className="w-5 h-5" /> : <WifiOff className="w-5 h-5" />}
        <span className={`font-medium ${enTete ? 'hidden lg:inline' : ''}`}>{libelle}</span>
        {enTete && <span className="sr-only lg:hidden">{libelle}</span>}
        {status.total > 0 && (
          <span className="rounded bg-white/20 px-1.5 py-0.5 text-sm font-bold tabular-nums">{status.total}</span>
        )}
      </button>

      {showDetails && (
        <div className={`absolute right-0 z-50 w-96 max-w-[calc(100vw-1rem)] overflow-hidden rounded-lg border border-bordure bg-surface text-texte shadow-flottant ${enTete ? 'top-full mt-2' : 'bottom-full mb-2'}`}>
          <div className={`px-4 py-3 text-white ${couleur.split(' ')[0]}`}>
            <div className="flex items-center justify-between">
              <span className="font-semibold">
                {fileActive ? 'Saisies non confirmées par le serveur' : (connexion.enLigne ? 'Connexion active' : 'Hors ligne')}
              </span>
              <button type="button" aria-label="Fermer" onClick={() => setShowDetails(false)} className="hover:bg-surface hover:bg-opacity-20 rounded p-1">
                <X className="w-4 h-4" />
              </button>
            </div>
            <p className="text-sm opacity-90 mt-1">
              Une saisie n'est enregistrée qu'après l'accusé « accepté » du serveur ; elle quitte alors cette liste.
              {aTraiter > 0 && ' Les refus et les conflits à arbitrer restent affichés avec leur motif : aucune correction automatique.'}
              {' '}À la déconnexion, les saisies non envoyées restent sur ce poste et partiront à votre prochaine connexion.
            </p>
          </div>

          <div className="px-4 py-3 bg-surface-2 border-b border-bordure">
            <div className="grid grid-cols-4 gap-2 text-center text-xs">
              <div><div className="text-xl font-bold text-attention-texte">{status.enAttente}</div><div className="text-texte-2">En attente</div></div>
              <div><div className="text-xl font-bold text-info-texte">{status.envoye}</div><div className="text-texte-2">Envoyées</div></div>
              <div><div className="text-xl font-bold text-danger-texte">{status.refuse}</div><div className="text-texte-2">Refusées</div></div>
              <div><div className="text-xl font-bold text-danger-texte">{status.aArbitrer}</div><div className="text-texte-2">À arbitrer</div></div>
            </div>
            <dl className="mt-2 grid grid-cols-2 gap-x-2 text-xs text-texte-2" data-testid="diagnostic-file">
              <dt>Dernière synchronisation</dt>
              <dd className="text-right">{diag.derniereSynchro ? formaterCopie(diag.derniereSynchro) : 'aucune sur ce poste'}</dd>
              <dt>Stockage de la file</dt>
              <dd className="text-right">{LIBELLES_STOCKAGE[diag.stockage] ?? diag.stockage}</dd>
            </dl>
            {diag.autresComptes > 0 && (
              <p className="text-xs text-texte-2 mt-2">
                {diag.autresComptes} saisie(s) non envoyée(s) d'un autre compte restent sur ce poste ; elles partiront à la reconnexion de ce compte.
              </p>
            )}
            {status.confirmeesSession > 0 && (
              <p className="text-xs text-texte-2 mt-2 text-center">
                {status.confirmeesSession} saisie(s) acceptée(s) par le serveur depuis l'ouverture de la page.
              </p>
            )}
          </div>

          {connexion.enLigne && aEnvoyer > 0 && (
            <div className="px-4 py-3 border-b border-bordure bg-surface-2">
              <button
                type="button"
                onClick={() => { void offlineManager.syncQueue(); }}
                disabled={status.isSyncing}
                className="w-full flex items-center justify-center gap-2 px-3 py-2 bg-action text-action-texte rounded-md hover:bg-action-survol disabled:opacity-50 disabled:cursor-not-allowed"
              >
                <RefreshCw className={`w-4 h-4 ${status.isSyncing ? 'animate-spin' : ''}`} />
                <span className="text-sm font-medium">{status.isSyncing ? 'Envoi en cours' : 'Envoyer maintenant'}</span>
              </button>
            </div>
          )}

          <div className="px-4 py-2 border-b border-bordure text-sm">
            <a href={routeListe('saisies-hors-ligne')} onClick={() => setShowDetails(false)} className="font-medium text-lien underline">
              Voir toutes mes saisies hors connexion
            </a>
            {status.abandonnees > 0 && <span className="text-xs text-texte-2"> ({status.abandonnees} abandonnée(s), conservées)</span>}
          </div>

          <div className="max-h-96 overflow-y-auto">
            {queue.length === 0 ? (
              <div className="px-4 py-8 text-center text-texte-3">
                <p className="text-sm">Aucune saisie en file sur ce poste.</p>
              </div>
            ) : (
              <ul className="divide-y divide-bordure">
                {queue.map((t) => (
                  <li key={t.id} className={`px-4 py-3 ${t.status === 'refuse' || t.status === 'a_arbitrer' ? 'bg-danger-doux' : ''}`}>
                    <div className="flex items-start justify-between gap-3">
                      <div className="flex-1 min-w-0">
                        <div className="flex items-center gap-2 mb-1">
                          {icone(t.status)}
                          <span className="font-medium text-sm text-texte">{t.fonction.replace(/_/g, ' ')}</span>
                        </div>
                        <p className="text-xs text-texte-2">{LIBELLES[t.status]} · saisie {depuis(t.timestamp)}</p>
                        <p className="text-xs text-texte-3 break-all">Identifiant client {t.clientId}</p>
                        {t.error && <p className="text-xs text-danger-texte mt-1">{t.error}</p>}
                      </div>
                      {(t.status === 'refuse' || t.status === 'a_arbitrer') && ABANDON_PERMIS.includes(t.status) && (
                        <button type="button" onClick={() => { void abandonner(t); }} className="text-xs text-texte-2 underline whitespace-nowrap">
                          Abandonner
                        </button>
                      )}
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      )}
    </div>
    )}
    </>
  );
}
