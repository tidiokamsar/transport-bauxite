// Espaces par metier de « Mon travail » (lot M5, D-230) : accueil concu pour
// le telephone. Aucun nouveau role : les espaces proposes a un compte se
// deduisent de ses droits reels (has_module_view / has_module_write, lus
// cote client par useAuth). Chaque tuile ouvre un ecran EXISTANT et porte un
// compteur lu dans une table ou une vue existante (RLS et perimetre de site
// appliques par le serveur) ; sans compteur, la tuile affiche « - » et le dit.
// Fichier pur (sans React), teste par vitest.
// Lot S1 (D-260 proposee) : espaces Dispatch, Parc, Finance et Direction ;
// tuiles « Affecter un camion » (premier voyage du jour a affecter),
// « Véhicules disponibles », « Stock des cuves », « Activités facturables » et
// rapprochements ; espace d'arrivee deduit du role (src/routes/niveaux.ts).

import { adresseCanonique, ecrireRoute, routeListe, routeNouveau } from '../ui/routeur';
import { ROLES_DIRECTION, ROLES_EXPLOITATION, type RoleConnu } from '../../routes/niveaux';

/** Page « Saisir une fiche » d'un module (meme adresse que routeSaisieFiche du socle, sans dependance au client Supabase). */
export const routeSaisieFiche = (vue: string) => adresseCanonique(`#/${vue}/fiche/saisir`);

export type EspaceId = 'production' | 'chef-poste' | 'dispatch' | 'flotte' | 'carburant' | 'magasin' | 'pneus' | 'maintenance' | 'finance' | 'direction';

export type Filtre =
  | { op: 'eq'; col: string; val: string }
  | { op: 'in'; col: string; val: string[] }
  | { op: 'aujourdhui'; col: string }
  /** Colonne vide (is null). */
  | { op: 'est_nul'; col: string }
  /** Horodatage depuis le debut du jour local (gte). */
  | { op: 'depuis_aujourdhui'; col: string }
  /** Valeur strictement superieure (gt). */
  | { op: 'gt'; col: string; val: number };

/**
 * Compteur : nombre exact de lignes d'une table ou vue existante (count
 * exact, head). `colonneSite` : filtre ajoute quand un site courant est
 * choisi dans la barre du haut.
 */
export interface DefCompteur { table: string; filtres: Filtre[]; libelle: string; colonneSite?: string }

/**
 * Lien direct sur le premier objet : la tuile lit la premiere ligne (ordre
 * donne) et ouvre l'ecran sur elle ; sans ligne, elle garde son adresse.
 */
export interface DefPremier { table: string; colonnes: string; filtres: Filtre[]; ordre: string; colonneSite?: string; lien: (l: Record<string, unknown>) => string }

export interface Tuile {
  id: string;
  libelle: string;
  aide: string;
  /** Adresse de l'ecran existant ; absente pour le scanner (fenetre de scan D-219). */
  vers?: string;
  /** Ecran ouvert (droit de lecture de la route, canAccessModule). */
  vue: string;
  /** Module dont l'ecriture est exigee (saisie) ; absent = lecture seule. */
  ecriture?: string;
  /** Scanner D-219 (BoutonScanner) au lieu d'un lien. */
  scanner?: 'article' | 'pneu';
  /** Compteur reel, `validations` (file mes_validations) ou absent (« - » avec `sansCompteur`). */
  compteur?: DefCompteur | 'validations';
  sansCompteur?: string;
  /** Lien direct sur le premier objet concerne (Affecter un camion). */
  premier?: DefPremier;
}

export interface Espace {
  id: EspaceId;
  libelle: string;
  description: string;
  /** Module principal : l'espace est propose si le compte le lit. */
  module: string;
  /**
   * Droit supplementaire exige (chef de poste : approbation des voyages), sauf
   * pour les roles d'exploitation (ROLES_EXPLOITATION, affichage seulement).
   */
  approbation?: boolean;
  /** Espace propose a ces roles seulement (presentation, jamais un droit). */
  pourRoles?: RoleConnu[];
  /**
   * Espace masque a ces roles (presentation) : les espaces de saisie
   * operationnelle ne sont pas proposes aux profils de direction — ils
   * consultent par le Tableau de bord et decident dans Mes validations
   * (decision du proprietaire, 2026-12-03 : « trop d'information »).
   */
  horsRoles?: RoleConnu[];
  /** Vue metier du tableau de bord (D-251), proposee aux responsables (droit d'approbation). */
  tableauDeBord: string;
  tuiles: Tuile[];
}

/** Etats d'une fiche imprimee qui reste a saisir (cycle D-089). */
export const ETATS_A_SAISIR = ['imprimee', 'a_remettre', 'remise_agent', 'en_utilisation', 'retournee', 'a_saisir', 'saisie_en_cours', 'a_corriger'];
/** Rotation engagee, entre l'arrivee au chargement et la pesee au dechargement (trips_etat_check). */
export const ETATS_ROTATION_EN_COURS = ['AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'];

const fichesASaisir = (type: string, code: string): DefCompteur => ({
  table: 'fiches_terrain', libelle: `fiches ${code} imprimées, à saisir`,
  filtres: [{ op: 'eq', col: 'type', val: type }, { op: 'in', col: 'etat', val: ETATS_A_SAISIR }],
});
const POSTES_DU_JOUR: DefCompteur = {
  table: 'postes', libelle: 'postes ouverts ou en cours aujourd\'hui',
  filtres: [{ op: 'aujourdhui', col: 'date_poste' }, { op: 'in', col: 'statut', val: ['ouvert', 'en_cours'] }],
};
const ETAPES_A_CONFIRMER: DefCompteur = { table: 'v_etapes_voyage_a_confirmer', libelle: 'étapes déclarées par les tablettes, à confirmer', filtres: [] };
const A_QUALIFIER: DefCompteur = {
  table: 'v_evenements_operationnels', libelle: 'événements terrain à qualifier', filtres: [{ op: 'eq', col: 'statut', val: 'a_qualifier' }],
};
// D-240 (lot M7) : demandes d'intervention interne a l'atelier KOGON.
const DEMANDE_ATELIER: Tuile = {
  id: 'demande-atelier', libelle: 'Signaler une panne', aide: "Demande à l'atelier, avec photo, en un écran", vers: routeListe('saisie-panne'), vue: 'saisie-panne',
  compteur: { table: 'demandes_atelier', libelle: "demandes à l'atelier non traitées (visibles par vous)", filtres: [{ op: 'in', col: 'statut', val: ['nouvelle', 'prise_en_charge'] }] },
};
// Lot S3 (D-262 proposee) : saisies rapides du terrain, un ecran court chacune.
const CHARGER: Tuile = {
  id: 'charger', libelle: 'Déclarer un chargement', aide: 'Arrivée, début et fin du chargement, photo, en un écran', vers: routeListe('saisie-chargement'), vue: 'saisie-chargement', ecriture: 'trips',
  compteur: { table: 'trips', libelle: 'voyages du jour affectés, à charger', filtres: [{ op: 'aujourdhui', col: 'planned_date' }, { op: 'in', col: 'etat', val: ['ASSIGNED', 'AT_LOADING', 'LOADING'] }], colonneSite: 'departure_site_id' },
};
const DECHARGER: Tuile = {
  id: 'decharger', libelle: 'Déclarer un déchargement', aide: 'Départ, arrivée, déchargement, photo du ticket CBG', vers: routeListe('saisie-dechargement'), vue: 'saisie-dechargement', ecriture: 'trips',
  compteur: { table: 'trips', libelle: 'camions chargés ou en route, à décharger', filtres: [{ op: 'in', col: 'etat', val: ['LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING'] }], colonneSite: 'arrival_site_id' },
};
const RELEVE_KM: Tuile = {
  id: 'km-rapide', libelle: 'Relevé kilométrique', aide: 'Compteur du camion, moment du voyage déduit', vers: routeListe('saisie-releve-km'), vue: 'saisie-releve-km', ecriture: 'trips',
  sansCompteur: 'Action sans compteur : relevé du compteur d\'un camion, moment déduit de son voyage.',
};
const nouveauObjet = (vue: string, objet: string) => ecrireRoute({ vue, mode: 'nouveau', requete: { objet } });
const SCANNER = 'Action sans compteur : ouvre la caméra pour lire une étiquette QR.';

/** Voyages sans camion a affecter (miroir de A_AFFECTER du Dispatch, recommandation.ts ; verifie par le test). */
export const ETATS_A_AFFECTER = ['DRAFT', 'PLANNED'];
const VOYAGES_A_AFFECTER: Filtre[] = [
  { op: 'aujourdhui', col: 'planned_date' }, { op: 'in', col: 'etat', val: ETATS_A_AFFECTER }, { op: 'est_nul', col: 'vehicle_id' },
];
const texte = (v: unknown) => (typeof v === 'string' && v ? v : null);
/** Dispatch du jour ouvert sur le voyage : date, site de depart et shift du voyage, voyage mis en evidence. */
export const lienDispatchVoyage = (l: Record<string, unknown>): string => {
  const requete: Record<string, string> = {};
  for (const [cle, col] of [['date', 'planned_date'], ['site', 'departure_site_id'], ['shift', 'shift_id'], ['voyage', 'id']] as const) {
    const v = texte(l[col]);
    if (v) requete[cle] = v;
  }
  return ecrireRoute({ vue: 'dispatch', mode: 'liste', requete });
};
const AFFECTER: Tuile = {
  id: 'affecter', libelle: 'Affecter un camion', aide: 'Premier voyage du jour sans camion, dans le Dispatch', vers: routeListe('dispatch'), vue: 'dispatch', ecriture: 'trips',
  compteur: { table: 'trips', libelle: 'voyages du jour sans camion, à affecter', filtres: VOYAGES_A_AFFECTER, colonneSite: 'departure_site_id' },
  premier: { table: 'trips', colonnes: 'id, planned_date, departure_site_id, shift_id', filtres: VOYAGES_A_AFFECTER, ordre: 'reference', colonneSite: 'departure_site_id', lien: lienDispatchVoyage },
};
const listeVehicules = (statut: string) => ecrireRoute({ vue: 'vehicles', mode: 'liste', requete: { 'f.statut': statut } });
const VEHICULES_DISPONIBLES: Tuile = {
  id: 'vehicules-disponibles', libelle: 'Véhicules disponibles', aide: 'Liste des engins filtrée sur « Disponible »', vers: listeVehicules('disponible'), vue: 'vehicles',
  compteur: { table: 'v_vehicules', libelle: 'véhicules disponibles', filtres: [{ op: 'eq', col: 'statut_operationnel', val: 'disponible' }], colonneSite: 'site_id' },
};
const ROTATIONS: Tuile = {
  id: 'rotations', libelle: 'Rotations en cours', aide: 'Voyages entre chargement et déchargement', vers: routeListe('trips'), vue: 'trips',
  compteur: { table: 'trips', libelle: 'rotations en cours', filtres: [{ op: 'in', col: 'etat', val: ETATS_ROTATION_EN_COURS }] },
};
const IMMOBILISATIONS: Tuile = {
  id: 'immobilisations', libelle: 'Immobilisations ouvertes', aide: 'Engins arrêtés', vers: routeListe('immobilisations'), vue: 'immobilisations',
  compteur: { table: 'immobilisations', libelle: 'immobilisations ouvertes', filtres: [{ op: 'eq', col: 'statut', val: 'ouverte' }] },
};
const INTERVENTIONS: Tuile = {
  id: 'interventions', libelle: 'Interventions Neemba', aide: 'Demandées, en cours, terminées à valider', vers: routeListe('interventions-loueur'), vue: 'interventions-loueur',
  compteur: { table: 'v_interventions_loueur', libelle: 'interventions non remises en service', filtres: [{ op: 'in', col: 'statut', val: ['demandee', 'prise_en_charge', 'terminee'] }] },
};
const STOCK_CUVES: Tuile = {
  id: 'stock-cuves', libelle: 'Stock des cuves', aide: 'Soldes, réceptions et inventaires des cuves', vers: routeListe('fuel-stocks'), vue: 'fuel-stocks',
  compteur: { table: 'mouvements_carburant', libelle: 'mouvements de cuve à valider', filtres: [{ op: 'eq', col: 'statut', val: 'a_valider' }] },
};
const ACTIVITES_FACTURABLES: Tuile = {
  id: 'facturables', libelle: 'Activités facturables', aide: 'Réconciliation mensuelle : voyages, tonnages, écarts', vers: routeListe('reconciliation'), vue: 'reconciliation',
  compteur: { table: 'reconciliations', libelle: 'réconciliations mensuelles ouvertes', filtres: [{ op: 'eq', col: 'statut', val: 'ouverte' }] },
};
const FACTURES_A_SIGNER: Tuile = {
  id: 'factures-a-signer', libelle: 'Factures à signer', aide: 'Factures CBG préparées, en attente de signature', vers: routeListe('invoices'), vue: 'invoices',
  compteur: { table: 'factures', libelle: 'factures à signer', filtres: [{ op: 'eq', col: 'statut', val: 'a_signer' }] },
};
const CREANCES: Tuile = {
  id: 'creances', libelle: 'Encaissements à suivre', aide: 'Factures émises non soldées, relances', vers: routeListe('recouvrement'), vue: 'recouvrement',
  compteur: { table: 'v_creances', libelle: 'factures émises non soldées', filtres: [{ op: 'gt', col: 'reste', val: 0 }] },
};

export const ESPACES: Espace[] = [
  {
    id: 'production', horsRoles: ROLES_DIRECTION, libelle: 'Production', module: 'trips', tableauDeBord: 'production',
    description: 'Pointeur : poste du jour, rotations, étapes à confirmer, fiches du poste, relevés et tickets.',
    tuiles: [
      CHARGER,
      DECHARGER,
      RELEVE_KM,
      { id: 'postes', libelle: 'Poste du jour', aide: 'Postes ouverts, équipe et consignes', vers: routeListe('postes'), vue: 'postes', compteur: POSTES_DU_JOUR },
      { id: 'rotations', libelle: 'Rotations en cours', aide: 'Voyages entre chargement et déchargement', vers: routeListe('trips'), vue: 'trips',
        compteur: { table: 'trips', libelle: 'rotations en cours', filtres: [{ op: 'in', col: 'etat', val: ETATS_ROTATION_EN_COURS }] } },
      { id: 'etapes', libelle: 'Étapes à confirmer', aide: 'Déclarées par les tablettes (D-213)', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: ETAPES_A_CONFIRMER },
      { id: 'fr', libelle: 'Saisir une fiche FR', aide: 'Fiche de rotation du poste', vers: routeSaisieFiche('trips'), vue: 'trips', ecriture: 'trips', compteur: fichesASaisir('rotations', 'FR') },
      { id: 'fp', libelle: 'Saisir une fiche FP', aide: 'Pointage des engins : fiches du jour, numéro déjà rempli', vers: routeListe('saisie-pointage'), vue: 'saisie-pointage', ecriture: 'maintenance', compteur: fichesASaisir('pointage_engins', 'FP') },
      { id: 'km', libelle: 'Kilométrage des voyages', aide: 'Relevés, distances, fiches hors rotation à saisir', vers: routeListe('kilometrage'), vue: 'kilometrage', ecriture: 'trips', compteur: fichesASaisir('releve_kilometrique', 'FKM') },
      { id: 'ticket', libelle: 'Ticket CBG', aide: 'Relevé de pesée de l\'agent (FCBG)', vers: routeSaisieFiche('tickets-cbg'), vue: 'tickets-cbg', ecriture: 'trips', compteur: fichesASaisir('collecte_tickets', 'FCBG') },
      { id: 'probleme', libelle: 'Déclarer un problème', aide: 'Panne, accident, anomalie (D-216)', vers: routeNouveau('evenements-terrain'), vue: 'evenements-terrain', compteur: A_QUALIFIER },
      DEMANDE_ATELIER,
    ],
  },
  {
    id: 'chef-poste', horsRoles: ROLES_DIRECTION, libelle: 'Chef de poste', module: 'trips', approbation: true, tableauDeBord: 'supervision',
    description: 'Superviseur : vue du poste, fiches à contrôler, validations, clôture et consignes.',
    tuiles: [
      AFFECTER,
      { id: 'poste', libelle: 'Mon poste', aide: 'Équipe, rotations, étapes, consignes, clôture (D-240)', vers: routeListe('mon-poste-chef'), vue: 'mon-poste-chef', compteur: POSTES_DU_JOUR },
      { id: 'presences', libelle: 'Présences (FPR)', aide: 'Feuille de présence du poste', vers: routeSaisieFiche('postes'), vue: 'postes', ecriture: 'trips', compteur: fichesASaisir('presence_poste', 'FPR') },
      { id: 'controler', libelle: 'Fiches à contrôler', aide: 'Saisies en attente de validation', vers: routeListe('mes-validations'), vue: 'mes-validations',
        compteur: { table: 'fiches_terrain', libelle: 'fiches saisies, à contrôler', filtres: [{ op: 'eq', col: 'etat', val: 'a_controler' }] } },
      { id: 'validations', libelle: 'Mes validations', aide: 'Tout ce qui attend votre décision', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: 'validations' },
      { id: 'etapes', libelle: 'Étapes à confirmer', aide: 'Déclarées par les tablettes (D-213)', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: ETAPES_A_CONFIRMER },
      { id: 'cloture', libelle: 'Clôture du poste (FCS)', aide: 'Consignes de sortie', vers: routeSaisieFiche('postes'), vue: 'postes', ecriture: 'trips', compteur: fichesASaisir('cloture_poste', 'FCS') },
      { id: 'carte', libelle: 'Carte des événements', aide: 'Incidents et immobilisations, position à la déclaration (D-242)', vers: routeListe('carte-evenements'), vue: 'carte-evenements', compteur: A_QUALIFIER },
      { id: 'consignes', libelle: 'Consignes aux chauffeurs', aide: 'Depuis le shift du Dispatch (D-215)', vers: routeListe('dispatch-shift'), vue: 'dispatch-shift', ecriture: 'trips',
        sansCompteur: 'Pas de compteur : les consignes envoyées et lues se suivent dans le panneau du shift.' },
      VEHICULES_DISPONIBLES,
    ],
  },
  {
    id: 'dispatch', horsRoles: ROLES_DIRECTION, libelle: 'Dispatch', module: 'trips', tableauDeBord: 'dispatch',
    description: 'Dispatching : affecter les camions du jour, suivre les rotations et les problèmes.',
    tuiles: [
      AFFECTER,
      VEHICULES_DISPONIBLES,
      ROTATIONS,
      { id: 'etapes', libelle: 'Étapes à confirmer', aide: 'Déclarées par les tablettes (D-213)', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: ETAPES_A_CONFIRMER },
      { id: 'probleme', libelle: 'Déclarer un problème', aide: 'Panne, accident, anomalie (D-216)', vers: routeNouveau('evenements-terrain'), vue: 'evenements-terrain', compteur: A_QUALIFIER },
      { id: 'consignes', libelle: 'Consignes aux chauffeurs', aide: 'Depuis le shift du Dispatch (D-215)', vers: routeListe('dispatch-shift'), vue: 'dispatch-shift', ecriture: 'trips',
        sansCompteur: 'Pas de compteur : les consignes envoyées et lues se suivent dans le panneau du shift.' },
    ],
  },
  {
    id: 'flotte', libelle: 'Parc', module: 'vehicles', tableauDeBord: 'parc',
    description: 'Chef de parc : véhicules disponibles, arrêtés, pannes et interventions en cours.',
    tuiles: [
      VEHICULES_DISPONIBLES,
      { id: 'vehicules-immobilises', libelle: 'Véhicules immobilisés', aide: 'Liste des engins filtrée sur « Immobilisé »', vers: listeVehicules('immobilise'), vue: 'vehicles',
        compteur: { table: 'v_vehicules', libelle: 'véhicules immobilisés', filtres: [{ op: 'eq', col: 'statut_operationnel', val: 'immobilise' }], colonneSite: 'site_id' } },
      { id: 'vehicules-maintenance', libelle: 'Véhicules en maintenance', aide: 'Liste des engins filtrée sur « En maintenance »', vers: listeVehicules('en_maintenance'), vue: 'vehicles',
        compteur: { table: 'v_vehicules', libelle: 'véhicules en maintenance', filtres: [{ op: 'eq', col: 'statut_operationnel', val: 'en_maintenance' }], colonneSite: 'site_id' } },
      IMMOBILISATIONS,
      INTERVENTIONS,
      { id: 'demandes', libelle: "Demandes à l'atelier", aide: 'Pannes signalées par le terrain (D-240)', vers: routeListe('demandes-atelier'), vue: 'demandes-atelier',
        compteur: DEMANDE_ATELIER.compteur },
      DEMANDE_ATELIER,
    ],
  },
  {
    id: 'carburant', horsRoles: ROLES_DIRECTION, libelle: 'Carburant', module: 'fuel', tableauDeBord: 'carburant',
    description: 'Pompiste : distribution, réception CBG, inventaire de cuve, transfert.',
    tuiles: [
      { id: 'fc', libelle: 'Distribution (FC)', aide: 'Fiches de distribution du jour, numéro déjà rempli', vers: routeListe('saisie-plein'), vue: 'saisie-plein', ecriture: 'fuel', compteur: fichesASaisir('carburant', 'FC') },
      { id: 'reception', libelle: 'Réception CBG', aide: 'Livraison de carburant', vers: routeNouveau('livraisons-cbg'), vue: 'livraisons-cbg', ecriture: 'fuel', compteur: fichesASaisir('livraison_carburant', 'FCL') },
      { id: 'inventaire', libelle: 'Inventaire de cuve', aide: 'Jaugeage (FJC)', vers: nouveauObjet('fuel-stocks', 'inventaire'), vue: 'fuel-stocks', ecriture: 'fuel', compteur: fichesASaisir('inventaire_cuve', 'FJC') },
      { id: 'transfert', libelle: 'Transfert entre cuves', aide: 'Fiche FTC', vers: nouveauObjet('fuel-stocks', 'transfert'), vue: 'fuel-stocks', ecriture: 'fuel', compteur: fichesASaisir('transfert_cuves', 'FTC') },
      // D-241 : saisie directe sur telephone, sans reseau (file hors ligne).
      { id: 'terrain', libelle: 'Saisie sur le terrain', aide: 'Réception CBG, inventaire, transfert, même sans réseau', vers: routeListe('terrain-carburant'), vue: 'terrain-carburant', ecriture: 'fuel',
        sansCompteur: 'Action sans compteur : saisie directe, envoyée dès que le réseau revient.' },
      STOCK_CUVES,
    ],
  },
  {
    id: 'magasin', horsRoles: ROLES_DIRECTION, libelle: 'Magasin', module: 'stock', tableauDeBord: 'stocks',
    description: 'Magasinier : scanner, sortie, réception, inventaire, demande d\'approvisionnement.',
    tuiles: [
      { id: 'scanner', libelle: 'Scanner un article', aide: 'Étiquette QR (D-219)', vue: 'stock', scanner: 'article', sansCompteur: SCANNER },
      { id: 'sortie', libelle: 'Sortie de stock', aide: 'Fiche FST', vers: nouveauObjet('stock', 'exit'), vue: 'stock', ecriture: 'stock', compteur: fichesASaisir('sortie_magasin', 'FST') },
      { id: 'reception', libelle: 'Réception', aide: 'Entrée en stock (FRE)', vers: nouveauObjet('stock', 'entry'), vue: 'stock', ecriture: 'stock', compteur: fichesASaisir('entree_magasin', 'FRE') },
      { id: 'inventaire', libelle: 'Inventaire', aide: 'Comptage (FINV)', vers: nouveauObjet('stock', 'inventaire'), vue: 'stock', ecriture: 'stock', compteur: fichesASaisir('inventaire', 'FINV') },
      { id: 'terrain', libelle: 'Sortie ou entrée par scan', aide: 'Scan de l\'article, même sans réseau (D-241)', vers: routeListe('terrain-magasin'), vue: 'terrain-magasin', ecriture: 'stock',
        sansCompteur: 'Action sans compteur : saisie directe, envoyée dès que le réseau revient.' },
      { id: 'demande', libelle: 'Demande d\'approvisionnement', aide: 'Fiche FDEM', vers: routeSaisieFiche('purchases'), vue: 'purchases', compteur: fichesASaisir('demande_approvisionnement', 'FDEM') },
    ],
  },
  {
    id: 'pneus', horsRoles: ROLES_DIRECTION, libelle: 'Pneus', module: 'vehicles', tableauDeBord: 'pneus',
    description: 'Scanner un pneu, inspection, déclarer un dommage.',
    tuiles: [
      { id: 'scanner', libelle: 'Scanner un pneu', aide: 'Étiquette QR (D-219)', vue: 'tires', scanner: 'pneu', sansCompteur: SCANNER },
      { id: 'terrain', libelle: 'Monter, démonter, permuter', aide: 'Après scan du pneu et du camion, même sans réseau (D-241)', vers: routeListe('terrain-pneus'), vue: 'terrain-pneus', ecriture: 'vehicles',
        sansCompteur: 'Action sans compteur : saisie directe, envoyée dès que le réseau revient.' },
      { id: 'inspection', libelle: 'Inspection (FPN)', aide: 'Saisir la fiche d\'inspection', vers: routeSaisieFiche('tires'), vue: 'tires', ecriture: 'vehicles', compteur: fichesASaisir('intervention_pneumatique', 'FPN') },
      { id: 'dommage', libelle: 'Déclarer un dommage', aide: 'Problème de pneumatique (D-216)', vers: routeNouveau('evenements-terrain'), vue: 'evenements-terrain',
        compteur: { table: 'v_evenements_operationnels', libelle: 'problèmes de pneumatique à qualifier', filtres: [{ op: 'eq', col: 'type', val: 'probleme_pneumatique' }, { op: 'eq', col: 'statut', val: 'a_qualifier' }] } },
    ],
  },
  {
    id: 'maintenance', horsRoles: ROLES_DIRECTION, libelle: 'Maintenance', module: 'maintenance', tableauDeBord: 'maintenance',
    description: 'Immobilisations, interventions Neemba, ordres de travail, remise en service.',
    tuiles: [
      IMMOBILISATIONS,
      INTERVENTIONS,
      { id: 'ordres', libelle: 'Ordres de travail', aide: 'Ouverts et en cours', vers: routeListe('maintenance'), vue: 'maintenance',
        compteur: { table: 'maintenance_orders', libelle: 'ordres ouverts ou en cours', filtres: [{ op: 'in', col: 'status', val: ['open', 'in_progress'] }] } },
      { id: 'demandes', libelle: "Demandes à l'atelier", aide: 'Pannes signalées par le terrain (D-240)', vers: routeListe('demandes-atelier'), vue: 'demandes-atelier',
        compteur: DEMANDE_ATELIER.compteur },
      { id: 'carte', libelle: 'Carte des événements', aide: 'Immobilisations et pannes, position à la déclaration (D-242)', vers: routeListe('carte-evenements'), vue: 'carte-evenements',
        compteur: { table: 'v_carte_immobilisations', libelle: 'immobilisations ouvertes sur la carte', filtres: [] } },
      { id: 'remise', libelle: 'Remise en service (FRET)', aide: 'Fiche de retour atelier', vers: routeSaisieFiche('immobilisations'), vue: 'immobilisations', ecriture: 'maintenance', compteur: fichesASaisir('retour_atelier', 'FRET') },
    ],
  },
  {
    id: 'finance', libelle: 'Finance', module: 'invoices', tableauDeBord: 'finances',
    description: 'Comptable : activités facturables, justificatifs de pesée, rapprochements, clôtures, factures et paiements.',
    tuiles: [
      ACTIVITES_FACTURABLES,
      { id: 'justificatifs', libelle: 'Justificatifs de pesée', aide: 'Dossier de pesée par voyage (Pesée CBG)', vers: adresseCanonique('#/tickets-cbg/dossier'), vue: 'tickets-cbg',
        sansCompteur: 'Pas de compteur : le dossier se lit voyage par voyage.' },
      { id: 'rapprochement-tickets', libelle: 'Rapprochement des tickets', aide: 'Relevés CBG face aux voyages (Pesée CBG)', vers: adresseCanonique('#/tickets-cbg/rapprochement'), vue: 'tickets-cbg',
        sansCompteur: 'Pas de compteur : le rapprochement se fait relevé par relevé.' },
      { id: 'clotures', libelle: 'Contrôles et clôtures', aide: 'Contrôles du mois avant facturation', vers: routeListe('operations-controles'), vue: 'operations-controles',
        sansCompteur: 'Pas de compteur : les contrôles sont calculés à l\'ouverture de l\'écran.' },
      FACTURES_A_SIGNER,
      CREANCES,
      { id: 'paiements', libelle: 'Paiements à décider', aide: 'Paiements fournisseurs proposés', vers: routeListe('paiements'), vue: 'paiements',
        compteur: { table: 'paiements_fournisseur', libelle: 'paiements proposés, à décider', filtres: [{ op: 'eq', col: 'statut', val: 'propose' }] } },
      { id: 'factures-neemba', libelle: 'Factures Neemba à contrôler', aide: 'Factures du loueur face aux heures pointées', vers: routeListe('factures-neemba'), vue: 'factures-neemba',
        compteur: { table: 'factures_fournisseur', libelle: 'factures du loueur saisies, à contrôler', filtres: [{ op: 'eq', col: 'statut', val: 'saisie' }] } },
    ],
  },
  {
    id: 'direction', libelle: 'Direction', module: 'dashboard', pourRoles: ROLES_DIRECTION, tableauDeBord: 'dg',
    description: 'Direction : décisions en attente, factures à signer, situation du jour.',
    tuiles: [
      { id: 'validations', libelle: 'Mes validations', aide: 'Tout ce qui attend votre décision', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: 'validations' },
      FACTURES_A_SIGNER,
      { id: 'decisions', libelle: 'Centre des décisions', aide: 'Alertes et échéances actives', vers: routeListe('alerts'), vue: 'alerts',
        compteur: { table: 'alerts', libelle: 'alertes actives', filtres: [{ op: 'in', col: 'status', val: ['active', 'acknowledged'] }] } },
      ROTATIONS,
      IMMOBILISATIONS,
      ACTIVITES_FACTURABLES,
      CREANCES,
      { id: 'tableau', libelle: 'Tableau de bord', aide: 'Indicateurs de la période', vers: routeListe('dashboard'), vue: 'dashboard',
        sansCompteur: 'Pas de compteur : les indicateurs sont dans le tableau de bord.' },
    ],
  },
];

export interface Droits {
  peutLire: (vue: string) => boolean;
  a: (module: string, action: 'view' | 'create' | 'approve') => boolean;
  /** Role du compte : presentation seulement (espaces d'exploitation et de direction). */
  role?: string | null;
}

/** Tuiles visibles : ecran lisible et, pour une saisie, droit d'ecriture du module. */
export const tuilesVisibles = (e: Espace, d: Droits): Tuile[] =>
  e.tuiles.filter((t) => d.peutLire(t.vue) && (!t.ecriture || d.a(t.ecriture, 'create')));

const roleParmi = (role: string | null | undefined, roles: RoleConnu[]) => !!role && (roles as string[]).includes(role);

/**
 * Espaces proposes : module lu, approbation si exigee (sauf role
 * d'exploitation), role cite si l'espace en restreint l'offre, au moins une
 * tuile visible.
 */
export const espacesDisponibles = (d: Droits): Espace[] =>
  ESPACES.filter((e) => d.a(e.module, 'view')
    && (!e.approbation || d.a(e.module, 'approve') || roleParmi(d.role, ROLES_EXPLOITATION))
    && (!e.pourRoles || roleParmi(d.role, e.pourRoles))
    && (!e.horsRoles || !roleParmi(d.role, e.horsRoles))
    && tuilesVisibles(e, d).length > 0);

/** Adresse de la vue metier du tableau de bord (D-251). */
export const routeTableauMetier = (vue: string) => ecrireRoute({ vue: 'dashboard', mode: 'liste', requete: { vue } });

const cle = (compte: string) => `sigtb.espace-defaut.${compte}`;

/** Espace par defaut memorise sur ce poste (commodite locale, jamais un droit). */
export const lireEspaceDefaut = (compte: string | undefined): string | null => {
  if (!compte) return null;
  try { return localStorage.getItem(cle(compte)); } catch { return null; }
};
export const memoriserEspaceDefaut = (compte: string | undefined, id: EspaceId): boolean => {
  if (!compte) return false;
  try { localStorage.setItem(cle(compte), id); return true; } catch { return false; }
};

/**
 * Espace affiche : celui demande s'il est propose, sinon le defaut memorise
 * sur l'appareil, sinon celui du role (ESPACE_PAR_ROLE), sinon le premier.
 */
export const choisirEspace = (dispo: Espace[], demande: string | null | undefined, defaut: string | null, duRole: string | null = null): Espace | null =>
  dispo.find((e) => e.id === demande) ?? dispo.find((e) => e.id === defaut) ?? dispo.find((e) => e.id === duRole) ?? dispo[0] ?? null;

/** Debut du jour local, en horodatage ISO (filtre depuis_aujourdhui). */
export const debutDuJour = (d = new Date()) => new Date(d.getFullYear(), d.getMonth(), d.getDate()).toISOString();

/** Date locale du jour (AAAA-MM-JJ), pour les compteurs « aujourd'hui ». */
export const jourLocal = (d = new Date()) => {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
};
