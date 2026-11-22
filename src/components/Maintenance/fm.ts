import { routeSaisieFiche } from '../Fiches/socle/socle';
import { routeAction } from '../ui/routeur';
import { VUE_IMMOBILISATIONS } from './immobilisations';
import { VUE_INTERVENTIONS } from './interventions';

// Adresses de la demande d'intervention a Neemba FM (D-173).

/** Page d'impression d'une FM depuis une immobilisation. */
export const routeImpressionDemandeNeemba = (immobilisationId: string) => routeAction(VUE_IMMOBILISATIONS, immobilisationId, 'demande-neemba');
/** Page « Saisir une fiche » des Interventions Neemba. */
export const routeSaisieDemandeNeemba = (numero?: string) => routeSaisieFiche(VUE_INTERVENTIONS, numero);
