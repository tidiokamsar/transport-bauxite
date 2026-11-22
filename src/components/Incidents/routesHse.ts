import { ecrireRoute } from '../ui/routeur';

// Adresses du module Incidents (HSE) pour ses fiches (D-172).
export const VUE_INCIDENTS = 'incidents';

/** Impression d'une fiche HSE : FEV (constat d'evenement) ou FACC (rapport d'accident, engin facultatif prerempli). */
export const routeImpressionFicheHse = (fiche: 'fev' | 'facc', engin?: string) =>
  ecrireRoute({ vue: VUE_INCIDENTS, mode: 'action', id: 'fiche', action: 'imprimer', requete: { fiche, engin: engin ?? '' } });
