import { useEffect, useState } from 'react';
import { BOUTON_DANGER, BOUTON_PRINCIPAL, BOUTON_SECONDAIRE, Fenetre } from './Fenetre';
import { brancherConfirmationSortie } from './routeur';
import { brancherHoteConfirmation, demanderConfirmation, type DemandeConfirmation } from './confirmation';

// Hote unique de la boite de confirmation commune (lot T4) : affiche les
// demandes de demanderConfirmation (confirmation.ts) une a une, et sert la
// garde des changements non enregistres du routeur.

export const HoteConfirmation = () => {
  const [file, setFile] = useState<DemandeConfirmation[]>([]);
  useEffect(() => {
    brancherHoteConfirmation((d) => setFile((f) => [...f, d]));
    brancherConfirmationSortie((message) => demanderConfirmation({
      titre: 'Modifications non enregistrées', message, confirmer: 'Quitter', annuler: 'Rester', danger: true,
    }));
    return () => { brancherHoteConfirmation(null); brancherConfirmationSortie(null); };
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
          {!courante.information && <button type="button" onClick={() => repondre(false)} className={BOUTON_SECONDAIRE}>{courante.annuler ?? 'Annuler'}</button>}
          <button type="button" onClick={() => repondre(true)} className={courante.danger ? BOUTON_DANGER : BOUTON_PRINCIPAL}>{courante.confirmer ?? (courante.information ? 'Compris' : 'Confirmer')}</button>
        </>
      )}
    >
      <p className="text-sm text-stone-700">{courante.message}</p>
    </Fenetre>
  );
};
