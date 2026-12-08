// Table declarative des routes (lot T4, TD-02 : routeur maison v2, sans
// dependance ; doc 20 de la transformation directrice). Une seule source pour
// l'adresse francaise d'un ecran, son pilier, son libelle (menu, titre du
// navigateur, fil d'Ariane, recherche de pages) et le droit de lecture
// verifie avant tout rendu. La RLS reste la protection reelle : la garde
// cote client evite seulement d'ouvrir un ecran que le serveur refuserait.
//
// `vue` reste l'identifiant interne historique (D-090) : les 125 fichiers qui
// construisent des adresses par routeDetail(vue, id) ne changent pas, seule
// l'adresse produite change (`#/vehicles/v1` devient `/flotte/engins/v1`).
// Ce fichier ne depend ni de React ni du routeur (teste par vitest).

export type Pilier =
  | 'accueil' | 'pilotage' | 'operations' | 'flotte' | 'maintenance'
  | 'carburant' | 'achats' | 'finance' | 'rh-hse' | 'admin' | 'editeur';

/** Dix sections du menu (doc 19 section 3, KD-10), dans l'ordre des jalons. */
export const PILIERS: { id: Pilier; libelle: string; segment: string }[] = [
  { id: 'accueil', libelle: 'Accueil', segment: '' },
  { id: 'pilotage', libelle: 'Pilotage', segment: 'pilotage' },
  { id: 'operations', libelle: 'Opérations', segment: 'operations' },
  { id: 'flotte', libelle: 'Flotte', segment: 'flotte' },
  { id: 'maintenance', libelle: 'Maintenance', segment: 'maintenance' },
  { id: 'carburant', libelle: 'Carburant', segment: 'carburant' },
  { id: 'achats', libelle: 'Achats et stocks', segment: 'achats' },
  { id: 'finance', libelle: 'Contrats et finance', segment: 'finance' },
  { id: 'rh-hse', libelle: 'RH et HSE', segment: 'rh-hse' },
  { id: 'admin', libelle: 'Administration', segment: 'admin' },
  { id: 'editeur', libelle: 'Publisher Center', segment: 'editeur' },
];

/** Droit de lecture : tout compte connecte, ou l'un des modules cites (has_module_view). */
export type DroitRoute = 'connecte' | string[];

export interface DefRoute {
  vue: string;
  /** Adresse sans `#`, segments francais (doc 20 section 3). */
  chemin: string;
  pilier: Pilier;
  libelle: string;
  droit: DroitRoute;
  /** Hors menu, adresse conservee avec bandeau (doc 20 section 3.11). */
  horsMenu?: 'plus-tard' | 'non-repris' | 'cache';
  /** Sous-titre de l'en-tete quand il differe du libelle. */
  sousTitre?: string;
  /**
   * Sous-page d'un ecran decoupe (lot T4 restes : Administration, Dispatch) :
   * entree du menu mise en evidence et module du fil d'Ariane.
   */
  parent?: string;
}

const d = (vue: string, chemin: string, pilier: Pilier, libelle: string, droit: DroitRoute, extra: Partial<DefRoute> = {}): DefRoute =>
  ({ vue, chemin, pilier, libelle, droit, ...extra });

// Droits repris tels quels de l'ancienne table modulePermissionMap
// (AuthContext, D-012, D-036, D-065, D-078) : aucun droit n'est elargi ni
// restreint par ce lot.
export const ROUTES: DefRoute[] = [
  // 1. Accueil
  d('mon-travail', '/mon-travail', 'accueil', 'Mon travail', 'connecte', { sousTitre: 'Mon travail : validations, alertes et échéances' }),
  d('dashboard', '/tableau-de-bord', 'accueil', 'Tableau de bord', 'connecte', { sousTitre: 'Vue globale des opérations de transport de bauxite' }),
  d('mes-validations', '/validations', 'accueil', 'Mes validations', ['dashboard']),
  d('notifications', '/notifications', 'accueil', 'Notifications', ['dashboard'], { horsMenu: 'cache' }),
  // Enterprise : l'etat de la licence de son organisation. Reserve a l'editeur
  // (D-259 : les utilisateurs clients ne voient pas la licence) ; adresse
  // conservee pour l'editeur, hors menu.
  d('ma-licence', '/ma-licence', 'editeur', 'Ma licence', ['editeur'], { horsMenu: 'cache' }),
  d('securite-compte', '/mon-compte/securite', 'accueil', 'Sécurité du compte', 'connecte', { horsMenu: 'cache' }),
  d('saisies-hors-ligne', '/mon-compte/saisies-hors-ligne', 'accueil', 'Saisies hors connexion', 'connecte', { horsMenu: 'cache' }),
  d('quick-actions', '/actions-rapides', 'accueil', 'Actions rapides', ['dashboard'], { horsMenu: 'cache' }),
  // Lot S1 (D-260 proposee) : liste complete des ecrans autorises, ouverte par
  // le lien « Tous les modules » du menu (navigation par niveaux, niveaux.ts).
  d('tous-les-modules', '/tous-les-modules', 'accueil', 'Tous les modules', 'connecte', { horsMenu: 'cache' }),
  // Lot S3 (D-262 proposee) : saisies rapides du terrain, un ecran court par
  // operation (niveau 1 des roles de terrain, Mon travail, fiche du camion).
  // Droit de lecture du module de la saisie ; l'ecriture reste au serveur.
  d('saisies-rapides', '/saisie-rapide', 'accueil', 'Saisies rapides', 'connecte', { horsMenu: 'cache' }),
  d('saisie-chargement', '/saisie-rapide/chargement', 'operations', 'Déclarer un chargement', ['trips'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('saisie-dechargement', '/saisie-rapide/dechargement', 'operations', 'Déclarer un déchargement', ['trips'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('saisie-releve-km', '/saisie-rapide/releve-km', 'operations', 'Relevé kilométrique rapide', ['trips'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('saisie-panne', '/saisie-rapide/panne', 'maintenance', 'Signaler une panne', ['maintenance', 'vehicles'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('saisie-plein', '/saisie-rapide/pleins', 'carburant', 'Enregistrer les pleins du poste', ['fuel'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('saisie-pointage', '/saisie-rapide/pointage', 'flotte', 'Pointer les heures des engins', ['vehicles'], { horsMenu: 'cache', parent: 'saisies-rapides' }),
  d('introuvable', '/introuvable', 'accueil', 'Page introuvable', 'connecte', { horsMenu: 'cache' }),
  // 2. Pilotage
  d('centre-pilotage', '/pilotage/commandement', 'pilotage', 'Centre de pilotage', ['dashboard']),
  d('alerts', '/pilotage/controle', 'pilotage', 'Centre des décisions', ['reports']),
  d('reports', '/pilotage/rapports', 'pilotage', 'Rapports', ['reports']),
  d('fleet-health', '/pilotage/analyses/flotte', 'pilotage', 'Analyses de la flotte', ['reports']),
  d('tco-analysis', '/pilotage/analyses/cout-tonne', 'pilotage', 'Coût par engin', ['reports']),
  d('cycles', '/pilotage/cycles', 'pilotage', 'Cycles et files d\'attente', ['trips']),
  d('jumeau-numerique', '/pilotage/jumeau', 'pilotage', 'Jumeau numérique', ['trips', 'gps_tracking']),
  // D-244 : previsions et proposition optimisee du dispatch (page a part).
  d('previsions', '/pilotage/previsions', 'pilotage', 'Prévisions et optimisation', ['trips', 'planning', 'maintenance', 'fuel']),
  // 3. Operations (chaine J1)
  d('planification', '/operations/planification', 'operations', 'Planification', ['planning']),
  d('postes', '/operations/postes', 'operations', 'Postes de travail', ['trips']),
  // D-240 (lot M7) : ecran telephone du chef de poste, ouvert depuis Mon travail (hors menu).
  d('mon-poste-chef', '/operations/mon-poste', 'operations', 'Mon poste', ['trips'], { horsMenu: 'cache', parent: 'postes' }),
  d('dispatch', '/operations/dispatch', 'operations', 'Dispatch', ['trips']),
  // Sous-pages du Dispatch (lot T4 restes) : memes donnees, meme droit.
  ...([
    ['recommandations', 'Recommandations'], ['ressources', 'Ressources'], ['simulation', 'Simulation'],
    ['voyages', 'Voyages par état'], ['supervision', 'Supervision'], ['shift', 'Shift et préparation'], ['journal', 'Journal'],
  ] as const).map(([seg, lib]) => d(`dispatch-${seg}`, `/operations/dispatch/${seg}`, 'operations', `Dispatch : ${lib.toLowerCase()}`, ['trips'],
    { horsMenu: 'cache', parent: 'dispatch', sousTitre: `Dispatch : ${lib.toLowerCase()}` })),
  d('trips', '/operations/voyages', 'operations', 'Voyages & Rotations', ['trips']),
  d('kilometrage', '/operations/kilometrage', 'operations', 'Kilométrage', ['trips']),
  d('tickets-cbg', '/operations/pesee', 'operations', 'Pesée CBG', ['trips']),
  d('fiches', '/operations/fiches', 'operations', 'Fiches terrain', ['trips'], { horsMenu: 'cache' }),
  d('evenements-terrain', '/operations/evenements', 'operations', 'Événements terrain', ['trips', 'maintenance', 'gps_tracking']),
  // D-242 : carte des incidents, immobilisations et defauts (position a l'heure de la declaration).
  d('carte-evenements', '/operations/carte-evenements', 'operations', 'Carte des événements', ['trips', 'maintenance', 'gps_tracking']),
  d('operations-anomalies', '/operations/anomalies', 'operations', 'Anomalies et écarts', ['trips', 'invoices']),
  d('operations-journal', '/operations/journal', 'operations', 'Journal des événements', ['trips']),
  d('operations-controles', '/operations/controles', 'operations', 'Contrôles et clôtures', ['trips']),
  // D-234 : charge par rotation et messages courts des chauffeurs.
  d('operations-charge', '/operations/charge', 'operations', 'Charge par rotation', ['trips']),
  d('operations-messages', '/operations/messages', 'operations', 'Messages des chauffeurs', ['trips']),
  // 4. Flotte
  d('vehicles', '/flotte/engins', 'flotte', 'Véhicules et engins', ['vehicles']),
  d('drivers', '/flotte/chauffeurs', 'flotte', 'Chauffeurs', ['drivers']),
  d('habilitations', '/flotte/habilitations', 'flotte', 'Habilitations chauffeurs', ['drivers']),
  d('documents', '/flotte/documents', 'flotte', 'Documents', ['vehicles']),
  d('appareils', '/flotte/appareils', 'flotte', 'Appareils', ['vehicles']),
  d('tires', '/flotte/pneus', 'flotte', 'Pneus', ['vehicles']),
  // Lot S3 (demande de la session mobile) : au menu (niveau 1 du chef de parc, niveau 2 sinon).
  d('terrain-pneus', '/flotte/pneus-terrain', 'flotte', 'Pneus sur le terrain', ['vehicles']),
  // GPS de la tablette (D-147) : entrees remises au menu.
  d('gps-tracking', '/flotte/suivi-gps', 'flotte', 'Suivi GPS', ['gps_tracking']),
  d('fleet-intelligence', '/flotte/intelligence', 'flotte', 'Intelligence flotte', ['gps_tracking']),
  d('route-history', '/flotte/historique-trajets', 'flotte', 'Historique des trajets', ['gps_tracking']),
  d('geofencing', '/flotte/georeperage', 'flotte', 'Géorepérage', ['gps_tracking']),
  // 5. Maintenance
  d('immobilisations', '/maintenance/immobilisations', 'maintenance', 'Immobilisations', ['maintenance']),
  d('interventions-loueur', '/maintenance/interventions', 'maintenance', 'Interventions Neemba', ['maintenance']),
  d('maintenance', '/maintenance/ordres', 'maintenance', 'Ordres de travail', ['maintenance']),
  // D-240 (lot M7) : demandes d'intervention interne du terrain a l'atelier KOGON (hors menu, depuis Mon travail).
  d('demandes-atelier', '/maintenance/demandes', 'maintenance', "Demandes d'intervention interne", ['maintenance', 'vehicles'], { horsMenu: 'cache', parent: 'maintenance' }),
  d('preventive', '/maintenance/preventif', 'maintenance', 'Préventif', ['maintenance']),
  // 6. Carburant
  d('fuel', '/carburant/distribution', 'carburant', 'Distribution aux engins', ['fuel']),
  d('livraisons-cbg', '/carburant/livraisons', 'carburant', 'Livraisons et factures CBG', ['fuel']),
  d('fuel-stocks', '/carburant/cuves', 'carburant', 'Réceptions, cuves et inventaires', ['fuel']),
  d('fuel-citernes', '/carburant/citernes', 'carburant', 'Citernes et aires de distribution', ['fuel']),
  d('fuel-dashboard', '/carburant/analyse', 'carburant', 'Analyse carburant', ['fuel']),
  d('fuel-anomalies', '/carburant/anomalies', 'carburant', 'Anomalies', ['fuel']),
  // Saisies terrain sur telephone (D-241), ouvertes depuis les espaces de « Mon travail ».
  d('terrain-carburant', '/carburant/terrain', 'carburant', 'Carburant sur le terrain', ['fuel'], { horsMenu: 'cache' }),
  // 7. Achats et stocks
  d('stock', '/achats/stocks', 'achats', 'Stocks', ['stock']),
  d('purchases', '/achats/commandes', 'achats', 'Achats', ['purchases'], { horsMenu: 'cache' }), // D-269 : hors menu operationnel
  d('suppliers', '/achats/fournisseurs', 'achats', 'Fournisseurs', ['purchases']),
  d('moyens-generaux', '/achats/moyens-generaux', 'achats', 'Moyens généraux et patrimoine', ['stock'], { horsMenu: 'cache' }), // D-269 : hors menu operationnel
  d('terrain-magasin', '/achats/magasin-terrain', 'achats', 'Magasin sur le terrain', ['stock'], { horsMenu: 'cache' }),
  // 8. Contrats et finance
  d('contrats', '/finance/contrats', 'finance', 'Dossier contractuel', ['contracts'], { horsMenu: 'cache' }), // D-269 : hors menu operationnel
  d('engagements', '/finance/engagements', 'finance', 'Engagements et rapport', ['contracts']),
  d('comites', '/finance/comites', 'finance', 'Comités de contrat', ['contracts']),
  d('reconciliation', '/finance/rapprochements', 'finance', 'Réconciliation mensuelle', ['invoices']),
  d('invoices', '/finance/factures', 'finance', 'Facturation', ['invoices']),
  d('recouvrement', '/finance/recouvrement', 'finance', 'Recouvrement', ['invoices']),
  d('manque-a-gagner', '/finance/manque-a-gagner', 'finance', 'Revenu admis et manque à gagner', ['invoices', 'contracts']),
  d('tarifs-couts', '/finance/tarifs-couts', 'finance', 'Tarifs et coûts', ['contracts']),
  d('factures-neemba', '/finance/factures-neemba', 'finance', 'Contrôle factures Neemba', ['contracts']),
  d('evaluation-loueur', '/finance/evaluation-neemba', 'finance', 'Évaluation Neemba', ['contracts']),
  d('paiements', '/finance/paiements', 'finance', 'Paiements fournisseurs', ['invoices']),
  d('budgets', '/finance/budgets', 'finance', 'Budgets et comptabilité', ['costs', 'invoices', 'reports', 'contracts'], { horsMenu: 'cache' }), // D-269 : hors menu operationnel
  d('costs', '/finance/couts', 'finance', 'Coûts', ['costs']),
  // 9. RH et HSE
  d('hr-employees', '/rh-hse/employes', 'rh-hse', 'Employés', ['hr']),
  d('hr-attendance', '/rh-hse/presences', 'rh-hse', 'Présences', ['hr']),
  d('hr-payroll', '/rh-hse/paie', 'rh-hse', 'Paie (non reprise)', ['hr'], { horsMenu: 'non-repris' }),
  d('controles-depart', '/rh-hse/controles-depart', 'rh-hse', 'Contrôles avant départ', ['trips']),
  d('prises-poste', '/rh-hse/prises-poste', 'rh-hse', 'Prises de poste HSE', ['hse']),
  d('derogations-carburant', '/rh-hse/derogations-carburant', 'rh-hse', 'Dérogations de distribution carburant', ['hse', 'fuel']),
  d('incidents', '/rh-hse/incidents', 'rh-hse', 'Incidents', ['reports']),
  d('hse-prevention', '/rh-hse/prevention', 'rh-hse', 'Prévention HSE', ['trips']),
  // 10. Administration (Sites, Shifts, Infrastructures : KD-10)
  d('settings', '/admin/parametres', 'admin', 'Paramètres', ['settings']),
  // Pages de l'Administration (lot T4 restes, ex-onglets de Parametres).
  ...([
    ['utilisateurs', 'utilisateurs', 'Utilisateurs'], ['organisations', 'organisations', 'Organisations'],
    ['affectations', 'affectations', 'Affectations multisites'], ['delegations', 'delegations', 'Délégations'],
    ['connexions', 'journal-connexions', 'Journal de connexion'], ['referentiels', 'referentiels', 'Référentiels et numérotation'],
    ['catalogue-fiches', 'catalogue-fiches', 'Catalogue des fiches et cachets'], ['pneus', 'pneus', 'Paramétrage des pneus'],
    ['reglages', 'reglages', 'Réglages généraux'],
  ] as const).map(([id, seg, lib]) => d(`admin-${id}`, `/admin/${seg}`, 'admin', lib, ['settings'], { horsMenu: 'cache', parent: 'settings' })),
  d('sites', '/admin/sites', 'admin', 'Sites', ['settings']),
  d('shifts', '/admin/shifts', 'admin', 'Shifts', ['settings', 'planning', 'trips']),
  d('infrastructures', '/admin/infrastructures', 'admin', 'Infrastructures et fermetures', ['trips']),
  // Plans de site recales, pistes et zones importees (D-206 proposee)
  d('plans-site', '/admin/plans', 'admin', 'Plans de site', ['settings', 'trips']),
  d('delais', '/admin/delais', 'admin', 'Délais des fiches', ['settings']),
  // Version minimale d'application (D-210 proposee)
  d('versions-application', '/admin/versions-application', 'admin', 'Versions minimales d\'application', ['settings']),
  // 11. Publisher Center (programme SIGTB ENTERPRISE) : reserve aux comptes
  // de l'editeur (module 'editeur', attribue seulement aux comptes de
  // comptes_editeur ; le moteur de licences fait le reste).
  d('editeur-licences', '/editeur/licences', 'editeur', 'Licences', ['editeur']),
  d('editeur-catalogue', '/editeur/catalogue', 'editeur', 'Catalogue', ['editeur']),
  d('editeur-support', '/editeur/support', 'editeur', 'Support et versions', ['editeur']),
  // Hors menu, adresse conservee (doc 20 section 3.11)
  d('iot-dashboard', '/plus-tard/capteurs', 'pilotage', 'Capteurs IoT (plus tard)', ['reports'], { horsMenu: 'plus-tard' }),
  d('fuel-sensors', '/plus-tard/jauges', 'carburant', 'Jauges connectées (plus tard)', ['fuel'], { horsMenu: 'plus-tard' }),
  d('esg-tracking', '/non-repris/environnement', 'rh-hse', 'Environnement (non repris)', ['reports'], { horsMenu: 'non-repris' }),
];

/** Ecran d'arrivee (`/`) : l'espace « Mon travail » du profil (doc 16, doc 20 3.1). */
export const VUE_ACCUEIL = 'mon-travail';
export const VUE_INTROUVABLE = 'introuvable';

/**
 * Droits d'entrees qui ne sont pas des routes (onglets d'ecrans fusionnes,
 * D-139) : lus par canAccessModule.
 */
export const DROITS_COMPLEMENTAIRES: Record<string, string[]> = {
  'mon-poste': ['contracts'],
  'catalogue-fiches': ['dashboard'],
  operations: ['trips'],
  'predictive-maintenance': ['reports'],
  'driver-behavior': ['reports'],
};

/**
 * Anciennes vues (D-139) : vue retiree -> ecran equivalent. `liste` : seule
 * la liste est redirigee (les pages d'une fiche, /operations/fiches/<id>,
 * restent ouvertes depuis les modules et Mes validations).
 */
export const ANCIENNES_VUES: Record<string, { vue: string; onglet?: string; liste?: boolean }> = {
  'op-planification': { vue: 'planification' },
  'op-postes': { vue: 'postes' },
  'op-dispatch': { vue: 'dispatch' },
  'op-voyages': { vue: 'trips' },
  'op-fiches': { vue: 'mes-validations' },
  'op-pesee': { vue: 'tickets-cbg' },
  'op-supervision': { vue: 'centre-pilotage' },
  operations: { vue: 'centre-pilotage', onglet: 'operations', liste: true },
  fiches: { vue: 'mes-validations', liste: true },
  'catalogue-fiches': { vue: 'admin-catalogue-fiches' },
  'mon-poste': { vue: 'mon-travail' },
  'predictive-maintenance': { vue: 'fleet-health', onglet: 'fiabilite' },
  'driver-behavior': { vue: 'fleet-health', onglet: 'chauffeurs' },
};

/**
 * Alias d'adresse sans `#` (doc 20) : chemin -> ecran et requete fixee.
 * `/operations/rotations/:id` : la rotation est le rang d'un voyage dans le
 * shift du camion, pas un objet distinct (glossaire).
 */
export const ALIAS_CHEMINS: { chemin: string; vue: string; requete?: Record<string, string> }[] = [
  { chemin: '/flotte/camions', vue: 'vehicles' },
  { chemin: '/operations/rotations', vue: 'trips' },
];

/**
 * Prefixes servis par le serveur web ou la pile Supabase (Caddy) : aucune
 * route d'interface ne doit les utiliser, sinon un rechargement ouvrirait
 * l'API au lieu de l'application.
 */
export const PREFIXES_RESERVES = ['/auth', '/rest', '/storage', '/functions', '/realtime', '/pg', '/graphql', '/assets', '/aide'];

export const estPrefixeReserve = (chemin: string) =>
  PREFIXES_RESERVES.some((p) => chemin === p || chemin.startsWith(`${p}/`));

const PAR_VUE = new Map(ROUTES.map((r) => [r.vue, r]));

export const routeDeVue = (vue: string): DefRoute | undefined => PAR_VUE.get(vue);

const segmentsDe = (chemin: string) => chemin.split('/').filter(Boolean);

interface Correspondance { vue: string; requete: Record<string, string>; reste: string[] }

// Du plus long au plus court : `/pilotage/analyses/flotte` avant un eventuel
// `/pilotage/analyses`.
const MOTIFS: { segments: string[]; vue: string; requete: Record<string, string> }[] = [
  ...ROUTES.map((r) => ({ segments: segmentsDe(r.chemin), vue: r.vue, requete: {} })),
  ...ALIAS_CHEMINS.map((a) => ({ segments: segmentsDe(a.chemin), vue: a.vue, requete: a.requete ?? {} })),
].sort((a, b) => b.segments.length - a.segments.length);

/**
 * Ecran d'un chemin deja decoupe en segments : correspondance du plus long
 * prefixe ; la racine d'un pilier ouvre sa premiere entree du menu ; `null`
 * si aucun ecran ne correspond.
 */
export const correspondance = (segments: string[]): Correspondance | null => {
  if (segments.length === 0) return { vue: VUE_ACCUEIL, requete: {}, reste: [] };
  for (const m of MOTIFS) {
    if (m.segments.length <= segments.length && m.segments.every((s, i) => s === segments[i])) {
      return { vue: m.vue, requete: m.requete, reste: segments.slice(m.segments.length) };
    }
  }
  if (segments.length === 1) {
    const pilier = PILIERS.find((p) => p.segment && p.segment === segments[0]);
    const premiere = pilier && ROUTES.find((r) => r.pilier === pilier.id && !r.horsMenu);
    if (premiere) return { vue: premiere.vue, requete: {}, reste: [] };
  }
  return null;
};

/** Droit de lecture d'une vue, d'une entree d'onglet ou d'une ancienne vue ; null si inconnue. */
export const droitDeVue = (vue: string): DroitRoute | null => {
  const r = PAR_VUE.get(vue);
  if (r) return r.droit;
  return DROITS_COMPLEMENTAIRES[vue] ?? null;
};

/** Libelle d'un ecran (titre du navigateur, entete, fil d'Ariane). */
export const libelleDeVue = (vue: string): string | null => PAR_VUE.get(vue)?.libelle ?? null;

export const pilierDeVue = (vue: string) => {
  const r = PAR_VUE.get(vue);
  return r ? PILIERS.find((p) => p.id === r.pilier) ?? null : null;
};
