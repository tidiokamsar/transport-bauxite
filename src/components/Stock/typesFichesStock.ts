// Fiches du magasin (D-174) : types, libelles et adresse d'impression.
import { ecrireRoute } from '../ui/routeur';
import { VUE_STOCK } from './stock';

/** D-180 : phrase des ecrans du magasin, seules voies de saisie des mouvements et de l'inventaire. */
export const TEXTE_FICHES_MAGASIN = "Les entrées, sorties, transferts, retours et inventaires se saisissent par les fiches de réception (FRE), de sortie (FST), de transfert (FTR), de retour en stock (FRS) et d'inventaire (FINV) : Imprimer, puis Saisir une fiche. Rien n'est inscrit au registre avant la validation par une autre personne.";

export const FICHES_STOCK = {
  sortie_magasin: { code: 'FST', titre: 'Sortie de stock', description: "Une ligne par article sorti : quantité, engin ou ordre de travail destinataire, signature du receveur. La sortie n'est inscrite au registre qu'à la validation." },
  retour_stock: { code: 'FRS', titre: 'Retour en stock', description: "Chaque retour cite sa sortie d'origine ; un article hors d'usage est tracé sans revenir en stock disponible." },
  entree_magasin: { code: 'FRE', titre: 'Réception de commande', description: "Quantités reçues et refusées d'un bon de commande approuvé ; l'entrée en stock se fait à la validation, au prix du bon." },
  transfert_magasin: { code: 'FTR', titre: 'Transfert entre magasins', description: 'Articles transférés du magasin expéditeur au magasin destinataire, signés des deux côtés.' },
  inventaire: { code: 'FINV', titre: 'Inventaire de magasin', description: 'Comptage article par article ; les écarts avec le registre sont signalés au contrôle et ajustés à la validation, avec motif.' },
} as const;
export type TypeFicheStock = keyof typeof FICHES_STOCK;
export const estTypeFicheStock = (t: string | undefined): t is TypeFicheStock => Object.prototype.hasOwnProperty.call(FICHES_STOCK, t ?? '');

/** Adresse de la page d'impression d'une fiche du magasin (type facultatif). */
export const routeImpressionFicheStock = (type?: TypeFicheStock) =>
  ecrireRoute({ vue: VUE_STOCK, mode: 'action', id: 'fiche', action: 'imprimer', requete: { type: type ?? '' } });
