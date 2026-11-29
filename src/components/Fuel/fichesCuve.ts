import { routeSaisieFiche } from '../Fiches/socle/socle';
import { routeAction } from '../ui/routeur';
import { VUE_STOCKS } from './carburant';

// Fiches de cuve du Carburant (D-173) : FCL, FJC, FTC, libelles et adresses.
// D-180 : seules voies de saisie d'une reception, d'un transfert et d'un
// inventaire de cuve ; la validation vaut decision du registre quand la
// cuve est ouverte (stock valide connu).

export type CodeFicheCuve = 'FCL' | 'FJC' | 'FTC';

/** Phrase des ecrans du registre : ou se saisissent desormais les operations de cuve. */
export const TEXTE_FICHES_CUVE = "Les réceptions CBG, transferts et inventaires de cuve se saisissent par les fiches de réception en cuve (FCL), de transfert entre cuves (FTC) et d'inventaire de cuve (FJC) : Imprimer, puis Saisir une fiche. Cuve ouverte : la validation de la fiche par une autre personne vaut décision du registre.";

export const FICHES_CUVE: Record<CodeFicheCuve, { type: string; nom: string; titre: string; description: string; agent: string; poste: boolean }> = {
  FCL: {
    type: 'livraison_carburant', nom: 'réception CBG', titre: 'Imprimer une fiche de réception CBG (FCL)', agent: 'Réceptionnaire', poste: false,
    description: "Une feuille par livraison : bon CBG, litres annoncés, jauges avant et après, litres mesurés et acceptés, signée par le chauffeur CBG et le réceptionnaire. Aucun prix sur la fiche : la livraison (bon et prix) se saisit dans « Livraisons et factures CBG » avant la validation de la fiche.",
  },
  FJC: {
    type: 'inventaire_cuve', nom: 'inventaire de cuve', titre: "Imprimer une fiche d'inventaire de cuve (FJC)", agent: 'Agent qui mesure', poste: true,
    description: "Une feuille par cuve et par mesure : méthode, hauteur lue, volume. L'inventaire n'entre au registre qu'à la validation de la fiche, qui ajuste l'écart quand la cuve est ouverte ; un inventaire d'ouverture se décide ensuite au registre.",
  },
  FTC: {
    type: 'transfert_cuves', nom: 'transfert entre cuves', titre: 'Imprimer une fiche de transfert entre cuves (FTC)', agent: 'Agent', poste: true,
    description: "Une feuille par cuve source et par poste : une ligne par transfert (cuve destination, index de la pompe, litres). Un transfert n'est jamais une consommation ; le stock de la cuve source est contrôlé par le serveur.",
  },
};

/** Adresse de la page d'impression d'une fiche de cuve (cuve facultative, preremplie). */
export const routeImpressionFicheCuve = (code: CodeFicheCuve, cuve?: string) =>
  `${routeAction(VUE_STOCKS, 'fiche', 'imprimer')}?type=${code}${cuve ? `&cuve=${encodeURIComponent(cuve)}` : ''}`;
/** Page « Saisir une fiche » des cuves (FCL, FJC, FTC). */
export const routeSaisieFicheCuve = (numero?: string) => routeSaisieFiche(VUE_STOCKS, numero);
