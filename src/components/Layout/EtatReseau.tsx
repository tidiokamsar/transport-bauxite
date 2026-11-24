import { useEffect, useState } from 'react';
import { CloudOff, Signal, UploadCloud, Wifi } from 'lucide-react';
import { offlineManager } from '../../lib/offline';
import { etatReseau, type NiveauReseau } from '../../lib/etatReseau';
import { routeListe } from '../ui/routeur';

// Voyant reseau de l'en-tete (refonte visuelle) : en ligne, reseau lent
// (si le navigateur le signale), saisies en attente, hors connexion. Lien
// vers « Saisies hors connexion » ; le detail de la file reste dans le
// bouton flottant (OfflineIndicator).

interface ConnexionNavigateur { effectiveType?: string; saveData?: boolean; addEventListener?: (t: string, f: () => void) => void; removeEventListener?: (t: string, f: () => void) => void }
const connexionNavigateur = () => (navigator as Navigator & { connection?: ConnexionNavigateur }).connection;

const STYLES: Record<NiveauReseau, { classes: string; point: string; Icone: typeof Wifi }> = {
  en_ligne: { classes: 'text-succes-texte', point: 'bg-succes-point', Icone: Wifi },
  lent: { classes: 'text-attention-texte', point: 'bg-attention-point', Icone: Signal },
  file: { classes: 'text-attention-texte', point: 'bg-attention-point', Icone: UploadCloud },
  hors_ligne: { classes: 'text-danger-texte', point: 'bg-danger-point', Icone: CloudOff },
};

const useEtatReseau = () => {
  const [connexion, setConnexion] = useState({ enLigne: navigator.onLine, fileActive: false });
  const [debit, setDebit] = useState(() => ({ type: connexionNavigateur()?.effectiveType ?? null, economie: connexionNavigateur()?.saveData ?? null }));
  useEffect(() => offlineManager.onConnectionChange(setConnexion), []);
  useEffect(() => {
    const c = connexionNavigateur();
    if (!c?.addEventListener) return undefined;
    const suivre = () => setDebit({ type: c.effectiveType ?? null, economie: c.saveData ?? null });
    c.addEventListener('change', suivre);
    return () => c.removeEventListener?.('change', suivre);
  }, []);
  const fileActive = connexion.fileActive || offlineManager.getQueueStatus().fileActive;
  return etatReseau({ enLigne: connexion.enLigne, fileActive, typeEffectif: debit.type, economieDonnees: debit.economie });
};

export const VoyantReseau = () => {
  const etat = useEtatReseau();
  const { classes, point, Icone } = STYLES[etat.niveau];
  return (
    <a
      href={routeListe('saisies-hors-ligne')}
      title={etat.detail}
      aria-label={`État du réseau : ${etat.libelle}`}
      data-testid="voyant-reseau"
      data-niveau={etat.niveau}
      className={`inline-flex min-h-10 min-w-10 items-center justify-center gap-2 rounded-md px-2 text-sm font-semibold hover:bg-surface-2 sm:border sm:border-bordure lg:px-3 ${classes}`}
    >
      <span className="relative flex h-2.5 w-2.5 shrink-0" aria-hidden="true">
        {etat.niveau !== 'en_ligne' && <span className={`absolute inline-flex h-full w-full rounded-full opacity-60 motion-safe:animate-ping ${point}`} />}
        <span className={`relative inline-flex h-2.5 w-2.5 rounded-full ${point}`} />
      </span>
      <Icone className="hidden h-4 w-4 xl:block" aria-hidden="true" />
      <span className="hidden whitespace-nowrap lg:inline">{etat.libelle}</span>
    </a>
  );
};
