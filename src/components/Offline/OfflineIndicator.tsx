import { useState, useEffect } from 'react';
import { Wifi, WifiOff, RefreshCw, AlertCircle, Clock, Send, X, Ban } from 'lucide-react';
import { offlineManager, OfflineTransaction, StatutFile } from '../../lib/offline';

// Libelles des etats de la file (D-154). Aucun etat ne dit « synchronise » :
// une operation confirmee par le serveur quitte la file.
const LIBELLES: Record<StatutFile, string> = {
  en_attente: 'En attente d\'envoi',
  envoye: 'Envoyée, accusé attendu',
  refuse: 'Refusée par le serveur',
  a_arbitrer: 'À arbitrer',
};

const icone = (status: StatutFile) => {
  switch (status) {
    case 'en_attente': return <Clock className="w-4 h-4 text-orange-600" />;
    case 'envoye': return <Send className="w-4 h-4 text-blue-600" />;
    case 'refuse': return <Ban className="w-4 h-4 text-red-600" />;
    case 'a_arbitrer': return <AlertCircle className="w-4 h-4 text-red-600" />;
  }
};

const depuis = (timestamp: number) => {
  const minutes = Math.floor((Date.now() - timestamp) / 60000);
  if (minutes < 1) return 'à l\'instant';
  if (minutes < 60) return `il y a ${minutes} min`;
  if (minutes < 1440) return `il y a ${Math.floor(minutes / 60)} h`;
  return `il y a ${Math.floor(minutes / 1440)} j`;
};

export default function OfflineIndicator() {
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
  const couleur = toutConfirme ? 'bg-green-600 hover:bg-green-700' : aTraiter > 0 ? 'bg-red-600 hover:bg-red-700' : 'bg-orange-600 hover:bg-orange-700';
  const libelle = !connexion.enLigne ? 'Hors ligne' : toutConfirme ? 'En ligne' : aTraiter > 0 ? 'Saisies à traiter' : 'Saisies non confirmées';

  const retirer = (t: OfflineTransaction) => {
    if (window.confirm(`Retirer cette saisie de la file ? Elle n'a pas été acceptée par le serveur (${LIBELLES[t.status]}).`)) {
      offlineManager.retirer(t.id);
    }
  };

  return (
    <div className="fixed bottom-4 right-4 z-50">
      <button
        type="button"
        onClick={() => setShowDetails(!showDetails)}
        aria-expanded={showDetails}
        className={`flex items-center gap-2 px-4 py-2 rounded-lg shadow-lg transition-all text-white ${couleur}`}
      >
        {connexion.enLigne ? <Wifi className="w-5 h-5" /> : <WifiOff className="w-5 h-5" />}
        <span className="font-medium">{libelle}</span>
        {status.total > 0 && (
          <span className="px-2 py-1 bg-white bg-opacity-20 rounded text-sm font-bold">{status.total}</span>
        )}
      </button>

      {showDetails && (
        <div className="absolute bottom-full right-0 mb-2 w-96 max-w-[calc(100vw-2rem)] bg-white rounded-lg shadow-2xl border border-gray-200 overflow-hidden">
          <div className={`px-4 py-3 text-white ${couleur.split(' ')[0]}`}>
            <div className="flex items-center justify-between">
              <span className="font-semibold">
                {fileActive ? 'Saisies non confirmées par le serveur' : (connexion.enLigne ? 'Connexion active' : 'Hors ligne')}
              </span>
              <button type="button" aria-label="Fermer" onClick={() => setShowDetails(false)} className="hover:bg-white hover:bg-opacity-20 rounded p-1">
                <X className="w-4 h-4" />
              </button>
            </div>
            <p className="text-sm opacity-90 mt-1">
              Une saisie n'est enregistrée qu'après l'accusé « accepté » du serveur ; elle quitte alors cette liste.
              {aTraiter > 0 && ' Les refus et les conflits à arbitrer restent affichés avec leur motif : aucune correction automatique.'}
            </p>
          </div>

          <div className="px-4 py-3 bg-gray-50 border-b border-gray-200">
            <div className="grid grid-cols-4 gap-2 text-center text-xs">
              <div><div className="text-xl font-bold text-orange-600">{status.enAttente}</div><div className="text-gray-600">En attente</div></div>
              <div><div className="text-xl font-bold text-blue-600">{status.envoye}</div><div className="text-gray-600">Envoyées</div></div>
              <div><div className="text-xl font-bold text-red-600">{status.refuse}</div><div className="text-gray-600">Refusées</div></div>
              <div><div className="text-xl font-bold text-red-700">{status.aArbitrer}</div><div className="text-gray-600">À arbitrer</div></div>
            </div>
            {status.confirmeesSession > 0 && (
              <p className="text-xs text-gray-600 mt-2 text-center">
                {status.confirmeesSession} saisie(s) acceptée(s) par le serveur depuis l'ouverture de la page.
              </p>
            )}
          </div>

          {connexion.enLigne && aEnvoyer > 0 && (
            <div className="px-4 py-3 border-b border-gray-200 bg-gray-50">
              <button
                type="button"
                onClick={() => { void offlineManager.syncQueue(); }}
                disabled={status.isSyncing}
                className="w-full flex items-center justify-center gap-2 px-3 py-2 bg-blue-600 text-white rounded hover:bg-blue-700 disabled:opacity-50 disabled:cursor-not-allowed"
              >
                <RefreshCw className={`w-4 h-4 ${status.isSyncing ? 'animate-spin' : ''}`} />
                <span className="text-sm font-medium">{status.isSyncing ? 'Envoi en cours' : 'Envoyer maintenant'}</span>
              </button>
            </div>
          )}

          <div className="max-h-96 overflow-y-auto">
            {queue.length === 0 ? (
              <div className="px-4 py-8 text-center text-gray-500">
                <p className="text-sm">Aucune saisie en file sur ce poste.</p>
              </div>
            ) : (
              <ul className="divide-y divide-gray-200">
                {queue.map((t) => (
                  <li key={t.id} className={`px-4 py-3 ${t.status === 'refuse' || t.status === 'a_arbitrer' ? 'bg-red-50' : ''}`}>
                    <div className="flex items-start justify-between gap-3">
                      <div className="flex-1 min-w-0">
                        <div className="flex items-center gap-2 mb-1">
                          {icone(t.status)}
                          <span className="font-medium text-sm text-gray-900">{t.fonction.replace(/_/g, ' ')}</span>
                        </div>
                        <p className="text-xs text-gray-600">{LIBELLES[t.status]} · saisie {depuis(t.timestamp)}</p>
                        <p className="text-xs text-gray-500 break-all">Identifiant client {t.clientId}</p>
                        {t.error && <p className="text-xs text-red-700 mt-1">{t.error}</p>}
                      </div>
                      {(t.status === 'refuse' || t.status === 'a_arbitrer') && (
                        <button type="button" onClick={() => retirer(t)} className="text-xs text-gray-700 underline whitespace-nowrap">
                          Retirer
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
  );
}
