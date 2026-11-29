// Espaces par metier de « Mon travail » (lot M5, D-230) : accueil concu pour
// le telephone. Aucun nouveau role : les espaces proposes a un compte se
// deduisent de ses droits reels (has_module_view / has_module_write, lus
// cote client par useAuth). Chaque tuile ouvre un ecran EXISTANT et porte un
// compteur lu dans une table ou une vue existante (RLS et perimetre de site
// appliques par le serveur) ; sans compteur, la tuile affiche « - » et le dit.
// Fichier pur (sans React), teste par vitest.

import { adresseCanonique, ecrireRoute, routeListe, routeNouveau } from '../ui/routeur';

/** Page « Saisir une fiche » d'un module (meme adresse que routeSaisieFiche du socle, sans dependance au client Supabase). */
export const routeSaisieFiche = (vue: string) => adresseCanonique(`#/${vue}/fiche/saisir`);

export type EspaceId = 'production' | 'chef-poste' | 'carburant' | 'magasin' | 'pneus' | 'maintenance';

export type Filtre =
  | { op: 'eq'; col: string; val: string }
  | { op: 'in'; col: string; val: string[] }
  | { op: 'aujourdhui'; col: string };

/** Compteur : nombre exact de lignes d'une table ou vue existante (count exact, head). */
export interface DefCompteur { table: string; filtres: Filtre[]; libelle: string }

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
}

export interface Espace {
  id: EspaceId;
  libelle: string;
  description: string;
  /** Module principal : l'espace est propose si le compte le lit. */
  module: string;
  /** Droit supplementaire exige (chef de poste : approbation des voyages). */
  approbation?: boolean;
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
  id: 'demande-atelier', libelle: "Signaler une panne à l'atelier", aide: "Demande d'intervention interne (D-240)", vers: routeNouveau('demandes-atelier'), vue: 'demandes-atelier',
  compteur: { table: 'demandes_atelier', libelle: "demandes à l'atelier non traitées (visibles par vous)", filtres: [{ op: 'in', col: 'statut', val: ['nouvelle', 'prise_en_charge'] }] },
};
const nouveauObjet = (vue: string, objet: string) => ecrireRoute({ vue, mode: 'nouveau', requete: { objet } });
const SCANNER = 'Action sans compteur : ouvre la caméra pour lire une étiquette QR.';

export const ESPACES: Espace[] = [
  {
    id: 'production', libelle: 'Production', module: 'trips', tableauDeBord: 'production',
    description: 'Pointeur : poste du jour, rotations, étapes à confirmer, fiches du poste, relevés et tickets.',
    tuiles: [
      { id: 'postes', libelle: 'Poste du jour', aide: 'Postes ouverts, équipe et consignes', vers: routeListe('postes'), vue: 'postes', compteur: POSTES_DU_JOUR },
      { id: 'rotations', libelle: 'Rotations en cours', aide: 'Voyages entre chargement et déchargement', vers: routeListe('trips'), vue: 'trips',
        compteur: { table: 'trips', libelle: 'rotations en cours', filtres: [{ op: 'in', col: 'etat', val: ETATS_ROTATION_EN_COURS }] } },
      { id: 'etapes', libelle: 'Étapes à confirmer', aide: 'Déclarées par les tablettes (D-213)', vers: routeListe('mes-validations'), vue: 'mes-validations', compteur: ETAPES_A_CONFIRMER },
      { id: 'fr', libelle: 'Saisir une fiche FR', aide: 'Fiche de rotation du poste', vers: routeSaisieFiche('trips'), vue: 'trips', ecriture: 'trips', compteur: fichesASaisir('rotations', 'FR') },
      { id: 'fp', libelle: 'Saisir une fiche FP', aide: 'Pointage des engins', vers: routeSaisieFiche('vehicles'), vue: 'vehicles', ecriture: 'trips', compteur: fichesASaisir('pointage_engins', 'FP') },
      { id: 'km', libelle: 'Relevé kilométrique', aide: 'Compteurs des voyages', vers: routeListe('kilometrage'), vue: 'kilometrage', ecriture: 'trips', compteur: fichesASaisir('releve_kilometrique', 'FKM') },
      { id: 'ticket', libelle: 'Ticket CBG', aide: 'Relevé de pesée de l\'agent (FCBG)', vers: routeSaisieFiche('tickets-cbg'), vue: 'tickets-cbg', ecriture: 'trips', compteur: fichesASaisir('collecte_tickets', 'FCBG') },
      { id: 'probleme', libelle: 'Déclarer un problème', aide: 'Panne, accident, anomalie (D-216)', vers: routeNouveau('evenements-terrain'), vue: 'evenements-terrain', compteur: A_QUALIFIER },
      DEMANDE_ATELIER,
    ],
  },
  {
    id: 'chef-poste', libelle: 'Chef de poste', module: 'trips', approbation: true, tableauDeBord: 'supervision',
    description: 'Superviseur : vue du poste, fiches à contrôler, validations, clôture et consignes.',
    tuiles: [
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
    ],
  },
  {
    id: 'carburant', libelle: 'Carburant', module: 'fuel', tableauDeBord: 'carburant',
    description: 'Pompiste : distribution, réception CBG, inventaire de cuve, transfert.',
    tuiles: [
      { id: 'fc', libelle: 'Distribution (FC)', aide: 'Saisir la fiche de distribution', vers: routeSaisieFiche('fuel'), vue: 'fuel', ecriture: 'fuel', compteur: fichesASaisir('carburant', 'FC') },
      { id: 'reception', libelle: 'Réception CBG', aide: 'Livraison de carburant', vers: routeNouveau('livraisons-cbg'), vue: 'livraisons-cbg', ecriture: 'fuel', compteur: fichesASaisir('livraison_carburant', 'FCL') },
      { id: 'inventaire', libelle: 'Inventaire de cuve', aide: 'Jaugeage (FJC)', vers: nouveauObjet('fuel-stocks', 'inventaire'), vue: 'fuel-stocks', ecriture: 'fuel', compteur: fichesASaisir('inventaire_cuve', 'FJC') },
      { id: 'transfert', libelle: 'Transfert entre cuves', aide: 'Fiche FTC', vers: nouveauObjet('fuel-stocks', 'transfert'), vue: 'fuel-stocks', ecriture: 'fuel', compteur: fichesASaisir('transfert_cuves', 'FTC') },
      // D-241 : saisie directe sur telephone, sans reseau (file hors ligne).
      { id: 'terrain', libelle: 'Saisie sur le terrain', aide: 'Réception CBG, inventaire, transfert, même sans réseau', vers: routeListe('terrain-carburant'), vue: 'terrain-carburant', ecriture: 'fuel',
        sansCompteur: 'Action sans compteur : saisie directe, envoyée dès que le réseau revient.' },
    ],
  },
  {
    id: 'magasin', libelle: 'Magasin', module: 'stock', tableauDeBord: 'stocks',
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
    id: 'pneus', libelle: 'Pneus', module: 'vehicles', tableauDeBord: 'pneus',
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
    id: 'maintenance', libelle: 'Maintenance', module: 'maintenance', tableauDeBord: 'maintenance',
    description: 'Immobilisations, interventions Neemba, ordres de travail, remise en service.',
    tuiles: [
      { id: 'immobilisations', libelle: 'Immobilisations ouvertes', aide: 'Engins arrêtés', vers: routeListe('immobilisations'), vue: 'immobilisations',
        compteur: { table: 'immobilisations', libelle: 'immobilisations ouvertes', filtres: [{ op: 'eq', col: 'statut', val: 'ouverte' }] } },
      { id: 'interventions', libelle: 'Interventions Neemba', aide: 'Demandées, en cours, terminées à valider', vers: routeListe('interventions-loueur'), vue: 'interventions-loueur',
        compteur: { table: 'v_interventions_loueur', libelle: 'interventions non remises en service', filtres: [{ op: 'in', col: 'statut', val: ['demandee', 'prise_en_charge', 'terminee'] }] } },
      { id: 'ordres', libelle: 'Ordres de travail', aide: 'Ouverts et en cours', vers: routeListe('maintenance'), vue: 'maintenance',
        compteur: { table: 'maintenance_orders', libelle: 'ordres ouverts ou en cours', filtres: [{ op: 'in', col: 'status', val: ['open', 'in_progress'] }] } },
      { id: 'demandes', libelle: "Demandes à l'atelier", aide: 'Pannes signalées par le terrain (D-240)', vers: routeListe('demandes-atelier'), vue: 'demandes-atelier',
        compteur: DEMANDE_ATELIER.compteur },
      { id: 'carte', libelle: 'Carte des événements', aide: 'Immobilisations et pannes, position à la déclaration (D-242)', vers: routeListe('carte-evenements'), vue: 'carte-evenements',
        compteur: { table: 'v_carte_immobilisations', libelle: 'immobilisations ouvertes sur la carte', filtres: [] } },
      { id: 'remise', libelle: 'Remise en service (FRET)', aide: 'Fiche de retour atelier', vers: routeSaisieFiche('immobilisations'), vue: 'immobilisations', ecriture: 'maintenance', compteur: fichesASaisir('retour_atelier', 'FRET') },
    ],
  },
];

export interface Droits {
  peutLire: (vue: string) => boolean;
  a: (module: string, action: 'view' | 'create' | 'approve') => boolean;
}

/** Tuiles visibles : ecran lisible et, pour une saisie, droit d'ecriture du module. */
export const tuilesVisibles = (e: Espace, d: Droits): Tuile[] =>
  e.tuiles.filter((t) => d.peutLire(t.vue) && (!t.ecriture || d.a(t.ecriture, 'create')));

/** Espaces proposes : module lu, approbation si exigee, au moins une tuile visible. */
export const espacesDisponibles = (d: Droits): Espace[] =>
  ESPACES.filter((e) => d.a(e.module, 'view') && (!e.approbation || d.a(e.module, 'approve')) && tuilesVisibles(e, d).length > 0);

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

/** Espace affiche : celui demande s'il est propose, sinon le defaut memorise, sinon le premier. */
export const choisirEspace = (dispo: Espace[], demande: string | null | undefined, defaut: string | null): Espace | null =>
  dispo.find((e) => e.id === demande) ?? dispo.find((e) => e.id === defaut) ?? dispo[0] ?? null;

/** Date locale du jour (AAAA-MM-JJ), pour les compteurs « aujourd'hui ». */
export const jourLocal = (d = new Date()) => {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}`;
};
