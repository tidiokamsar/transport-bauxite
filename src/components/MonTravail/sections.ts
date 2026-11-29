// Sections de Mon travail (lot S1, D-258 proposee ; mandat de simplification,
// section 4 : ce qui se passe, ce qui est fini, ce qui demande attention).
// « À faire maintenant » est la file serveur mes_validations (lien direct sur
// chaque objet) ; les trois autres sections sont des compteurs exacts lus
// dans des tables et vues existantes, chacun avec le lien de son ecran. Un
// compteur ne s'affiche que si le compte lit l'ecran (canAccessModule) ; la
// RLS et le perimetre de site restent appliques par le serveur. Fichier pur,
// teste par vitest.

import { routeListe } from '../ui/routeur';
import { ETATS_ROTATION_EN_COURS, type DefCompteur } from './espaces';

export type SectionId = 'en-cours' | 'termine' | 'surveiller';

export const SECTIONS: { id: SectionId; titre: string; vide: string }[] = [
  { id: 'en-cours', titre: 'En cours', vide: 'Rien en cours dans votre périmètre' },
  { id: 'termine', titre: 'Terminé aujourd\'hui', vide: 'Rien de terminé aujourd\'hui pour l\'instant' },
  { id: 'surveiller', titre: 'À surveiller', vide: 'Rien à surveiller' },
];

export interface Indicateur {
  id: string;
  section: SectionId;
  /** Ecran ouvert par le lien (droit de lecture de sa route). */
  vue: string;
  vers: string;
  compteur: DefCompteur;
}

const ind = (id: string, section: SectionId, vue: string, compteur: DefCompteur, vers = routeListe(vue)): Indicateur =>
  ({ id, section, vue, vers, compteur });

/** Etats d'un voyage arrive au bout de la chaine (livre, accepte, cloture : cycle.ts). */
export const ETATS_LIVRES = ['DELIVERED', 'ACCEPTED', 'CLOSED'];

export const INDICATEURS: Indicateur[] = [
  // En cours
  ind('rotations', 'en-cours', 'trips', { table: 'trips', libelle: 'rotations en cours', filtres: [{ op: 'in', col: 'etat', val: ETATS_ROTATION_EN_COURS }] }),
  ind('postes', 'en-cours', 'postes', { table: 'postes', libelle: 'postes ouverts ou en cours aujourd\'hui',
    filtres: [{ op: 'aujourdhui', col: 'date_poste' }, { op: 'in', col: 'statut', val: ['ouvert', 'en_cours'] }] }),
  ind('immobilisations', 'en-cours', 'immobilisations', { table: 'immobilisations', libelle: 'immobilisations ouvertes', filtres: [{ op: 'eq', col: 'statut', val: 'ouverte' }] }),
  ind('interventions', 'en-cours', 'interventions-loueur', { table: 'v_interventions_loueur', libelle: 'interventions Neemba demandées ou en cours',
    filtres: [{ op: 'in', col: 'statut', val: ['demandee', 'prise_en_charge'] }] }),
  ind('ordres', 'en-cours', 'maintenance', { table: 'maintenance_orders', libelle: 'ordres de travail ouverts ou en cours', filtres: [{ op: 'in', col: 'status', val: ['open', 'in_progress'] }] }),
  ind('demandes', 'en-cours', 'demandes-atelier', { table: 'demandes_atelier', libelle: 'demandes à l\'atelier non traitées', filtres: [{ op: 'in', col: 'statut', val: ['nouvelle', 'prise_en_charge'] }] }),
  ind('reconciliations', 'en-cours', 'reconciliation', { table: 'reconciliations', libelle: 'réconciliations mensuelles ouvertes', filtres: [{ op: 'eq', col: 'statut', val: 'ouverte' }] }),
  // Termine aujourd'hui
  ind('livres', 'termine', 'trips', { table: 'trips', libelle: 'voyages livrés, acceptés ou clôturés aujourd\'hui (dernier changement d\'état)',
    filtres: [{ op: 'in', col: 'etat', val: ETATS_LIVRES }, { op: 'depuis_aujourdhui', col: 'etat_modifie_le' }] }),
  ind('postes-clotures', 'termine', 'postes', { table: 'postes', libelle: 'postes du jour clôturés',
    filtres: [{ op: 'aujourdhui', col: 'date_poste' }, { op: 'in', col: 'statut', val: ['cloture', 'valide'] }] }),
  ind('remises', 'termine', 'immobilisations', { table: 'immobilisations', libelle: 'immobilisations clôturées aujourd\'hui',
    filtres: [{ op: 'eq', col: 'statut', val: 'cloturee' }, { op: 'depuis_aujourdhui', col: 'cloture_le' }] }),
  ind('livraisons', 'termine', 'livraisons-cbg', { table: 'livraisons_carburant_cbg', libelle: 'livraisons de carburant du jour', filtres: [{ op: 'aujourdhui', col: 'date_livraison' }] }),
  ind('encaissements', 'termine', 'recouvrement', { table: 'encaissements', libelle: 'encaissements du jour', filtres: [{ op: 'aujourdhui', col: 'date_encaissement' }] }),
  ind('reconciliations-closes', 'termine', 'reconciliation', { table: 'reconciliations', libelle: 'réconciliations clôturées aujourd\'hui',
    filtres: [{ op: 'eq', col: 'statut', val: 'cloturee' }, { op: 'depuis_aujourdhui', col: 'cloturee_le' }] }),
  // A surveiller
  ind('alertes', 'surveiller', 'alerts', { table: 'alerts', libelle: 'alertes et échéances actives', filtres: [{ op: 'in', col: 'status', val: ['active', 'acknowledged'] }] }),
  ind('vehicules-immobilises', 'surveiller', 'vehicles', { table: 'v_vehicules', libelle: 'véhicules immobilisés', filtres: [{ op: 'eq', col: 'statut_operationnel', val: 'immobilise' }], colonneSite: 'site_id' }),
  ind('a-qualifier', 'surveiller', 'evenements-terrain', { table: 'v_evenements_operationnels', libelle: 'événements terrain à qualifier', filtres: [{ op: 'eq', col: 'statut', val: 'a_qualifier' }] }),
  ind('mouvements', 'surveiller', 'fuel-stocks', { table: 'mouvements_carburant', libelle: 'mouvements de cuve à valider', filtres: [{ op: 'eq', col: 'statut', val: 'a_valider' }] }),
  ind('retards', 'surveiller', 'recouvrement', { table: 'v_creances', libelle: 'factures émises en retard de paiement', filtres: [{ op: 'gt', col: 'jours_retard', val: 0 }] }),
];

/** Indicateurs dont le compte lit l'ecran. */
export const indicateursVisibles = (peutLire: (vue: string) => boolean): Indicateur[] => INDICATEURS.filter((i) => peutLire(i.vue));
