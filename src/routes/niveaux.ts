// Navigation par niveaux et accueil par role (lot S1, D-260 proposee ; mandat
// de simplification du 2026-11-29, sections 5.5, 9 et 11). Fichier de
// configuration lisible : il CLASSE les ecrans de la table des routes
// (catalogue.ts) pour l'affichage, il ne donne ni ne retire aucun droit.
// Une entree ne s'affiche que si le compte la lit (canAccessModule, miroir de
// has_module_view) ; un ecran absent du niveau 1 d'un role reste au niveau 2
// ou 3, et tout ecran autorise reste dans « Tous les modules ».
//
//   Niveau 1 « Mon travail » : l'accueil, puis 4 a 8 ecrans quotidiens du role,
//            toujours visibles en tete du menu.
//   Niveau 2 « Suivi et contrôle » : gestion, rapprochements, validations,
//            rapports, tableaux de bord ; regroupe par processus, replie.
//   Niveau 3 « Administration et avancé » : referentiels, parametres,
//            licences, editeur, historiques techniques ; replie, en bas.
//
// Fichier pur (sans React), teste par vitest (niveaux.test.ts).

import { ROUTES, VUE_ACCUEIL, routeDeVue } from './catalogue';

/** Roles de l'enum public.user_role (base de reference et contrats_fondation). */
export type RoleConnu =
  | 'admin' | 'director' | 'operations_manager' | 'fleet_manager' | 'maintenance_chief'
  | 'logistician' | 'accountant' | 'driver' | 'contract_manager';

export const ROLES_CONNUS: RoleConnu[] = [
  'admin', 'director', 'operations_manager', 'fleet_manager', 'maintenance_chief',
  'logistician', 'accountant', 'driver', 'contract_manager',
];

/** Libelle francais du role (jamais le code a l'ecran). */
export const LIBELLES_ROLE: Record<RoleConnu, string> = {
  admin: 'Administrateur',
  director: 'Directeur',
  operations_manager: 'Responsable des opérations',
  fleet_manager: 'Responsable de flotte',
  maintenance_chief: 'Chef de maintenance',
  logistician: 'Logisticien',
  accountant: 'Comptable',
  contract_manager: 'Chargé de contrats et facturation',
  driver: 'Chauffeur',
};

export const libelleRole = (role: string | null | undefined): string =>
  (role && LIBELLES_ROLE[role as RoleConnu]) || 'Profil sans rôle connu';

export const estRoleConnu = (role: string | null | undefined): role is RoleConnu =>
  !!role && (ROLES_CONNUS as string[]).includes(role);

/**
 * Niveau 1 : ecrans quotidiens du role, dans l'ordre d'affichage, apres
 * « Mon travail ». Un ecran hors menu (horsMenu: 'cache') peut y figurer :
 * il est alors au menu pour ce role seulement (Mon poste, demandes a
 * l'atelier, carburant sur le terrain, saisies rapides du lot S3).
 */
export const QUOTIDIEN_PAR_ROLE: Record<RoleConnu, string[]> = {
  admin: ['mes-validations', 'saisies-rapides', 'dashboard', 'dispatch', 'trips', 'reconciliation', 'settings'],
  director: ['dashboard', 'centre-pilotage', 'alerts', 'reports', 'tco-analysis', 'invoices', 'mes-validations'],
  operations_manager: ['saisies-rapides', 'planification', 'mon-poste-chef', 'dispatch', 'trips', 'tickets-cbg', 'evenements-terrain', 'mes-validations'],
  // Lot S3 (demande de la session mobile) : saisies de terrain des pneus et du magasin au niveau 1 ; Mes validations reste
  // dans la barre du haut, sous « À faire maintenant » de Mon travail et au niveau 2 (Validations et contrôles).
  fleet_manager: ['saisies-rapides', 'vehicles', 'immobilisations', 'interventions-loueur', 'maintenance', 'drivers', 'tires', 'terrain-pneus'],
  maintenance_chief: ['demandes-atelier', 'maintenance', 'immobilisations', 'interventions-loueur', 'preventive', 'vehicles', 'stock', 'mes-validations'],
  logistician: ['saisies-rapides', 'livraisons-cbg', 'fuel-stocks', 'fuel', 'terrain-carburant', 'terrain-magasin', 'stock', 'trips'],
  accountant: ['reconciliation', 'tickets-cbg', 'invoices', 'recouvrement', 'paiements', 'factures-neemba', 'costs', 'mes-validations'],
  driver: ['trips', 'saisies-rapides', 'postes', 'kilometrage', 'vehicles', 'mes-validations'],
  contract_manager: ['tarifs-couts', 'engagements', 'reconciliation', 'invoices', 'factures-neemba', 'evaluation-loueur', 'comites', 'mes-validations'],
};

/** Role inconnu (ou profil sans role) : seulement ce que tout compte peut ouvrir. */
export const QUOTIDIEN_PAR_DEFAUT = ['mes-validations', 'dashboard'];

export interface GroupeNiveau { id: string; libelle: string; vues: string[] }

/** Niveau 2 « Suivi et contrôle » : un groupe par processus metier. */
export const SUIVI_ET_CONTROLE: GroupeNiveau[] = [
  { id: 'validations', libelle: 'Validations et contrôles', vues: ['mes-validations', 'operations-controles', 'prises-poste', 'derogations-carburant', 'controles-depart', 'hse-prevention'] },
  { id: 'problemes', libelle: 'Problèmes et anomalies', vues: ['evenements-terrain', 'carte-evenements', 'operations-anomalies', 'fuel-anomalies', 'incidents', 'alerts'] },
  { id: 'facturation', libelle: 'Mois à facturer', vues: ['tickets-cbg', 'reconciliation', 'invoices', 'manque-a-gagner', 'recouvrement', 'factures-neemba', 'paiements'] },
  { id: 'transport', libelle: 'Transport', vues: ['planification', 'postes', 'dispatch', 'trips', 'kilometrage', 'operations-charge', 'operations-messages'] },
  { id: 'parc', libelle: 'Parc et maintenance', vues: ['vehicles', 'drivers', 'habilitations', 'documents', 'tires', 'terrain-pneus', 'gps-tracking', 'immobilisations', 'interventions-loueur', 'maintenance', 'preventive'] },
  { id: 'carburant-stocks', libelle: 'Carburant et stocks', vues: ['fuel', 'livraisons-cbg', 'fuel-stocks', 'fuel-citernes', 'fuel-dashboard', 'stock'] },
  { id: 'contrats', libelle: 'Tarifs et coûts', vues: ['tarifs-couts', 'engagements', 'comites', 'evaluation-loueur', 'costs'] },
  { id: 'personnel', libelle: 'Personnel', vues: ['hr-employees', 'hr-attendance'] },
  { id: 'pilotage', libelle: 'Tableaux de bord et rapports', vues: ['dashboard', 'centre-pilotage', 'reports', 'fleet-health', 'tco-analysis', 'cycles', 'previsions'] },
];

/** Niveau 3 « Administration et avancé ». */
export const ADMINISTRATION_ET_AVANCE: GroupeNiveau[] = [
  { id: 'referentiels', libelle: 'Référentiels', vues: ['suppliers', 'sites', 'shifts', 'infrastructures', 'plans-site', 'appareils'] },
  { id: 'parametres', libelle: 'Paramètres', vues: ['settings', 'delais', 'versions-application'] },
  { id: 'technique', libelle: 'Suivi technique et historiques', vues: ['operations-journal', 'route-history', 'fleet-intelligence', 'geofencing', 'jumeau-numerique'] },
  { id: 'editeur', libelle: 'Publisher Center', vues: ['editeur-licences', 'editeur-catalogue', 'editeur-support'] },
];

/** Page « Tous les modules » (route du lot S1). */
export const VUE_TOUS_LES_MODULES = 'tous-les-modules';

export type NumeroNiveau = 1 | 2 | 3;

export const LIBELLES_NIVEAU: Record<NumeroNiveau, string> = {
  1: 'Mon travail',
  2: 'Suivi et contrôle',
  3: 'Administration et avancé',
};

/** Ecrans reserves aux comptes de l'editeur (est_editeur() cote serveur). */
export const estEcranEditeur = (vue: string) => routeDeVue(vue)?.pilier === 'editeur';

export const quotidienDuRole = (role: string | null | undefined): string[] =>
  estRoleConnu(role) ? QUOTIDIEN_PAR_ROLE[role] : QUOTIDIEN_PAR_DEFAUT;

export interface MenuParNiveaux {
  /** « Mon travail » puis les ecrans quotidiens lisibles. */
  niveau1: string[];
  niveau2: GroupeNiveau[];
  niveau3: GroupeNiveau[];
}

/**
 * Menu d'un compte : ecrans lisibles (`voit`, qui applique canAccessModule et
 * le masquage des ecrans editeur), classes par niveau. Un ecran quotidien du
 * role sort des niveaux 2 et 3 (pas de doublon) ; un groupe vide disparait.
 */
export const menuParNiveaux = (role: string | null | undefined, voit: (vue: string) => boolean): MenuParNiveaux => {
  const quotidien = quotidienDuRole(role).filter((v) => routeDeVue(v) && voit(v));
  const pris = new Set([VUE_ACCUEIL, ...quotidien]);
  const filtrer = (groupes: GroupeNiveau[]) => groupes
    .map((g) => ({ ...g, vues: g.vues.filter((v) => !pris.has(v) && voit(v)) }))
    .filter((g) => g.vues.length > 0);
  return { niveau1: [VUE_ACCUEIL, ...quotidien], niveau2: filtrer(SUIVI_ET_CONTROLE), niveau3: filtrer(ADMINISTRATION_ET_AVANCE) };
};

/** Niveau d'un ecran au menu pour ce role ; null si l'ecran n'est pas au menu. */
export const niveauDeVue = (vue: string, role: string | null | undefined): NumeroNiveau | null => {
  if (vue === VUE_ACCUEIL || quotidienDuRole(role).includes(vue)) return 1;
  if (SUIVI_ET_CONTROLE.some((g) => g.vues.includes(vue))) return 2;
  if (ADMINISTRATION_ET_AVANCE.some((g) => g.vues.includes(vue))) return 3;
  return null;
};

/**
 * Ecrans de « Tous les modules » : entrees du menu et ecrans ouverts depuis
 * Mon travail ou un module (horsMenu: 'cache'), hors page introuvable et hors
 * ecrans « plus tard » ou « non repris » (adresse conservee avec bandeau).
 */
export const ecransDuCatalogue = (voit: (vue: string) => boolean) =>
  ROUTES.filter((r) => r.vue !== 'introuvable' && r.vue !== VUE_TOUS_LES_MODULES
    && (!r.horsMenu || r.horsMenu === 'cache') && voit(r.vue));

/**
 * Espace de Mon travail propose a l'arrivee selon le role (et non le premier
 * de la liste) ; il ne s'applique que si l'espace est propose au compte.
 */
export const ESPACE_PAR_ROLE: Record<RoleConnu, string> = {
  admin: 'direction',
  director: 'direction',
  operations_manager: 'chef-poste',
  fleet_manager: 'flotte',
  maintenance_chief: 'maintenance',
  logistician: 'carburant',
  accountant: 'finance',
  driver: 'production',
  contract_manager: 'finance',
};

export const espaceDuRole = (role: string | null | undefined): string | null =>
  (estRoleConnu(role) ? ESPACE_PAR_ROLE[role] : null);

/**
 * Roles d'exploitation : l'espace « Chef de poste » leur est propose meme
 * sans droit d'approbation sur les voyages (affichage seulement : chaque tuile
 * reste filtree par les droits, le serveur refuse ce qui n'est pas permis).
 */
export const ROLES_EXPLOITATION: RoleConnu[] = ['operations_manager'];

/** Espace « Direction » : vue d'ensemble proposee a la direction et a l'administrateur. */
export const ROLES_DIRECTION: RoleConnu[] = ['admin', 'director'];

/**
 * Menu par sections (D-286, maquettes du proprietaire du 2026-12-08) : le
 * menu lateral est classe en sections metier (Accueil, Pilotage, Operations,
 * Flotte, Maintenance...), chacune repliable. Comme les niveaux, il ne donne
 * aucun droit : une entree n'apparait que si le compte lit l'ecran. Un ecran
 * hors menu (horsMenu: 'cache') n'apparait que s'il est au quotidien du role
 * (D-260) ; les ecrans retires par D-269 restent dans « Tous les modules ».
 */
export const SECTIONS_MENU: GroupeNiveau[] = [
  { id: 'accueil', libelle: 'Accueil', vues: ['mon-travail', 'dashboard', 'mes-validations', 'saisies-rapides'] },
  { id: 'pilotage', libelle: 'Pilotage', vues: ['centre-pilotage', 'alerts', 'reports', 'fleet-health', 'tco-analysis', 'cycles', 'jumeau-numerique', 'previsions'] },
  { id: 'operations', libelle: 'Opérations', vues: ['planification', 'postes', 'mon-poste-chef', 'dispatch', 'trips', 'kilometrage', 'tickets-cbg', 'evenements-terrain', 'carte-evenements', 'operations-controles', 'operations-anomalies', 'operations-charge', 'operations-messages'] },
  { id: 'flotte', libelle: 'Flotte', vues: ['vehicles', 'drivers', 'habilitations', 'documents', 'tires', 'terrain-pneus', 'gps-tracking'] },
  { id: 'maintenance', libelle: 'Maintenance', vues: ['immobilisations', 'interventions-loueur', 'maintenance', 'demandes-atelier', 'preventive'] },
  { id: 'carburant', libelle: 'Carburant et stocks', vues: ['fuel', 'livraisons-cbg', 'fuel-stocks', 'fuel-citernes', 'fuel-dashboard', 'fuel-anomalies', 'terrain-carburant', 'stock', 'terrain-magasin'] },
  { id: 'facturation', libelle: 'Facturation et coûts', vues: ['reconciliation', 'invoices', 'recouvrement', 'manque-a-gagner', 'paiements', 'factures-neemba', 'tarifs-couts', 'costs', 'engagements', 'comites', 'evaluation-loueur'] },
  { id: 'hse', libelle: 'HSE et personnel', vues: ['prises-poste', 'controles-depart', 'hse-prevention', 'derogations-carburant', 'incidents', 'hr-employees', 'hr-attendance'] },
  { id: 'administration', libelle: 'Administration', vues: ['settings', 'sites', 'shifts', 'infrastructures', 'plans-site', 'appareils', 'suppliers', 'delais', 'versions-application', 'operations-journal', 'route-history', 'fleet-intelligence', 'geofencing', 'editeur-licences', 'editeur-catalogue', 'editeur-support'] },
];

/** Sections repliees a l'arrivee (l'administration, en bas). */
export const SECTIONS_REPLIEES_PAR_DEFAUT = ['administration'];

export const menuParSections = (role: string | null | undefined, voit: (vue: string) => boolean): GroupeNiveau[] => {
  const quotidien = new Set(quotidienDuRole(role));
  const affichable = (v: string) => {
    const r = routeDeVue(v);
    if (!r || !voit(v)) return false;
    if (v === VUE_ACCUEIL) return true;
    return !r.horsMenu || (r.horsMenu === 'cache' && quotidien.has(v));
  };
  return SECTIONS_MENU
    .map((g) => ({ ...g, vues: g.vues.filter(affichable) }))
    .filter((g) => g.vues.length > 0);
};

// Menu des maquettes (D-286, habillage des images Carburant/Voyages retenu par
// le proprietaire le 2026-12-14) : quatre groupes (Accueil, Exploitation,
// Ressources, Gestion) d'entrees de module, plus l'administration. Chaque
// entree ouvre son ecran principal ; ses ecrans rattaches (membres) gardent
// l'entree en evidence et s'affichent sous elle quand on y est. Aucun ecran
// n'est perdu : tout ecran du catalogue est rattache a une entree ou reste
// dans « Tous les modules ». Une entree n'apparait que si le compte voit au
// moins un de ses ecrans (voitEcran), et elle ouvre le premier visible.

export type BadgeMenu = 'validations' | 'alertes';
export interface EntreeMenu { id: string; libelle: string; vue: string; membres: string[]; badge?: BadgeMenu; /** Ecrans listes sous l'entree (les autres membres n'apparaissent que s'ils sont ouverts). */ liste?: string[] }
export interface SectionMenu { id: string; libelle: string; entrees: EntreeMenu[] }

const em = (id: string, libelle: string, vue: string, membres: string[] = [], badge?: BadgeMenu, liste?: string[]): EntreeMenu => ({ id, libelle, vue, membres, badge, liste });

export const MENU_MAQUETTE: SectionMenu[] = [
  { id: 'accueil', libelle: 'Accueil', entrees: [
    em('mon-travail', 'Mon travail', 'mon-travail', ['mon-poste-chef', 'saisies-rapides', 'quick-actions', 'saisies-hors-ligne']),
    em('dashboard', 'Tableau de bord', 'dashboard'),
    em('mes-validations', 'Mes validations', 'mes-validations', [], 'validations'),
    em('notifications', 'Notifications', 'notifications', ['alerts'], 'alertes'),
  ] },
  { id: 'exploitation', libelle: 'Exploitation', entrees: [
    em('planification', 'Planification', 'planification'),
    em('postes', 'Postes de travail', 'postes'),
    em('dispatch', 'Dispatch', 'dispatch', ['operations-charge', 'operations-messages']),
    em('trips', 'Voyages & Rotations', 'trips', ['cycles', 'evenements-terrain', 'carte-evenements', 'operations-controles', 'operations-anomalies', 'operations-journal']),
    em('kilometrage', 'Kilométrage', 'kilometrage'),
    em('tickets-cbg', 'Pesée CBG', 'tickets-cbg'),
    em('fiches', 'Fiches terrain', 'fiches'),
    em('vehicles', 'Parc automobile', 'vehicles', ['drivers', 'habilitations', 'documents', 'appareils', 'gps-tracking', 'route-history', 'geofencing', 'fleet-intelligence']),
  ] },
  { id: 'ressources', libelle: 'Ressources', entrees: [
    em('fuel', 'Carburant', 'fuel', ['livraisons-cbg', 'fuel-stocks', 'fuel-citernes', 'fuel-dashboard', 'fuel-anomalies', 'terrain-carburant'], undefined,
      ['fuel', 'livraisons-cbg', 'fuel-stocks', 'fuel-citernes', 'fuel-dashboard', 'fuel-anomalies']),
    em('tires', 'Pneus', 'tires', ['terrain-pneus']),
    em('maintenance', 'Maintenance', 'immobilisations', ['interventions-loueur', 'maintenance', 'preventive']),
    em('stock', 'Stocks & Achats', 'stock', ['purchases', 'suppliers', 'moyens-generaux', 'terrain-magasin']),
    em('hse', 'HSE', 'incidents', ['prises-poste', 'controles-depart', 'derogations-carburant', 'hse-prevention', 'hr-employees', 'hr-attendance']),
  ] },
  { id: 'gestion', libelle: 'Gestion', entrees: [
    em('finance', 'Contrats & Finance', 'invoices', ['contrats', 'engagements', 'comites', 'reconciliation', 'recouvrement', 'manque-a-gagner', 'tarifs-couts', 'factures-neemba', 'evaluation-loueur', 'paiements', 'budgets', 'costs']),
    em('reporting', 'Reporting & Analyses', 'reports', ['fleet-health', 'tco-analysis', 'previsions', 'jumeau-numerique']),
    em('centre-pilotage', 'Centre de pilotage', 'centre-pilotage'),
  ] },
  { id: 'administration', libelle: 'Administration', entrees: [
    em('settings', 'Paramètres', 'settings', ['sites', 'shifts', 'infrastructures', 'plans-site', 'delais', 'versions-application', 'editeur-licences', 'editeur-catalogue', 'editeur-support', 'ma-licence']),
    em('tous-les-modules', 'Tous les modules', VUE_TOUS_LES_MODULES),
  ] },
];

export interface EntreeMenuVisible extends EntreeMenu { cible: string; visibles: string[] }
export interface SectionMenuVisible { id: string; libelle: string; entrees: EntreeMenuVisible[] }

/** Menu des maquettes filtre par les droits : une entree garde ses ecrans visibles. */
export const menuMaquette = (voit: (vue: string) => boolean): SectionMenuVisible[] => {
  const visible = (v: string) => v === VUE_TOUS_LES_MODULES || (Boolean(routeDeVue(v)) && voit(v));
  return MENU_MAQUETTE
    .map((s) => ({
      id: s.id,
      libelle: s.libelle,
      entrees: s.entrees
        .map((e) => { const visibles = [e.vue, ...e.membres].filter(visible); return { ...e, cible: visibles[0] ?? '', visibles }; })
        .filter((e) => e.visibles.length > 0),
    }))
    .filter((s) => s.entrees.length > 0);
};

/** Entree du menu des maquettes qui porte un ecran (ou son parent), sinon null. */
export const entreeDeVue = (vue: string): EntreeMenu | null => {
  const parent = routeDeVue(vue)?.parent;
  for (const s of MENU_MAQUETTE) {
    for (const e of s.entrees) if (e.vue === vue || e.membres.includes(vue)) return e;
  }
  if (parent && parent !== vue) return entreeDeVue(parent);
  return null;
};
