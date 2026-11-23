import type { ImpressionFicheProps } from '../Fiches/socle/ImpressionFiche';
import { TYPES_CAMION, TYPES_ENGIN } from '../Dispatch/recommandation';
import { VUE_VEHICULES } from './flotte';
import { adresseCanonique } from '../ui/routeur';

// Fiches de la flotte au moteur generique (D-171, socle D-138, moteur
// D-170) : FP et FAV s'impriment et se saisissent dans « Vehicules et
// engins », FKM dans « Kilometrage ». Le module de droits est celui de
// fiche_module cote serveur (FP : maintenance, FAV : vehicles, FKM : trips) ;
// le serveur reste seul juge (imprimer_fiche, saisir_fiche_generique,
// valider_fiche). Aucune donnee metier n'est ecrite a l'impression.

export const VUE_KILOMETRAGE = 'kilometrage';

export type CodeFicheFlotte = 'FP' | 'FAV' | 'FKM';

export const FICHES_FLOTTE: Record<CodeFicheFlotte, Omit<ImpressionFicheProps, 'enginInitial'>> = {
  FP: {
    type: 'pointage_engins', module: 'maintenance', vue: VUE_VEHICULES,
    titre: 'Imprimer une fiche de pointage (FP)',
    description: "Une feuille numérotée par engin de chargement et par poste. L'opérateur y note l'horamètre au début et à la fin, les heures productives si elles sont notées et chaque arrêt ; le chef de poste vise. Le pointage ne compte, pour le contrôle des factures Neemba, qu'après validation.",
    engin: 'obligatoire', typesEngins: TYPES_ENGIN, poste: true, libelleAgent: 'Pointeur',
  },
  FAV: {
    type: 'controle_avant_depart', module: 'vehicles', vue: VUE_VEHICULES,
    titre: 'Imprimer une fiche de contrôle avant utilisation (FAV)',
    description: "Une feuille numérotée par engin. Les points de contrôle imprimés sont ceux du paramétrage ; sans paramétrage, la feuille porte des lignes libres. Le contrôle n'est enregistré qu'après validation.",
    engin: 'obligatoire', poste: false, libelleAgent: 'Contrôleur',
  },
  FKM: {
    type: 'releve_kilometrique', module: 'trips', vue: VUE_KILOMETRAGE,
    titre: 'Imprimer une fiche de relevé kilométrique hors rotation (FKM)',
    description: "Une feuille numérotée par camion. Le chauffeur y note l'heure, le compteur et le contexte de chaque relevé hors rotation (atelier, repositionnement, autre). Les relevés ne comptent qu'après validation.",
    engin: 'obligatoire', typesEngins: TYPES_CAMION, poste: false, libelleAgent: 'Agent',
  },
};

export const estCodeFicheFlotte = (code: string | undefined): code is CodeFicheFlotte => !!code && code in FICHES_FLOTTE;

/** Page « Imprimer une fiche » de la flotte (engin facultatif, prerempli). */
export const routeImpressionFicheFlotte = (code: CodeFicheFlotte, engin?: string) =>
  adresseCanonique(`#/${FICHES_FLOTTE[code].vue}/fiche/imprimer?code=${code}${engin ? `&engin=${encodeURIComponent(engin)}` : ''}`);

