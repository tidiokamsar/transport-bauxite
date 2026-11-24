import { useCallback, useEffect, useRef, useState, Suspense } from 'react';
import { Menu } from 'lucide-react';
import { AuthProvider, useAuth } from './contexts/AuthContext';
import { LanguageProvider } from './contexts/LanguageContext';
import { LoginPage } from './components/Auth/LoginPage';
import { VerificationMfa } from './components/Auth/VerificationMfa';
import { verificationRequise, type NiveauAssurance } from './components/Auth/mfa';
import { supabase } from './lib/supabase';
import { Sidebar } from './components/Layout/Sidebar';
import { VUES_OPERATIONS, libelleVue } from './components/Layout/menu';
import { avecContexte, contexteDepuisRequete } from './components/Operations/journal';
import { TopBar } from './components/Layout/TopBar';
import { BandeauDemonstration } from './components/Layout/BandeauDemonstration';
import { SiteProvider } from './contexts/SiteContext';
import OfflineIndicator from './components/Offline/OfflineIndicator';
import { GardeVersion } from './components/Offline/GardeVersion';
import ErrorBoundary from './components/ErrorBoundary/ErrorBoundary';
import { Embleme } from './components/Brand/Marque';
import { EVENEMENT_ALLER_A } from './components/ui/navigation';
import { naviguer, routeCourante, routeListe, useRoute } from './components/ui/routeur';
import { HoteConfirmation } from './components/ui/DemandeConfirmation';
import { RouteurApp } from './routes/RouteurApp';
import { VUE_ACCUEIL, routeDeVue } from './routes/catalogue';


const LoadingFallback = () => (
  <div className="flex items-center justify-center h-96 animate-fade-in">
    <div className="text-center">
      <div className="relative">
        <div className="animate-spin rounded-full h-16 w-16 border-4 border-stone-200 mx-auto mb-4"></div>
        <div className="animate-spin rounded-full h-16 w-16 border-4 border-transparent border-t-bauxite-600 absolute top-0 left-1/2 -translate-x-1/2"></div>
      </div>
      <p className="text-slate-600 font-medium animate-pulse">Chargement du module...</p>
    </div>
  </div>
);

const MainApp = () => {
  const { user, loading, signOut } = useAuth();
  // Ecran courant porte par l'adresse sans `#` (lot T4, table
  // src/routes/catalogue.ts) : bouton retour du navigateur, lien partageable,
  // anciennes adresses `#/...` converties par le routeur ; le menu ouvre la
  // liste telle qu'elle a ete laissee (filtres conserves pendant la session).
  const route = useRoute();
  const currentView = route.vue || VUE_ACCUEIL;
  // Entre ecrans de la chaine transport, le contexte (date, site, shift,
  // camion, chauffeur, voyage, rotation) suit dans l'adresse.
  const setCurrentView = useCallback((vue: string) => {
    const depuis = routeCourante();
    const garder = VUES_OPERATIONS.has(vue) && VUES_OPERATIONS.has(depuis.vue);
    naviguer(garder ? avecContexte(routeListe(vue), contexteDepuisRequete(depuis.requete)) : routeListe(vue));
  }, []);
  const principal = useRef<HTMLElement>(null);
  // Menu lateral en tiroir sur telephone et tablette (sous 1024 px).
  const [menuOuvert, setMenuOuvert] = useState(false);
  const fermerMenu = useCallback(() => setMenuOuvert(false), []);
  const cleRoute = `${route.vue}/${route.mode}/${route.id ?? ''}/${route.action ?? ''}`;
  useEffect(() => { principal.current?.scrollTo?.({ top: 0 }); }, [cleRoute]);
  // Double authentification (D-045) : un compte avec facteur verifie passe
  // par le code TOTP avant d'entrer ; null = niveau pas encore lu.
  const [niveau, setNiveau] = useState<NiveauAssurance | null>(null);
  const lireNiveau = useCallback(async () => {
    const { data } = await supabase.auth.mfa.getAuthenticatorAssuranceLevel();
    setNiveau(data ? { currentLevel: data.currentLevel, nextLevel: data.nextLevel } : { currentLevel: null, nextLevel: null });
  }, []);
  useEffect(() => { if (user) lireNiveau(); else setNiveau(null); }, [user, lireNiveau]);
  // Liens des etats vides vers l'ecran de parametrage manquant (D-078).
  useEffect(() => {
    const aller = (e: Event) => { const vue = (e as CustomEvent<string>).detail; if (vue) setCurrentView(vue); };
    window.addEventListener(EVENEMENT_ALLER_A, aller);
    return () => window.removeEventListener(EVENEMENT_ALLER_A, aller);
  }, [setCurrentView]);

  if (loading) {
    return (
      <div className="min-h-screen bg-[#1a1411] flex flex-col items-center justify-center gap-6">
        <Embleme className="w-16 h-16 animate-pulse" />
        <div className="animate-spin rounded-full h-8 w-8 border-2 border-bauxite-400 border-t-transparent"></div>
      </div>
    );
  }

  if (!user) {
    return <LoginPage />;
  }

  if (verificationRequise(niveau)) {
    return <VerificationMfa onVerifie={lireNiveau} onDeconnexion={signOut} />;
  }

  return (
    <ErrorBoundary>
      <div className="flex h-screen bg-sable">
        <Sidebar currentView={currentView} onViewChange={setCurrentView} ouvert={menuOuvert} onFermer={fermerMenu} />
        <div className="flex min-w-0 flex-1 flex-col">
        <BandeauDemonstration />
        <div className="relative z-30 flex min-w-0 items-stretch">
          <button
            type="button"
            onClick={() => setMenuOuvert(true)}
            className="flex w-12 flex-shrink-0 items-center justify-center border-b border-stone-200/70 bg-white/80 text-stone-700 lg:hidden"
            aria-label="Ouvrir le menu"
          >
            <Menu className="h-6 w-6" />
          </button>
          <div className="min-w-0 flex-1">
            <TopBar
              sousTitre={routeDeVue(currentView)?.sousTitre ?? libelleVue(currentView)}
              onAllerA={setCurrentView}
            />
          </div>
        </div>
        <main ref={principal} className="min-w-0 flex-1 overflow-y-auto overflow-x-hidden">
          <div className="px-4 py-4 sm:p-6 xl:p-8">
            <Suspense fallback={<LoadingFallback />}>
              <div className="animate-fade-in">
                <RouteurApp route={route} onAllerA={setCurrentView} />
              </div>
            </Suspense>
          </div>
        </main>
        </div>
        <OfflineIndicator />
        <GardeVersion />
        <HoteConfirmation />
      </div>
    </ErrorBoundary>
  );
};

function App() {
  return (
    <AuthProvider>
      <LanguageProvider>
        <SiteProvider>
          <MainApp />
        </SiteProvider>
      </LanguageProvider>
    </AuthProvider>
  );
}

export default App;
