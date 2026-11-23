import { useEffect, useState } from 'react';
import { BOUTON_DANGER, BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, Fenetre } from './Fenetre';
import { brancherConfirmationSortie } from './routeur';

// Boite de confirmation commune (lot T4, doc 20 section 2.5) : remplace
// window.confirm. Reservee aux confirmations simples sans saisie ; toute
// decision metier avec motif, controle ou consequence financiere est une
// page d'action (PageAction). Un seul hote, monte par l'application.

export interface OptionsConfirmation {
  titre?: string;
  message: string;
  confirmer?: string;
  annuler?: string;
  /** Action irreversible ou destructive : bouton rouge. */
  danger?: boolean;
}

interface Demande extends OptionsConfirmation { repondre: (ok: boolean) => void }

let afficher: ((d: Demande) => void) | null = null;

/**
 * Demande une confirmation ; resolue a true si l'utilisateur confirme.
 * Sans hote monte (tests unitaires), la reponse est false : rien n'est
 * execute sans accord explicite.
 */
export const demanderConfirmation = (options: OptionsConfirmation): Promise<boolean> =>
  new Promise((resolve) => {
    if (!afficher) { resolve(false); return; }
    afficher({ ...options, repondre: resolve });
  });

export const HoteConfirmation = () => {
  const [file, setFile] = useState<Demande[]>([]);
  useEffect(() => {
    afficher = (d) => setFile((f) => [...f, d]);
    brancherConfirmationSortie((message) => demanderConfirmation({
      titre: 'Modifications non enregistrées', message, confirmer: 'Quitter', annuler: 'Rester', danger: true,
    }));
    return () => { afficher = null; brancherConfirmationSortie(null); };
  }, []);
  const courante = file[0];
  if (!courante) return null;
  const repondre = (ok: boolean) => {
    courante.repondre(ok);
    setFile((f) => f.slice(1));
  };
  return (
    <Fenetre
      titre={courante.titre ?? 'Confirmation'}
      onFermer={() => repondre(false)}
      largeur="max-w-md"
      zClasse="z-[2100]"
      pied={(
        <>
          <button type="button" onClick={() => repondre(false)} className={BOUTON_SECONDAIRE}>{courante.annuler ?? 'Annuler'}</button>
          <button type="button" onClick={() => repondre(true)} className={courante.danger ? BOUTON_DANGER : BOUTON_PRINCIPAL}>{courante.confirmer ?? 'Confirmer'}</button>
        </>
      )}
    >
      <p className="text-sm text-stone-700">{courante.message}</p>
    </Fenetre>
  );
};
