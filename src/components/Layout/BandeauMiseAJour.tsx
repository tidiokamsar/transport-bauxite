import { useEffect, useState } from 'react';
import { RefreshCw, Sparkles } from 'lucide-react';
import { appliquerMiseAJour, motifReportMiseAJour, onMiseAJour } from '../../lib/miseAJour';
import { offlineManager } from '../../lib/offline';
import { versionAffichee } from '../../lib/versionAffichee';
import { gardeActive } from '../ui/routeur';
import { classesBouton } from '../ui/classesBouton';

// Bandeau « Nouvelle version disponible » du shell (refonte visuelle,
// T6-03) : pleine largeur sous l'en-tete, toujours visible tant que la
// version en attente n'est pas installee. Jamais de rechargement force :
// - envoi de saisies en cours : bouton desactive, motif affiche ;
// - saisie non enregistree ouverte (garde de sortie du routeur) : le
//   rechargement est refuse avec la raison, la saisie reste a l'ecran.
// Le service worker n'active la nouvelle version qu'a SKIP_WAITING.

export const BandeauMiseAJour = () => {
  const [disponible, setDisponible] = useState(false);
  const [refus, setRefus] = useState('');
  const [, setFile] = useState(0);
  useEffect(() => onMiseAJour(setDisponible), []);
  useEffect(() => offlineManager.onSyncUpdate(() => setFile((n) => n + 1)), []);
  if (!disponible) return null;
  const status = offlineManager.getQueueStatus();
  const motifReport = motifReportMiseAJour({ envoye: status.envoye, enEnvoi: status.isSyncing });

  const recharger = () => {
    if (gardeActive()) {
      setRefus('Une saisie non enregistrée est ouverte : enregistrez-la ou annulez-la, puis rechargez.');
      return;
    }
    setRefus('');
    appliquerMiseAJour();
  };

  return (
    <div role="status" data-testid="bandeau-mise-a-jour"
      className="flex flex-wrap items-center gap-x-4 gap-y-2 border-b border-action/30 bg-action-doux px-4 py-2.5 text-sm text-action-doux-texte sm:px-6">
      <Sparkles className="h-5 w-5 shrink-0" aria-hidden="true" />
      <p className="min-w-0 flex-1">
        <strong className="font-semibold">Nouvelle version disponible.</strong>{' '}
        Version actuelle : {versionAffichee().court}. {refus || motifReport || 'Enregistrez vos saisies en cours, puis rechargez pour l\'installer.'}
      </p>
      <button type="button" onClick={recharger} disabled={motifReport !== null} className={classesBouton('principal', 'sm')}>
        <RefreshCw className="h-4 w-4" aria-hidden="true" /> Recharger
      </button>
    </div>
  );
};
