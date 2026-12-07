import { lazy, useEffect, type ReactNode } from 'react';
import { ShieldOff, SearchX } from 'lucide-react';
import { useAuth } from '../contexts/AuthContext';
import { OngletsVue } from '../components/Layout/OngletsVue';
import { NOM_PRODUIT } from '../components/Brand/Marque';
import { BOUTON_SECONDAIRE } from '../components/ui/Fenetre';
import { FilAriane } from '../components/ui/PageDetail';
import type { RouteApp } from '../components/ui/routeur';
import { VUE_INTROUVABLE, droitDeVue, libelleDeVue, pilierDeVue, routeDeVue } from './catalogue';

// Aiguillage des ecrans (lot T4, T4-01) : remplace le switch de renderView
// d'App.tsx. Ordre applique : ecran connu (sinon « introuvable »), droit de
// lecture de la table des routes (sinon « acces non autorise », sans monter
// l'ecran donc sans aucune requete de donnees), puis rendu differe (lazy).
// La RLS reste la protection reelle ; cette garde evite d'ouvrir un ecran
// que le serveur refuserait.

const DashboardView = lazy(() => import('../components/Dashboard/DashboardView').then(m => ({ default: m.DashboardView })));
const VehiclesView = lazy(() => import('../components/Vehicles/VehiclesView').then(m => ({ default: m.VehiclesView })));
const AppareilsView = lazy(() => import('../components/Appareils/AppareilsView').then(m => ({ default: m.AppareilsView })));
const DriversView = lazy(() => import('../components/Drivers/DriversView').then(m => ({ default: m.DriversView })));
const PlanificationView = lazy(() => import('../components/Planning/PlanificationView').then(m => ({ default: m.PlanificationView })));
const DispatchView = lazy(() => import('../components/Dispatch/DispatchView').then(m => ({ default: m.DispatchView })));
const ImmobilisationsView = lazy(() => import('../components/Maintenance/ImmobilisationsView').then(m => ({ default: m.ImmobilisationsView })));
const TarifsCoutsView = lazy(() => import('../components/Contrats/TarifsCoutsView').then(m => ({ default: m.TarifsCoutsView })));
const ContratsView = lazy(() => import('../components/Contrats/ContratsView').then(m => ({ default: m.ContratsView })));
const FichesView = lazy(() => import('../components/Fiches/FichesView').then(m => ({ default: m.FichesView })));
const VueGeneraleOperations = lazy(() => import('../components/Operations/OperationsView').then(m => ({ default: m.VueGeneraleOperations })));
const EngagementsView = lazy(() => import('../components/Contrats/EngagementsView').then(m => ({ default: m.EngagementsView })));
const ComitesView = lazy(() => import('../components/Contrats/ComitesView').then(m => ({ default: m.ComitesView })));
const RecouvrementView = lazy(() => import('../components/Facturation/RecouvrementView').then(m => ({ default: m.RecouvrementView })));
const FacturesNeembaView = lazy(() => import('../components/Contrats/FacturesNeembaView').then(m => ({ default: m.FacturesNeembaView })));
const TripsView = lazy(() => import('../components/Trips/TripsView').then(m => ({ default: m.TripsView })));
const SecuriteCompte = lazy(() => import('../components/Auth/SecuriteCompte').then(m => ({ default: m.SecuriteCompte })));
const SaisiesHorsLigneView = lazy(() => import('../components/Offline/SaisiesHorsLigneView').then(m => ({ default: m.SaisiesHorsLigneView })));
const ChefPosteView = lazy(() => import('../components/Postes/ChefPosteView').then(m => ({ default: m.ChefPosteView })));
const DemandesAtelierView = lazy(() => import('../components/Maintenance/DemandesAtelierView').then(m => ({ default: m.DemandesAtelierView })));
const PostesView = lazy(() => import('../components/Postes/PostesView').then(m => ({ default: m.PostesView })));
const InterventionsLoueurView = lazy(() => import('../components/Maintenance/InterventionsLoueurView').then(m => ({ default: m.InterventionsLoueurView })));
const TicketsCbgView = lazy(() => import('../components/Fiches/TicketsCbgView').then(m => ({ default: m.TicketsCbgView })));
const HabilitationsView = lazy(() => import('../components/Drivers/HabilitationsView').then(m => ({ default: m.HabilitationsView })));
const KilometrageView = lazy(() => import('../components/Trips/KilometrageView').then(m => ({ default: m.KilometrageView })));
const TerrainCarburantView = lazy(() => import('../components/Terrain/TerrainView').then(m => ({ default: m.TerrainCarburantView })));
const TerrainMagasinView = lazy(() => import('../components/Terrain/TerrainView').then(m => ({ default: m.TerrainMagasinView })));
const TerrainPneusView = lazy(() => import('../components/Terrain/TerrainView').then(m => ({ default: m.TerrainPneusView })));
const FuelView = lazy(() => import('../components/Fuel/PleinsView').then(m => ({ default: m.PleinsView })));
const LivraisonsCbgView = lazy(() => import('../components/Fuel/LivraisonsCbgView').then(m => ({ default: m.LivraisonsCbgView })));
const CiternesView = lazy(() => import('../components/Fuel/CiternesView').then(m => ({ default: m.CiternesView })));
const DerogationsCarburantView = lazy(() => import('../components/Hse/DerogationsCarburantView').then(m => ({ default: m.DerogationsCarburantView })));
const ManqueAGagnerView = lazy(() => import('../components/Facturation/ManqueAGagnerView').then(m => ({ default: m.ManqueAGagnerView })));
const FuelDashboard = lazy(() => import('../components/Fuel/AnalyseCarburantView').then(m => ({ default: m.AnalyseCarburantView })));
const FuelAnomaliesView = lazy(() => import('../components/Fuel/AnomaliesCarburantView').then(m => ({ default: m.AnomaliesCarburantView })));
const StocksCarburantView = lazy(() => import('../components/Fuel/StocksCarburantView').then(m => ({ default: m.StocksCarburantView })));
const MaintenanceView = lazy(() => import('../components/Maintenance/MaintenanceView').then(m => ({ default: m.MaintenanceView })));
const FacturesView = lazy(() => import('../components/Facturation/FacturesView').then(m => ({ default: m.FacturesView })));
const ReconciliationView = lazy(() => import('../components/Facturation/ReconciliationView').then(m => ({ default: m.ReconciliationView })));
const ReportsView = lazy(() => import('../components/Reports/ReportsView').then(m => ({ default: m.ReportsView })));
const EtatMensuelProduction = lazy(() => import('../components/Reports/EtatMensuelProduction').then(m => ({ default: m.EtatMensuelProduction })));
const RapportJournalier = lazy(() => import('../components/Reports/RapportJournalier').then(m => ({ default: m.RapportJournalier })));
const PlanRapports = lazy(() => import('../components/Reports/PlanRapports').then(m => ({ default: m.PlanRapports })));
const PageDocument = lazy(() => import('../components/Documents/PageDocument').then(m => ({ default: m.PageDocument })));
const AdminSettingsView = lazy(() => import('../components/Settings/AdminSettingsView').then(m => ({ default: m.AdminSettingsView })));
const PneusView = lazy(() => import('../components/Pneus/PneusView').then(m => ({ default: m.PneusView })));
const MoyensGenerauxView = lazy(() => import('../components/MoyensGeneraux/MoyensGenerauxView').then(m => ({ default: m.MoyensGenerauxView })));
const EvenementsTerrainView = lazy(() => import('../components/Evenements/EvenementsTerrainView').then(m => ({ default: m.EvenementsTerrainView })));
const EditeurLicencesView = lazy(() => import('../components/Editeur/EditeurLicencesView').then(m => ({ default: m.EditeurLicencesView })));
const EditeurSupportView = lazy(() => import('../components/Editeur/EditeurSupportView').then(m => ({ default: m.EditeurSupportView })));
const MaLicenceView = lazy(() => import('../components/Editeur/MaLicenceView').then(m => ({ default: m.MaLicenceView })));
const EditeurCatalogueView = lazy(() => import('../components/Editeur/EditeurCatalogueView').then(m => ({ default: m.EditeurCatalogueView })));
const CarteEvenementsView = lazy(() => import('../components/Evenements/CarteEvenementsView').then(m => ({ default: m.CarteEvenementsView })));
const GPSTrackingView = lazy(() => import('../components/Tracking/GPSTrackingView').then(m => ({ default: m.GPSTrackingView })));
const RouteHistoryView = lazy(() => import('../components/Tracking/RouteHistoryView').then(m => ({ default: m.RouteHistoryView })));
const FleetIntelligenceView = lazy(() => import('../components/Tracking/FleetIntelligenceView').then(m => ({ default: m.FleetIntelligenceView })));
const FuelSensorsView = lazy(() => import('../components/Fuel/CapteursCarburantView').then(m => ({ default: m.CapteursCarburantView })));
const PreventiveMaintenanceView = lazy(() => import('../components/Maintenance/PreventiveMaintenanceView').then(m => ({ default: m.PreventiveMaintenanceView })));
const StockView = lazy(() => import('../components/Stock/StockView').then(m => ({ default: m.StockView })));
const PurchasesView = lazy(() => import('../components/Purchases/PurchasesView').then(m => ({ default: m.PurchasesView })));
const SuppliersView = lazy(() => import('../components/Suppliers/SuppliersView').then(m => ({ default: m.SuppliersView })));
const EmployeesView = lazy(() => import('../components/HR/EmployeesView').then(m => ({ default: m.EmployeesView })));
const AttendanceView = lazy(() => import('../components/HR/AttendanceView').then(m => ({ default: m.AttendanceView })));
const PayrollView = lazy(() => import('../components/HR/PayrollView').then(m => ({ default: m.PayrollView })));
const CostsView = lazy(() => import('../components/Costs/CostsView').then(m => ({ default: m.CostsView })));
const VehicleDocumentsView = lazy(() => import('../components/Documents/VehicleDocumentsView').then(m => ({ default: m.VehicleDocumentsView })));
const ESGTrackingView = lazy(() => import('../components/ESG/ESGTrackingView').then(m => ({ default: m.ESGTrackingView })));
const IoTDashboardView = lazy(() => import('../components/IoT/IoTDashboardView').then(m => ({ default: m.IoTDashboardView })));
const GeofencingView = lazy(() => import('../components/Geofencing/GeofencingView'));
const CyclesView = lazy(() => import('../components/Cycles/CyclesView').then(m => ({ default: m.CyclesView })));
const JumeauView = lazy(() => import('../components/Jumeau/JumeauView').then(m => ({ default: m.JumeauView })));
const PrevisionsView = lazy(() => import('../components/Previsions/PrevisionsView').then(m => ({ default: m.PrevisionsView })));
const ControlesDepartView = lazy(() => import('../components/Hse/ControlesDepartView').then(m => ({ default: m.ControlesDepartView })));
const PrisesPosteView = lazy(() => import('../components/Hse/PrisesPosteView').then(m => ({ default: m.PrisesPosteView })));
const PaiementsView = lazy(() => import('../components/Paiements/PaiementsView').then(m => ({ default: m.PaiementsView })));
const FinanceView = lazy(() => import('../components/Finance/FinanceView').then(m => ({ default: m.FinanceView })));
const EvaluationLoueurView = lazy(() => import('../components/Contrats/EvaluationLoueurView').then(m => ({ default: m.EvaluationLoueurView })));
const IncidentsView = lazy(() => import('../components/Incidents/IncidentsView').then(m => ({ default: m.IncidentsView })));
const CentreDecisionsView = lazy(() => import('../components/Decisions/CentreDecisionsView').then(m => ({ default: m.CentreDecisionsView })));
const HsePreventionView = lazy(() => import('../components/Hse/HsePreventionView').then(m => ({ default: m.HsePreventionView })));
const SitesView = lazy(() => import('../components/Sites/SitesView').then(m => ({ default: m.SitesView })));
const ShiftsView = lazy(() => import('../components/Shifts/ShiftsView').then(m => ({ default: m.ShiftsView })));
const InfrastructuresView = lazy(() => import('../components/Sites/InfrastructuresView').then(m => ({ default: m.InfrastructuresView })));
const PlansSiteView = lazy(() => import('../components/PlansSite/PlansSiteView').then(m => ({ default: m.PlansSiteView })));
const DelaisView = lazy(() => import('../components/Delais/DelaisView').then(m => ({ default: m.DelaisView })));
const VersionsApplicationView = lazy(() => import('../components/Settings/VersionsApplicationView').then(m => ({ default: m.VersionsApplicationView })));
const PredictiveMaintenanceView = lazy(() => import('../components/Analyses/AnalysesFlotte').then(m => ({ default: m.FiabiliteEnginsView })));
const DriverBehaviorAnalyticsView = lazy(() => import('../components/Analyses/AnalysesFlotte').then(m => ({ default: m.PerformanceChauffeursView })));
const TCOAnalysisView = lazy(() => import('../components/Analyses/AnalysesFlotte').then(m => ({ default: m.CoutTonneView })));
const FleetHealthDashboard = lazy(() => import('../components/Analyses/AnalysesFlotte').then(m => ({ default: m.SanteFlotteView })));
const CentrePilotageView = lazy(() => import('../components/Pilotage/CentrePilotageView').then(m => ({ default: m.CentrePilotageView })));
const OperationsView = lazy(() => import('../components/Operations/OperationsView').then(m => ({ default: m.OperationsView })));
const ChargeRotations = lazy(() => import('../components/Operations/ChargeRotations').then(m => ({ default: m.ChargeRotations })));
const MessagesChauffeurs = lazy(() => import('../components/Operations/MessagesChauffeurs').then(m => ({ default: m.MessagesChauffeurs })));
const MesValidationsView = lazy(() => import('../components/Notifications/MesValidationsView').then(m => ({ default: m.MesValidationsView })));
const QuickActionsPanel = lazy(() => import('../components/QuickActions/QuickActionsPanel'));
const MonTravailView = lazy(() => import('../components/MonTravail/MonTravailView').then(m => ({ default: m.MonTravailView })));
const TousLesModulesView = lazy(() => import('../components/Navigation/TousLesModulesView').then(m => ({ default: m.TousLesModulesView })));
const SaisiesRapidesView = lazy(() => import('../components/OperationsRapides/SaisiesRapidesView').then(m => ({ default: m.SaisiesRapidesView })));

type Rendu = (ctx: { route: RouteApp; onAllerA: (vue: string) => void; peutLire: (vue: string) => boolean }) => ReactNode;

const ECRANS: Record<string, Rendu> = {
  'mon-travail': ({ onAllerA }) => <MonTravailView onAllerA={onAllerA} />,
  'tous-les-modules': () => <TousLesModulesView />,
  // Lot S3 (D-262 proposee) : saisies rapides, un composant aiguille par route.vue.
  'saisies-rapides': () => <SaisiesRapidesView />,
  'saisie-chargement': () => <SaisiesRapidesView />,
  'saisie-dechargement': () => <SaisiesRapidesView />,
  'saisie-releve-km': () => <SaisiesRapidesView />,
  'saisie-panne': () => <SaisiesRapidesView />,
  'saisie-plein': () => <SaisiesRapidesView />,
  'saisie-pointage': () => <SaisiesRapidesView />,
  dashboard: () => <DashboardView />,
  vehicles: () => <VehiclesView />,
  appareils: () => <AppareilsView />,
  tires: () => <PneusView />,
  documents: () => <VehicleDocumentsView />,
  drivers: () => <DriversView />,
  trips: () => <TripsView />,
  'securite-compte': () => <SecuriteCompte />,
  'saisies-hors-ligne': () => <SaisiesHorsLigneView />,
  postes: () => <PostesView />,
  'mon-poste-chef': () => <ChefPosteView />,
  'tickets-cbg': () => <TicketsCbgView />,
  habilitations: () => <HabilitationsView />,
  kilometrage: () => <KilometrageView />,
  'fleet-intelligence': () => <FleetIntelligenceView />,
  'evenements-terrain': () => <EvenementsTerrainView />,
  'carte-evenements': () => <CarteEvenementsView />,
  'gps-tracking': () => <GPSTrackingView />,
  geofencing: () => <GeofencingView />,
  'jumeau-numerique': () => <JumeauView />,
  previsions: () => <PrevisionsView />,
  cycles: () => <CyclesView />,
  'route-history': () => <RouteHistoryView />,
  fuel: () => <FuelView />,
  'livraisons-cbg': () => <LivraisonsCbgView />,
  'fuel-dashboard': () => <FuelDashboard />,
  'fuel-anomalies': () => <FuelAnomaliesView />,
  'fuel-stocks': () => <StocksCarburantView />,
  'fuel-citernes': () => <CiternesView />,
  'derogations-carburant': () => <DerogationsCarburantView />,
  'manque-a-gagner': () => <ManqueAGagnerView />,
  'terrain-carburant': () => <TerrainCarburantView />,
  'terrain-magasin': () => <TerrainMagasinView />,
  'terrain-pneus': () => <TerrainPneusView />,
  'fuel-sensors': () => <FuelSensorsView />,
  'interventions-loueur': () => <InterventionsLoueurView />,
  'demandes-atelier': () => <DemandesAtelierView />,
  immobilisations: () => <ImmobilisationsView />,
  maintenance: () => <MaintenanceView />,
  preventive: () => <PreventiveMaintenanceView />,
  stock: () => <StockView />,
  'moyens-generaux': () => <MoyensGenerauxView />,
  purchases: () => <PurchasesView />,
  suppliers: () => <SuppliersView />,
  'editeur-licences': () => <EditeurLicencesView />,
  'editeur-support': () => <EditeurSupportView />,
  'ma-licence': () => <MaLicenceView />,
  'editeur-catalogue': () => <EditeurCatalogueView />,
  fiches: () => <FichesView />,
  engagements: () => <EngagementsView />,
  comites: () => <ComitesView />,
  'factures-neemba': () => <FacturesNeembaView />,
  recouvrement: () => <RecouvrementView />,
  'tarifs-couts': () => <TarifsCoutsView />,
  contrats: () => <ContratsView />,
  reconciliation: () => <ReconciliationView />,
  invoices: () => <FacturesView />,
  costs: () => <CostsView />,
  'hr-employees': () => <EmployeesView />,
  'hr-attendance': () => <AttendanceView />,
  'hr-payroll': () => <PayrollView />,
  // Documents officiels de periode (D-146) : page du document a /pilotage/rapports/<id>.
  reports: ({ route }) => (route.mode === 'detail' && route.id ? <PageDocument id={route.id} /> : (
    <OngletsVue onglets={[
      { id: 'rapports', libelle: 'Rapports', contenu: () => <ReportsView /> },
      { id: 'etat-mensuel', libelle: 'État mensuel de production', contenu: () => <EtatMensuelProduction /> },
      { id: 'rapport-journalier', libelle: 'Rapport journalier', contenu: () => <RapportJournalier /> },
      { id: 'a-produire', libelle: 'Rapports à produire', contenu: () => <PlanRapports /> },
    ]} />
  )),
  'esg-tracking': () => <ESGTrackingView />,
  'iot-dashboard': () => <IoTDashboardView />,
  'controles-depart': () => <ControlesDepartView />,
  'prises-poste': () => <PrisesPosteView />,
  paiements: () => <PaiementsView />,
  budgets: () => <FinanceView />,
  'evaluation-loueur': () => <EvaluationLoueurView />,
  incidents: () => <IncidentsView />,
  alerts: ({ onAllerA }) => <CentreDecisionsView onAllerA={onAllerA} />,
  'hse-prevention': () => <HsePreventionView />,
  sites: () => <SitesView />,
  infrastructures: () => <InfrastructuresView />,
  'plans-site': () => <PlansSiteView />,
  delais: () => <DelaisView />,
  'versions-application': () => <VersionsApplicationView />,
  shifts: () => <ShiftsView />,
  'fleet-health': () => (
    <OngletsVue onglets={[
      { id: 'sante', libelle: 'Santé de la flotte', contenu: () => <FleetHealthDashboard /> },
      { id: 'fiabilite', libelle: 'Fiabilité des engins', contenu: () => <PredictiveMaintenanceView /> },
      { id: 'chauffeurs', libelle: 'Performance chauffeurs', contenu: () => <DriverBehaviorAnalyticsView /> },
    ]} />
  ),
  'tco-analysis': () => <TCOAnalysisView />,
  // La « Vue generale » des operations du jour devient un onglet du Centre de pilotage (D-139).
  'centre-pilotage': ({ peutLire }) => (
    <OngletsVue onglets={[
      { id: 'indicateurs', libelle: 'Indicateurs de référence', contenu: () => <CentrePilotageView /> },
      ...(peutLire('operations') ? [{ id: 'operations', libelle: 'Opérations du jour', contenu: () => <VueGeneraleOperations /> }] : []),
    ]} />
  ),
  'mes-validations': ({ onAllerA }) => <MesValidationsView onAllerA={onAllerA} />,
  notifications: ({ onAllerA }) => <MesValidationsView onAllerA={onAllerA} />,
  'quick-actions': ({ onAllerA }) => <QuickActionsPanel onNavigate={onAllerA} />,
  settings: () => <AdminSettingsView />,
  // Pages de l'Administration (lot T4 restes) : un meme ecran aiguille par route.vue.
  'admin-utilisateurs': () => <AdminSettingsView />,
  'admin-organisations': () => <AdminSettingsView />,
  'admin-affectations': () => <AdminSettingsView />,
  'admin-delegations': () => <AdminSettingsView />,
  'admin-connexions': () => <AdminSettingsView />,
  'admin-referentiels': () => <AdminSettingsView />,
  'admin-catalogue-fiches': () => <AdminSettingsView />,
  'admin-pneus': () => <AdminSettingsView />,
  'admin-reglages': () => <AdminSettingsView />,
  planification: () => <PlanificationView />,
  dispatch: () => <DispatchView />,
  // Sous-pages du Dispatch (lot T4 restes) : meme composant a la meme place,
  // donc date, site et shift choisis sont conserves d'une sous-page a l'autre.
  'dispatch-recommandations': () => <DispatchView />,
  'dispatch-ressources': () => <DispatchView />,
  'dispatch-simulation': () => <DispatchView />,
  'dispatch-voyages': () => <DispatchView />,
  'dispatch-supervision': () => <DispatchView />,
  'dispatch-shift': () => <DispatchView />,
  'dispatch-journal': () => <DispatchView />,
  'operations-journal': () => <OperationsView />,
  'operations-anomalies': () => <OperationsView />,
  'operations-controles': () => <OperationsView />,
  'operations-charge': () => <ChargeRotations />,
  'operations-messages': () => <MessagesChauffeurs />,
};

const ArianeErreur = ({ libelle }: { libelle: string }) => <FilAriane elements={[{ libelle: 'Accueil', vers: '/' }, { libelle }]} />;

/** Page commune « Acces non autorise » (doc 20 section 2.2) : jamais de redirection silencieuse. */
export const PageAccesRefuse = ({ vue }: { vue: string }) => {
  const def = routeDeVue(vue);
  const droit = droitDeVue(vue);
  const pilier = pilierDeVue(vue);
  return (
    <div className="max-w-2xl space-y-4">
      <ArianeErreur libelle="Accès non autorisé" />
      <section role="alert" aria-labelledby="titre-acces-refuse" className="rounded-2xl border border-bordure/70 bg-surface p-5 shadow-carte">
        <h1 id="titre-acces-refuse" className="flex items-center gap-2 text-2xl font-black text-texte">
          <ShieldOff className="h-6 w-6 text-danger-texte" aria-hidden="true" /> Accès non autorisé
        </h1>
        <dl className="mt-3 grid grid-cols-1 gap-x-4 gap-y-1 text-sm sm:grid-cols-[auto_1fr]">
          <dt className="font-semibold text-texte-2">Écran</dt>
          <dd>{def?.libelle ?? vue}{pilier && pilier.segment ? ` (${pilier.libelle})` : ''}</dd>
          <dt className="font-semibold text-texte-2">Droit requis</dt>
          <dd>{droit === 'connecte' || !droit ? 'compte connecté' : `lecture de l'un des modules : ${droit.join(', ')}`}</dd>
          <dt className="font-semibold text-texte-2">Qui contacter</dt>
          <dd>L'administrateur de {NOM_PRODUIT} (Administration, Paramètres, Utilisateurs).</dd>
        </dl>
        <p className="mt-3 text-sm text-texte-2">Aucune donnée de cet écran n'a été demandée au serveur.</p>
        <a href="/" className={`mt-4 inline-block ${BOUTON_SECONDAIRE}`}>Retour à l'accueil</a>
      </section>
    </div>
  );
};

/** Page commune « introuvable » : adresse inconnue, ou objet absent ou hors perimetre (non distingues). */
export const PageIntrouvable = ({ adresse }: { adresse?: string }) => (
  <div className="max-w-2xl space-y-4">
    <ArianeErreur libelle="Page introuvable" />
    <section role="alert" aria-labelledby="titre-introuvable" className="rounded-2xl border border-bordure/70 bg-surface p-5 shadow-carte">
      <h1 id="titre-introuvable" className="flex items-center gap-2 text-2xl font-black text-texte">
        <SearchX className="h-6 w-6 text-texte-3" aria-hidden="true" /> Introuvable ou hors de votre périmètre
      </h1>
      {adresse && <p className="mt-2 break-all text-sm text-texte-2">Adresse demandée : <code>{adresse}</code></p>}
      <p className="mt-2 text-sm text-texte-2">Choisissez un écran dans le menu, ou dans « Tous les modules » (liste complète des écrans autorisés).</p>
      <a href="/" className={`mt-4 inline-block ${BOUTON_SECONDAIRE}`}>Retour à l'accueil</a>
    </section>
  </div>
);

export const RouteurApp = ({ route, onAllerA }: { route: RouteApp; onAllerA: (vue: string) => void }) => {
  const { canAccessModule } = useAuth();
  const rendu = ECRANS[route.vue];
  const connu = route.vue !== VUE_INTROUVABLE && !!rendu && !!routeDeVue(route.vue);
  const autorise = connu && canAccessModule(route.vue);

  // Titre du navigateur lu dans la table.
  useEffect(() => {
    const libelle = !connu ? 'Introuvable' : !autorise ? 'Accès non autorisé' : libelleDeVue(route.vue);
    document.title = libelle ? `${libelle} · ${NOM_PRODUIT}` : NOM_PRODUIT;
  }, [connu, autorise, route.vue]);

  if (!connu) return <PageIntrouvable adresse={route.requete.adresse ?? (route.requete.ecran ? `écran ${route.requete.ecran}` : undefined)} />;
  if (!autorise) return <PageAccesRefuse vue={route.vue} />;
  return <>{rendu({ route, onAllerA, peutLire: canAccessModule })}</>;
};
