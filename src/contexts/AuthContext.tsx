import { createContext, useCallback, useContext, useEffect, useState, ReactNode } from 'react';
import { User, Session } from '@supabase/supabase-js';
import { supabase, Profile } from '../lib/supabase';
import { droitDeVue, routeDeVue } from '../routes/catalogue';

interface Permission {
  module: string;
  can_view: boolean;
  can_create: boolean;
  can_edit: boolean;
  can_delete: boolean;
  can_approve: boolean;
}

interface AuthContextType {
  user: User | null;
  profile: Profile | null;
  session: Session | null;
  permissions: Permission[];
  loading: boolean;
  signIn: (email: string, password: string) => Promise<void>;
  signOut: () => Promise<void>;
  /** sansDelegation : droit propre seulement (un droit recu ne se redelegue pas, D-064). */
  hasPermission: (module: string, action: 'view' | 'create' | 'edit' | 'delete' | 'approve', sansDelegation?: boolean) => boolean;
  canAccessModule: (moduleId: string) => boolean;
  /**
   * Ecran a montrer dans l'interface (menu, Tous les modules, recherche, Mon
   * travail) : canAccessModule, et pour les ecrans du Publisher Center le
   * compte doit etre un compte de l'editeur (est_editeur() du serveur, qui
   * garde deja toutes les operations editeur). Masquage d'interface seulement
   * (lot S1) : aucun droit n'est change, la garde des routes reste
   * canAccessModule et le serveur reste seul juge.
   */
  voitEcran: (vue: string) => boolean;
  /** Compte de l'editeur (est_editeur()) ; false tant que non confirme par le serveur. */
  estEditeur: boolean;
  /** Erreur du dernier chargement des delegations recues (D-064), null si aucune. */
  erreurDelegations: string | null;
  rafraichirDelegations: () => Promise<void>;
}

const AuthContext = createContext<AuthContextType | undefined>(undefined);

/** Contexte d'authentification s'il existe (composants communs rendus aussi hors fournisseur, en test). */
export const useAuthFacultatif = () => useContext(AuthContext);

export const useAuth = () => {
  const context = useContext(AuthContext);
  if (!context) {
    throw new Error('useAuth must be used within AuthProvider');
  }
  return context;
};

export const AuthProvider = ({ children }: { children: ReactNode }) => {
  const [user, setUser] = useState<User | null>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [session, setSession] = useState<Session | null>(null);
  const [permissions, setPermissions] = useState<Permission[]>([]);
  const [droitsSpecifiques, setDroitsSpecifiques] = useState<{ module: string; niveau: string }[]>([]);
  // Delegations recues en vigueur (D-064), statut calcule par le serveur.
  const [delegationsRecues, setDelegationsRecues] = useState<{ module: string; niveau: string; donne_lecture: boolean }[]>([]);
  const [erreurDelegations, setErreurDelegations] = useState<string | null>(null);
  const [estEditeur, setEstEditeur] = useState(false);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    supabase.auth.getSession().then(({ data: { session } }) => {
      (async () => {
        setSession(session);
        setUser(session?.user ?? null);
        if (session?.user) {
          await fetchProfile(session.user.id);
        }
        setLoading(false);
      })();
    });

    const { data: { subscription } } = supabase.auth.onAuthStateChange((_event, session) => {
      (async () => {
        setSession(session);
        setUser(session?.user ?? null);
        if (session?.user) {
          await fetchProfile(session.user.id);
        } else {
          setProfile(null);
          setPermissions([]);
          setDroitsSpecifiques([]);
          setDelegationsRecues([]);
          setErreurDelegations(null);
          setEstEditeur(false);
        }
      })();
    });

    return () => subscription.unsubscribe();
  }, []);

  const fetchProfile = async (userId: string) => {
    const { data, error } = await supabase
      .from('profiles')
      .select('*')
      .eq('id', userId)
      .maybeSingle();

    if (error) {
      console.error('Error fetching profile:', error);
      return;
    }

    setProfile(data);

    if (data?.role) {
      await fetchPermissions(data.role);
      await fetchDroitsSpecifiques(userId);
      await fetchDelegationsRecues(userId);
      await fetchEstEditeur();
      await updateLastLogin();
    }
  };

  // Droits specifiques par utilisateur (D-036) : ils priment sur la matrice
  // du role, comme dans has_module_view / has_module_write cote serveur.
  const fetchDroitsSpecifiques = async (userId: string) => {
    const { data, error } = await supabase
      .from('droits_utilisateur')
      .select('module, niveau')
      .eq('utilisateur', userId);

    if (error) {
      console.error('Error fetching module rights:', error);
      return;
    }

    setDroitsSpecifiques(data ?? []);
  };

  // Delegations recues : une delegation commence, expire ou est revoquee sans
  // action de l'utilisateur ; relues periodiquement et au retour sur l'onglet.
  // Le serveur reste seul juge (has_module_*) ; l'erreur est exposee a l'ecran.
  const fetchDelegationsRecues = async (userId: string) => {
    const { data, error } = await supabase.rpc('mes_delegations');
    if (error) {
      console.error('Error fetching delegations:', error);
      setErreurDelegations(error.message);
      return;
    }
    setErreurDelegations(null);
    setDelegationsRecues(((data ?? []) as { delegue: string; module: string; niveau: string; statut: string; donne_lecture: boolean }[])
      .filter(d => d.delegue === userId && d.statut === 'active'));
  };

  // Compte de l'editeur (Publisher Center) : lu tel quel du serveur
  // (est_editeur, migration 20270107090000) ; une erreur ou une reponse autre
  // que true laisse les ecrans editeur masques (le serveur les refuserait).
  const fetchEstEditeur = async () => {
    const { data, error } = await supabase.rpc('est_editeur');
    setEstEditeur(!error && data === true);
  };

  const fetchPermissions = async (role: string) => {
    const { data, error } = await supabase
      .from('role_permissions')
      .select('*')
      .eq('role', role);

    if (error) {
      console.error('Error fetching permissions:', error);
      return;
    }

    setPermissions(data || []);
  };

  // Derniere connexion de l'appelant seulement (marquer_connexion, lot T2,
  // D-200 proposee) ; l'echec n'empeche pas la connexion.
  const updateLastLogin = async () => {
    await supabase.rpc('marquer_connexion');
  };

  const rafraichirDelegations = useCallback(async () => {
    if (user?.id) await fetchDelegationsRecues(user.id);
  }, [user?.id]);

  useEffect(() => {
    if (!user?.id) return;
    const relire = () => { if (document.visibilityState === 'visible') void rafraichirDelegations(); };
    const minuterie = window.setInterval(relire, 5 * 60 * 1000);
    document.addEventListener('visibilitychange', relire);
    return () => { window.clearInterval(minuterie); document.removeEventListener('visibilitychange', relire); };
  }, [user?.id, rafraichirDelegations]);

  const hasPermission = (module: string, action: 'view' | 'create' | 'edit' | 'delete' | 'approve', sansDelegation = false): boolean => {
    if (profile?.role === 'admin') return true;

    // Attribution specifique (D-036) : lecture ou ecriture, avant la matrice.
    const specifique = droitsSpecifiques.find(d => d.module === module);
    if (specifique) {
      if (action === 'view') return specifique.niveau === 'lecture' || specifique.niveau === 'ecriture';
      return specifique.niveau === 'ecriture';
    }

    // Delegation en vigueur (D-064) : ecriture, et lecture du module si le
    // delegant la detient (meme regle que has_module_view) ; approbation
    // deleguee depuis D-082 (has_module_approve), sans l'ecriture.
    const delegations = sansDelegation ? [] : delegationsRecues.filter(d => d.module === module);
    if (action === 'view' && delegations.some(d => d.donne_lecture)) return true;
    if (action === 'approve' && delegations.some(d => d.niveau === 'approbation')) return true;
    if (action !== 'view' && action !== 'approve' && delegations.some(d => d.niveau === 'ecriture')) return true;

    const permission = permissions.find(p => p.module === module);
    if (!permission) return false;

    const actionMap = {
      view: permission.can_view,
      create: permission.can_create,
      edit: permission.can_edit,
      delete: permission.can_delete,
      approve: permission.can_approve,
    };

    return actionMap[action] || false;
  };

  const canAccessModule = (moduleId: string): boolean => {
    if (profile?.role === 'admin') return true;

    // Droit de lecture lu dans la table des routes (lot T4, src/routes/
    // catalogue.ts, reprise a l'identique de l'ancienne table de ce fichier) :
    // une entree peut citer plusieurs modules, l'ecran s'ouvre si l'un d'eux
    // est lisible (miroir des politiques de lecture du serveur).
    const droit = droitDeVue(moduleId);
    if (!droit) return false;
    if (droit === 'connecte') return true;
    return droit
      .some((m) => hasPermission(m, 'view'));
  };

  const voitEcran = (vue: string): boolean =>
    canAccessModule(vue) && (routeDeVue(vue)?.pilier !== 'editeur' || estEditeur);

  const signIn = async (email: string, password: string) => {
    const { error } = await supabase.auth.signInWithPassword({
      email,
      password,
    });

    if (error) throw error;
  };

  const signOut = async () => {
    try {
      await supabase.auth.signOut();
    } catch (error) {
      console.error('Error during sign out:', error);
    } finally {
      setSession(null);
      setUser(null);
      setProfile(null);
      setPermissions([]);
      setDroitsSpecifiques([]);
      setEstEditeur(false);
    }
  };

  return (
    <AuthContext.Provider
      value={{
        user,
        profile,
        session,
        permissions,
        loading,
        signIn,
        signOut,
        hasPermission,
        canAccessModule,
        voitEcran,
        estEditeur,
        erreurDelegations,
        rafraichirDelegations,
      }}
    >
      {children}
    </AuthContext.Provider>
  );
};
