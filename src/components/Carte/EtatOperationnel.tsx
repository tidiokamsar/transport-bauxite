import { Puce } from '../ui/Panneau';
import { TEINTES_ETAT_OPERATIONNEL, formaterDepuis, libelleEtatOperationnel, libelleMotifEtat } from './etats';

// Etat operationnel calcule par le serveur (D-277) : puce, motif et heure
// « depuis ». Un etat absent s'affiche « Sans données » ; une heure inconnue
// n'est jamais remplacee par l'heure courante. Ce n'est jamais le statut
// administratif de la flotte (vehicles.status), affiche a part.

export const PuceEtatOperationnel = ({ etat }: { etat: string | null | undefined }) => (
  <Puce teinte={(etat && TEINTES_ETAT_OPERATIONNEL[etat]) || 'gris'}>{libelleEtatOperationnel(etat)}</Puce>
);

export const EtatOperationnelDetaille = ({ etat, depuis, motif }: {
  etat: string | null | undefined;
  depuis?: string | null;
  motif?: string | null;
}) => {
  const libelleMotif = libelleMotifEtat(motif);
  return (
    <span className="inline-flex flex-col items-start gap-0.5">
      <PuceEtatOperationnel etat={etat} />
      {libelleMotif && <span className="text-xs text-texte-3">{libelleMotif}</span>}
      {depuis && <span className="text-xs text-texte-3">depuis le {formaterDepuis(depuis)}</span>}
    </span>
  );
};
