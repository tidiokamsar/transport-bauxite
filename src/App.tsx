import { useCallback, useEffect, useRef, useState, Suspense } from 'react';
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
import { BandeauMiseAJour } from './components/Layout/BandeauMiseAJour';
import { GlobalSearchModal } from './components/Search/GlobalSearchModal';
import { Chargement } from './components/ui/Etats';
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


const LoadingFallback = () => <Chargement message="Chargement du module…" className="h-64" />;

// Menu replie en rail d'icones : choix garde sur le poste (confort, jamais
// une donnee metier ; stockage indisponible = menu deplie).
const CLE_MENU_REPLIE = 'sigtb.menu.replie';
const lireMenuReplie = () => {
  try { return localStorage.getItem(CLE_MENU_REPLIE) === '1'; } catch { return false; }
};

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
  const [menuReplie, setMenuReplie] = useState(lireMenuReplie);
  const basculerReplie = useCallback(() => setMenuReplie((r) => {
    try { localStorage.setItem(CLE_MENU_REPLIE, r ? '0' : '1'); } catch { /* stockage indisponible */ }
    return !r;
  }), []);
  // Recherche globale (D-061), ouverte par l'en-tete, le menu ou Ctrl K.
  const [recherche, setRecherche] = useState(false);
  const ouvrirRecherche = useCallback(() => setRecherche(true), []);
  useEffect(() => {
    const raccourci = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
        e.preventDefault();
        setRecherche(true);
      }
    };
    window.addEventListener('keydown', raccourci);
    return () => window.removeEventListener('keydown', raccourci);
  }, []);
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
      <div role="status" className="flex min-h-screen flex-col items-center justify-center gap-5 bg-menu-haut text-menu-texte">
        <Embleme className="h-14 w-14 rounded-xl motion-safe:animate-pulse" />
        <div className="h-1 w-40 overflow-hidden rounded-full bg-white/10" aria-hidden="true">
          <div className="h-full w-1/3 rounded-full bg-menu-accent motion-safe:animate-[chargement_1.2s_ease-in-out_infinite]" />
        </div>
        <p className="text-sm text-menu-texte-2">Ouverture de la session…</p>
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
      <div className="flex h-screen bg-fond">
        {/* Lien d'evitement (clavier) : un bouton, l'adresse etant portee par le routeur. */}
        <button type="button" onClick={() => principal.current?.focus()}
          className="sr-only focus:not-sr-only focus:fixed focus:left-2 focus:top-2 focus:z-[200] focus:rounded-md focus:bg-surface focus:px-3 focus:py-2 focus:text-sm focus:font-semibold focus:text-texte focus:shadow-flottant">
          Aller au contenu
        </button>
        <Sidebar
          currentView={currentView}
          onViewChange={setCurrentView}
          ouvert={menuOuvert}
          onFermer={fermerMenu}
          replie={menuReplie}
          onBasculerReplie={basculerReplie}
          onRecherche={ouvrirRecherche}
        />
        <div className="flex min-w-0 flex-1 flex-col">
          <BandeauDemonstration />
          <TopBar
            sousTitre={routeDeVue(currentView)?.sousTitre ?? libelleVue(currentView)}
            onAllerA={setCurrentView}
            onOuvrirMenu={() => setMenuOuvert(true)}
            onRecherche={ouvrirRecherche}
          />
          <BandeauMiseAJour />
          <main id="contenu-principal" ref={principal} tabIndex={-1} className="min-w-0 flex-1 overflow-y-auto overflow-x-hidden focus:outline-none">
            <div className="mx-auto w-full max-w-[1600px] px-4 py-5 sm:px-6 sm:py-6 xl:px-8">
              <Suspense fallback={<LoadingFallback />}>
                <div className="animate-fade-in">
                  <RouteurApp route={route} onAllerA={setCurrentView} />
                </div>
              </Suspense>
            </div>
          </main>
        </div>
        <GlobalSearchModal isOpen={recherche} onClose={() => setRecherche(false)} onAllerA={setCurrentView} />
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
