// Menu lateral : icones des ecrans et des sections (doc 19, KD-10, lot T4).
// Depuis le lot S1 (D-260 proposee), le menu est classe par niveaux
// (src/routes/niveaux.ts) ; les sections des piliers restent celles de la
// page « Tous les modules ».
import {
  LayoutDashboard, Truck, Home, Landmark, ShieldCheck, Users, MapPin, Fuel, Wrench, FileText, BarChart3, Settings,
  CircleDot, Package, ShoppingCart, Banknote, UserCog, Bell, Gauge,
  Cog, FileStack, Brain, MapPinned, Radio, TrendingUp, Radar, MessageSquare, Boxes, Sparkles, Hammer, TabletSmartphone as IconeTerrain,
  Target, Calculator, Activity, AlertTriangle, CalendarDays, Route, Waypoints,
  ShieldAlert, Briefcase, Timer, ClipboardList, Scale, Wallet, Handshake, Receipt, Building, BadgeCheck, ClipboardCheck, Inbox, Armchair, Clock, Smartphone, Map as IconeCarte, Hourglass, KeyRound, type LucideIcon,
} from 'lucide-react';
import { NOM_PRODUIT } from '../Brand/Marque';
import { ANCIENNES_VUES, libelleDeVue, type Pilier } from '../../routes/catalogue';

// Historique des retraits (D-139, D-191, D-147) : fiches terrain atteintes
// depuis les modules et Mes validations ; paie et ecrans de materiel non
// choisi hors menu (adresse conservee, bandeau) ; entrees GPS de la tablette
// remises par D-147. Lot T4 (KD-10) : Sites, Shifts et Infrastructures
// passent en Administration ; Pneus rejoint la Flotte ; le Centre de
// pilotage, le Centre des decisions et le Reporting forment le Pilotage.

const ICONES_PILIERS: Record<Pilier, LucideIcon> = {
  accueil: Home,
  pilotage: Gauge,
  operations: Route,
  flotte: Truck,
  maintenance: Wrench,
  carburant: Fuel,
  achats: Package,
  finance: Landmark,
  'rh-hse': ShieldCheck,
  admin: Settings,
  editeur: KeyRound,
};

const ICONES: Record<string, LucideIcon> = {
  'mon-travail': Briefcase,
  dashboard: LayoutDashboard,
  'mes-validations': Inbox,
  'centre-pilotage': Gauge,
  alerts: Bell,
  reports: BarChart3,
  'fleet-health': Activity,
  'tco-analysis': Calculator,
  cycles: Hourglass,
  'jumeau-numerique': IconeCarte,
  planification: CalendarDays,
  postes: Timer,
  dispatch: Waypoints,
  trips: Route,
  kilometrage: Gauge,
  'tickets-cbg': Scale,
  'evenements-terrain': Radio,
  'operations-anomalies': AlertTriangle,
  'operations-journal': Activity,
  'operations-controles': ClipboardCheck,
  'operations-charge': Boxes,
  'operations-messages': MessageSquare,
  'carte-evenements': IconeCarte,
  previsions: Sparkles,
  'mon-poste-chef': Timer,
  'demandes-atelier': Hammer,
  'terrain-carburant': IconeTerrain,
  'terrain-magasin': IconeTerrain,
  'terrain-pneus': IconeTerrain,
  'plans-site': IconeCarte,
  delais: Clock,
  'versions-application': Smartphone,
  'editeur-licences': KeyRound,
  'editeur-catalogue': FileStack,
  'editeur-support': Handshake,
  vehicles: Truck,
  drivers: Users,
  habilitations: BadgeCheck,
  documents: FileStack,
  appareils: Smartphone,
  tires: CircleDot,
  'gps-tracking': MapPinned,
  'fleet-intelligence': Radio,
  'route-history': TrendingUp,
  geofencing: Radar,
  immobilisations: Timer,
  'interventions-loueur': Wrench,
  maintenance: Wrench,
  preventive: Cog,
  fuel: Fuel,
  'livraisons-cbg': Receipt,
  'fuel-stocks': Package,
  'fuel-dashboard': Brain,
  'fuel-anomalies': AlertTriangle,
  stock: Package,
  purchases: ShoppingCart,
  suppliers: Briefcase,
  'moyens-generaux': Armchair,
  contrats: FileStack,
  engagements: Target,
  comites: Handshake,
  reconciliation: Scale,
  invoices: FileText,
  recouvrement: Wallet,
  'factures-neemba': Receipt,
  'evaluation-loueur': BadgeCheck,
  paiements: Wallet,
  budgets: Calculator,
  costs: Banknote,
  'hr-employees': Users,
  'hr-attendance': Clock,
  'controles-depart': ClipboardCheck,
  'prises-poste': ShieldCheck,
  incidents: ShieldAlert,
  'hse-prevention': ClipboardList,
  settings: UserCog,
  sites: MapPin,
  shifts: Clock,
  infrastructures: Building,
};

/** Icone d'un ecran (entree du menu, Tous les modules). */
export const iconeDeVue = (vue: string): LucideIcon => ICONES[vue] ?? FileText;

/** Icone d'une section de piliers (Tous les modules). */
export const iconeDePilier = (pilier: Pilier): LucideIcon => ICONES_PILIERS[pilier];

/** Ecran reellement ouvert par une entree (ancienne vue comprise). */
export const resoudreVue = (id: string): string => ANCIENNES_VUES[id]?.vue ?? id;

/** Ecrans de la chaine transport : le contexte de l'adresse les suit. */
export const VUES_OPERATIONS = new Set(['operations', 'operations-journal', 'operations-anomalies', 'operations-controles',
  'planification', 'postes', 'shifts', 'dispatch', 'trips', 'fiches', 'tickets-cbg', 'kilometrage']);

/** Libelle d'un ecran, pour l'entete. */
export const libelleVue = (id: string): string => libelleDeVue(id) ?? NOM_PRODUIT;
