// Fiches du poste (D-174) : types, libelles et adresse d'impression.
import { ecrireRoute } from '../ui/routeur';
import { VUE_POSTES } from './postes';

export const FICHES_POSTE = {
  presence_poste: { code: 'FPR', libelle: 'Feuille de présence du poste' },
  cloture_poste: { code: 'FCS', libelle: 'Clôture et passation de poste' },
} as const;
export type TypeFichePoste = keyof typeof FICHES_POSTE;

/** D-180 : phrase des ecrans du poste, seules voies de saisie de la cloture et de la presence. */
export const TEXTE_FICHES_POSTE = "La clôture du poste et le pointage de présence se saisissent par la fiche de clôture et passation (FCS) et la feuille de présence (FPR) : Imprimer, puis Saisir une fiche. Ils ne comptent qu'à la validation par une autre personne.";
export const estTypeFichePoste = (t: string | undefined): t is TypeFichePoste => t === 'presence_poste' || t === 'cloture_poste';

/** Adresse de la page d'impression d'une fiche de poste (poste et type facultatifs). */
export const routeImpressionFichePoste = (type?: TypeFichePoste, poste?: string) =>
  ecrireRoute({ vue: VUE_POSTES, mode: 'action', id: 'fiche', action: 'imprimer', requete: { type: type ?? '', poste: poste ?? '' } });
