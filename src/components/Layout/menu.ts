// Rubriques du menu lateral (maquette du proprietaire, 2026-11-09).
import {
  LayoutDashboard, Truck, Users, MapPin, Fuel, Wrench, FileText, BarChart3, Settings,
  CircleDot, Package, ShoppingCart, Banknote, UserCog, Bell, Gauge,
  Cog, FileStack, Brain, MapPinned, Radio, TrendingUp, Radar,
  Target, Calculator, Activity, AlertTriangle, CalendarDays, Route, Waypoints,
  ShieldAlert, Briefcase, Timer, ClipboardList, Scale, Wallet, Handshake, Receipt, Building, BadgeCheck, ClipboardCheck, Inbox, Armchair, Clock, Smartphone, Map as IconeCarte, Hourglass, type LucideIcon,
} from 'lucide-react';
import { NOM_PRODUIT } from '../Brand/Marque';
import { ecrireRoute, type RouteApp } from '../ui/routeur';

export interface MenuItem {
  id: string;
  label: string;
  icon: LucideIcon;
  children?: MenuItem[];
}

// Menu nettoye (D-139, revue fonctionnelle du 2026-11-22, changements 1 et 10) :
// - « Fiches terrain », « Catalogue des fiches » (passe dans Parametres,
//   administrateur) et le groupe « Operations transport » sont retires ; ses
//   ecrans propres (anomalies, journal, controles) rejoignent Exploitation ;
// - la paie est retiree du menu (D-191, T0-07) : hors du metier repris ;
//   l'adresse reste joignable et affiche « non repris » ;
// - etat au 2026-11-23 : les entrees GPS ont ete remises par D-147 (GPS de la
//   tablette) ; le point suivant decrit la situation de D-139 seulement ;
// - six entrees qui supposent un materiel non choisi (suivi GPS, intelligence
//   flotte, historique des trajets, georeperage, capteurs IoT, jauges
//   connectees) et l'ecran Environnement (tables que rien n'alimente) sont
//   retires du menu ; leur code et leur adresse restent (CLAUDE.md section 9) ;
// - un seul point d'entree par public : « Mon tableau de bord » devient un
//   onglet du Tableau de bord, la « Vue generale » des operations un onglet du
//   Centre de pilotage, les trois analyses de la flotte un seul ecran.
export const MENU: MenuItem[] = [
  { id: 'dashboard', label: 'Tableau de bord', icon: LayoutDashboard },
  { id: 'mes-validations', label: 'Mes validations', icon: Inbox },
  { id: 'centre-pilotage', label: 'Centre de pilotage', icon: Gauge },
  { id: 'alerts', label: 'Centre des décisions', icon: Bell },
  {
    id: 'exploitation',
    label: 'Exploitation',
    icon: Truck,
    children: [
      { id: 'gps-tracking', label: 'Suivi GPS', icon: MapPinned },
      { id: 'fleet-intelligence', label: 'Intelligence flotte', icon: Radio },
      { id: 'route-history', label: 'Historique des trajets', icon: TrendingUp },
      { id: 'geofencing', label: 'Géorepérage', icon: Radar },
      { id: 'jumeau-numerique', label: 'Jumeau numérique', icon: IconeCarte },
      { id: 'cycles', label: 'Cycles et files d\'attente', icon: Hourglass },
      { id: 'sites', label: 'Sites', icon: MapPin },
      { id: 'shifts', label: 'Shifts', icon: Clock },
      { id: 'infrastructures', label: 'Infrastructures et fermetures', icon: Building },
      { id: 'operations-anomalies', label: 'Anomalies et écarts', icon: AlertTriangle },
      { id: 'operations-journal', label: 'Journal des événements', icon: Activity },
      { id: 'evenements-terrain', label: 'Événements terrain', icon: Radio },
      { id: 'operations-controles', label: 'Contrôles et clôtures', icon: ClipboardCheck },
    ],
  },
  { id: 'planification', label: 'Planification', icon: CalendarDays },
  { id: 'postes', label: 'Postes de travail', icon: Timer },
  { id: 'dispatch', label: 'Dispatch', icon: Waypoints },
  { id: 'trips', label: 'Voyages & Rotations', icon: Route },
  { id: 'kilometrage', label: 'Kilométrage', icon: Gauge },
  { id: 'tickets-cbg', label: 'Pesée CBG', icon: Scale },
  {
    id: 'flotte',
    label: 'Flotte',
    icon: Truck,
    children: [
      { id: 'vehicles', label: 'Véhicules et engins', icon: Truck },
      { id: 'drivers', label: 'Chauffeurs', icon: Users },
      { id: 'habilitations', label: 'Habilitations chauffeurs', icon: BadgeCheck },
      { id: 'documents', label: 'Documents', icon: FileStack },
      { id: 'appareils', label: 'Appareils', icon: Smartphone },
    ],
  },
  {
    id: 'carburant',
    label: 'Carburant',
    icon: Fuel,
    children: [
      { id: 'fuel', label: 'Distribution aux engins', icon: Fuel },
      { id: 'livraisons-cbg', label: 'Livraisons et factures CBG', icon: Receipt },
      { id: 'fuel-stocks', label: 'Réceptions, cuves et inventaires', icon: Package },
      { id: 'fuel-dashboard', label: 'Analyse carburant', icon: Brain },
      { id: 'fuel-anomalies', label: 'Anomalies', icon: AlertTriangle },
    ],
  },
  {
    id: 'maintenance-groupe',
    label: 'Maintenance',
    icon: Wrench,
    children: [
      { id: 'immobilisations', label: 'Immobilisations', icon: Timer },
      { id: 'interventions-loueur', label: 'Interventions Neemba', icon: Wrench },
      { id: 'maintenance', label: 'Ordres de travail', icon: Wrench },
      { id: 'preventive', label: 'Préventif', icon: Cog },
    ],
  },
  { id: 'tires', label: 'Pneus', icon: CircleDot },
  {
    id: 'stocks-achats',
    label: 'Stocks & Achats',
    icon: Package,
    children: [
      { id: 'stock', label: 'Stocks', icon: Package },
      { id: 'moyens-generaux', label: 'Moyens généraux et patrimoine', icon: Armchair },
      { id: 'purchases', label: 'Achats', icon: ShoppingCart },
      { id: 'suppliers', label: 'Fournisseurs', icon: Briefcase },
    ],
  },
  {
    id: 'finance',
    label: 'Contrats & Finance',
    icon: Banknote,
    children: [
      { id: 'contrats', label: 'Dossier contractuel', icon: FileStack },
      { id: 'engagements', label: 'Engagements et rapport', icon: Target },
      { id: 'comites', label: 'Comités de contrat', icon: Handshake },
      { id: 'reconciliation', label: 'Réconciliation mensuelle', icon: Scale },
      { id: 'invoices', label: 'Facturation', icon: FileText },
      { id: 'recouvrement', label: 'Recouvrement', icon: Wallet },
      { id: 'factures-neemba', label: 'Contrôle factures Neemba', icon: Receipt },
      { id: 'evaluation-loueur', label: 'Évaluation Neemba', icon: BadgeCheck },
      { id: 'paiements', label: 'Paiements fournisseurs', icon: Wallet },
      { id: 'budgets', label: 'Budgets et comptabilité', icon: Calculator },
      { id: 'costs', label: 'Coûts', icon: Banknote },
    ],
  },
  {
    id: 'rh-securite',
    label: 'RH & Sécurité',
    icon: UserCog,
    children: [
      { id: 'hr-employees', label: 'Employés', icon: Users },
      { id: 'hr-attendance', label: 'Présences', icon: Cog },
      { id: 'controles-depart', label: 'Contrôles avant départ', icon: ClipboardCheck },
      { id: 'incidents', label: 'Incidents', icon: ShieldAlert },
      { id: 'hse-prevention', label: 'Prévention HSE', icon: ClipboardList },
    ],
  },
  {
    id: 'reporting',
    label: 'Reporting & Analyse',
    icon: BarChart3,
    children: [
      { id: 'reports', label: 'Rapports', icon: BarChart3 },
      { id: 'tco-analysis', label: 'Coût direct par tonne', icon: Calculator },
      { id: 'fleet-health', label: 'Analyses de la flotte', icon: Activity },
    ],
  },
  { id: 'settings', label: 'Paramètres', icon: Settings },
];

/**
 * Ecrans retires du menu mais toujours atteignables par leur adresse
 * (extensions a declencheur, ecrans non repris) : libelle de l'entete.
 */
const HORS_MENU: Record<string, string> = {
  'iot-dashboard': 'Capteurs IoT (plus tard)',
  'fuel-sensors': 'Jauges connectées (plus tard)',
  'esg-tracking': 'Environnement (non repris)',
};

/**
 * Anciennes adresses (D-139) : vue retiree -> ecran equivalent. `liste` :
 * seule la liste est redirigee (les pages d'une fiche, #/fiches/<id>, restent
 * ouvertes depuis les modules et Mes validations).
 */
const ANCIENNES_VUES: Record<string, { vue: string; onglet?: string; liste?: boolean }> = {
  'op-planification': { vue: 'planification' },
  'op-postes': { vue: 'postes' },
  'op-dispatch': { vue: 'dispatch' },
  'op-voyages': { vue: 'trips' },
  'op-fiches': { vue: 'mes-validations' },
  'op-pesee': { vue: 'tickets-cbg' },
  'op-supervision': { vue: 'centre-pilotage' },
  operations: { vue: 'centre-pilotage', onglet: 'operations', liste: true },
  fiches: { vue: 'mes-validations', liste: true },
  'catalogue-fiches': { vue: 'settings', onglet: 'catalogue-fiches' },
  'mon-poste': { vue: 'dashboard', onglet: 'mon-poste' },
  'predictive-maintenance': { vue: 'fleet-health', onglet: 'fiabilite' },
  'driver-behavior': { vue: 'fleet-health', onglet: 'chauffeurs' },
};

/** Ecran reellement ouvert par une entree (ancienne adresse comprise). */
export const resoudreVue = (id: string): string => ANCIENNES_VUES[id]?.vue ?? id;

/** Adresse de remplacement d'une ancienne route, ou null si elle reste valable. */
export const redirectionAdresse = (r: RouteApp): string | null => {
  const cible = ANCIENNES_VUES[r.vue];
  if (!cible || (cible.liste && r.mode !== 'liste')) return null;
  return ecrireRoute({ vue: cible.vue, mode: 'liste', requete: { ...r.requete, ...(cible.onglet ? { onglet: cible.onglet } : {}) } });
};

/** Ecrans de la chaine transport : le contexte de l'adresse les suit. */
export const VUES_OPERATIONS = new Set(['operations', 'operations-journal', 'operations-anomalies', 'operations-controles',
  'planification', 'postes', 'shifts', 'dispatch', 'trips', 'fiches', 'tickets-cbg', 'kilometrage']);

/** Libelle d'un ecran, pour l'entete. */
export const libelleVue = (id: string): string => {
  for (const item of MENU) {
    if (item.id === id) return item.label;
    const enfant = item.children?.find((c) => c.id === id);
    if (enfant) return enfant.label;
  }
  return HORS_MENU[id] ?? NOM_PRODUIT;
};
