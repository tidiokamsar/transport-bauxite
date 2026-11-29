import { CHAMP_FENETRE } from '../ui/Fenetre';
import { classesBouton } from '../ui/classesBouton';

// Classes des saisies rapides (lot S3, D-262 proposee) : cibles de 48 px au
// moins, texte de 16 px dans les champs (pas de zoom automatique du
// navigateur du telephone a la saisie).

export const VUE_SAISIES_RAPIDES = 'saisies-rapides';
export const CIBLE = 'min-h-[48px]';
export const CHAMP_RAPIDE = `${CHAMP_FENETRE} min-h-[48px] text-base`;
export const BOUTON_RAPIDE = `${classesBouton('principal', 'lg')} min-h-[52px] w-full`;
export const BOUTON_RAPIDE_SECONDAIRE = `${classesBouton('secondaire', 'lg')} min-h-[48px] w-full`;
