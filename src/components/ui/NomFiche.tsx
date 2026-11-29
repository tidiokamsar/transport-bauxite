import { FICHES, type CodeFiche } from '../../lib/vocabulaire';

// Nom d'une fiche papier (lot S2, D-261 proposee) : le nom complet d'abord,
// le code du catalogue ensuite, entre parentheses et en petit. Le code reste
// lisible pour qui l'a sur la feuille imprimee ; il n'est plus le seul repere.

export const NomFiche = ({ code }: { code: CodeFiche }) => (
  <>{FICHES[code]} <span className="text-[0.8em] font-normal opacity-75">({code})</span></>
);
