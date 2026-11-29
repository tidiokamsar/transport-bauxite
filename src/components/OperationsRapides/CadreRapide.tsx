import { useMemo, useState, type ReactNode } from 'react';
import { Search, Truck } from 'lucide-react';
import { EnTetePage } from '../ui/EnTetePage';
import { classesBouton } from '../ui/classesBouton';
import { routeListe } from '../ui/routeur';
import { MessageErreur } from '../ui/Etats';
import { SansDonnees } from '../ui/Panneau';
import { BoutonScanner, type Trouve } from '../Scan/Scanner';
import { CHAMP_RAPIDE, CIBLE, VUE_SAISIES_RAPIDES } from './styles';

// Cadre commun des saisies rapides (lot S3, D-262 proposee) : une colonne,
// cibles de 48 px, action principale fixee en bas de l'ecran du telephone
// (au pouce), aucune fenetre. Le choix du camion est une liste de grosses
// cartes filtree par l'immatriculation, ou le scan de l'etiquette QR.

export const CadreRapide = ({ titre, sousTitre, children, action }: {
  titre: string;
  sousTitre: ReactNode;
  children: ReactNode;
  /** Bouton d'enregistrement : fixe en bas sur telephone, en fin de page au-dela. */
  action?: ReactNode;
}) => (
  <div className="mx-auto max-w-xl space-y-4 pb-2">
    <EnTetePage ariane={[{ libelle: 'Accueil', vers: '/' }, { libelle: 'Saisies rapides', vers: routeListe(VUE_SAISIES_RAPIDES) }, { libelle: titre }]}
      titre={titre} sousTitre={sousTitre} />
    {children}
    {action && (
      <div className="sticky bottom-0 z-10 -mx-4 border-t border-bordure bg-surface/95 px-4 py-3 shadow-[0_-4px_12px_-6px_rgba(24,23,22,0.12)] backdrop-blur sm:mx-0 sm:rounded-xl sm:border">
        {action}
      </div>
    )}
  </div>
);

/** Bloc numerote d'un ecran rapide (1. Camion, 2. Photo...). */
export const Bloc = ({ titre, children, aide }: { titre: string; children: ReactNode; aide?: ReactNode }) => (
  <section aria-label={titre} className="space-y-3 rounded-2xl border border-bordure bg-surface p-4 shadow-carte">
    <h2 className="text-base font-bold text-texte">{titre}</h2>
    {aide && <p className="-mt-2 text-sm text-texte-3">{aide}</p>}
    {children}
  </section>
);

export interface CamionPropose {
  id: string;
  registration: string;
  /** Ce que l'ecran fera pour ce camion (voyage du jour, etat). */
  detail?: string;
}

/**
 * Choix du camion : camion du contexte deja choisi (adresse ?camion=), sinon
 * cartes des camions concernes, filtre par immatriculation, scan QR.
 */
export const ChoixCamion = ({ camions, erreur, choisi, onChoisir, vide }: {
  camions: CamionPropose[] | null;
  erreur?: string;
  choisi: string;
  onChoisir: (id: string) => void;
  vide: string;
}) => {
  const [filtre, setFiltre] = useState('');
  const liste = useMemo(() => {
    const f = filtre.trim().toUpperCase().replace(/\s/g, '');
    return (camions ?? []).filter((c) => !f || c.registration.toUpperCase().replace(/\s/g, '').includes(f));
  }, [camions, filtre]);
  const actuel = (camions ?? []).find((c) => c.id === choisi);

  if (actuel) {
    return (
      <div className="flex items-center gap-3 rounded-xl bg-surface-2 p-3" data-camion-choisi={actuel.id}>
        <Truck className="h-6 w-6 shrink-0 text-texte-2" aria-hidden="true" />
        <span className="min-w-0 flex-1">
          <span className="block text-lg font-black text-texte">{actuel.registration}</span>
          {actuel.detail && <span className="block text-sm text-texte-3">{actuel.detail}</span>}
        </span>
        <button type="button" onClick={() => onChoisir('')} className={`${classesBouton('secondaire')} ${CIBLE}`}>Changer</button>
      </div>
    );
  }
  return (
    <div className="space-y-3">
      {erreur && <MessageErreur>{erreur}</MessageErreur>}
      <div className="flex gap-2">
        <label className="relative min-w-0 flex-1">
          <span className="sr-only">Immatriculation du camion</span>
          <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-texte-3" aria-hidden="true" />
          <input value={filtre} onChange={(e) => setFiltre(e.target.value)} placeholder="Immatriculation" autoCapitalize="characters"
            aria-label="Immatriculation du camion" className={`${CHAMP_RAPIDE} pl-9`} />
        </label>
        <BoutonScanner contexte="engin" acceptes={['engin']} libelle="Scanner" surTrouve={(t: Trouve) => onChoisir(t.id)} />
      </div>
      {camions === null ? <p role="status" className="text-sm text-texte-3">Chargement des camions…</p>
        : liste.length === 0 ? <SansDonnees message={filtre ? 'Aucun camion ne correspond' : vide} />
          : (
            <ul aria-label="Camions" className="space-y-2">
              {liste.slice(0, 30).map((c) => (
                <li key={c.id}>
                  <button type="button" onClick={() => onChoisir(c.id)}
                    className="flex min-h-[56px] w-full items-center gap-3 rounded-xl border border-bordure bg-surface px-3 py-2 text-left hover:bg-surface-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-action">
                    <Truck className="h-5 w-5 shrink-0 text-texte-3" aria-hidden="true" />
                    <span className="min-w-0 flex-1">
                      <span className="block font-bold text-texte">{c.registration}</span>
                      {c.detail && <span className="block text-xs text-texte-3">{c.detail}</span>}
                    </span>
                  </button>
                </li>
              ))}
            </ul>
          )}
      {liste.length > 30 && <p className="text-xs text-texte-3">30 premiers camions affichés : tapez l'immatriculation pour trouver les autres.</p>}
    </div>
  );
};
