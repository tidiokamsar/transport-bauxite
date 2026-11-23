import { useEffect, useState, type ReactNode } from 'react';
import { supabase } from '../../lib/supabase';
import { PageCompte } from './PageCompte';
import { PageStatutCompte } from './PageStatutCompte';
import { FicheSociete } from './FicheSociete';
import { ReglagesServeur } from './ReglagesServeur';
import { AffectationsSites } from './AffectationsSites';
import { Delegations } from './Delegations';
import { JournalConnexions } from './JournalConnexions';
import { Referentiels } from './Referentiels';
import { useAuth } from '../../contexts/AuthContext';
import { Users, Building2, SlidersHorizontal, Edit, Plus, Search, UserX, UserCheck, MapPin, History, ListOrdered, FileStack, CircleDot } from 'lucide-react';
import { ecrireRoute, naviguer, prendreAnnonce, routeAction, routeListe, routeNouveau, useRoute, type RouteApp } from '../ui/routeur';
import { Badge, type TeinteStatut } from '../ui/Badge';
import { Bandeau, Chargement, MessageErreur } from '../ui/Etats';
import { CatalogueFichesView } from '../Fiches/CatalogueFichesView';
import { ParametragePneus } from '../Pneus/ParametragePneus';
import { droitsPneus } from '../Pneus/socle';

// Administration (lot T4 restes, T4-09) : l'ancien ecran a onglets
// « Parametres » est decoupe en pages routees sous /admin (utilisateurs,
// organisations, affectations, delegations, journal de connexion,
// referentiels, catalogue des fiches, pneus, reglages). Memes lectures et
// memes ecritures qu'avant ; seule l'adresse change. /admin/parametres et
// ses anciennes adresses (?onglet=..., /admin/parametres/<id>/modifier)
// sont redirigees vers la page equivalente.

interface Profile {
  id: string;
  email: string;
  full_name: string;
  role: string;
  phone: string;
  department: string;
  status: string;
  photo_url: string;
  created_at: string;
  last_login: string;
}

/** Pages de l'Administration, dans l'ordre des anciens onglets. */
const PAGES: { vue: string; onglet: string; libelle: string; icone: typeof Users; acces?: 'admin' | 'pneus' }[] = [
  { vue: 'admin-utilisateurs', onglet: 'users', libelle: 'Utilisateurs', icone: Users },
  { vue: 'admin-organisations', onglet: 'organisations', libelle: 'Organisations', icone: Building2 },
  { vue: 'admin-affectations', onglet: 'affectations', libelle: 'Affectations multisites', icone: MapPin },
  { vue: 'admin-delegations', onglet: 'delegations', libelle: 'Délégations', icone: UserCheck },
  { vue: 'admin-connexions', onglet: 'connexions', libelle: 'Journal de connexion', icone: History },
  { vue: 'admin-referentiels', onglet: 'referentiels', libelle: 'Référentiels et numérotation', icone: ListOrdered },
  // Catalogue des fiches, cachets et delegations de signature (D-139) : administrateur.
  { vue: 'admin-catalogue-fiches', onglet: 'catalogue-fiches', libelle: 'Catalogue des fiches et cachets', icone: FileStack, acces: 'admin' },
  // Parametrage des pneus (D-141) : administrateur et ecriture maintenance.
  { vue: 'admin-pneus', onglet: 'pneus', libelle: 'Pneus', icone: CircleDot, acces: 'pneus' },
  { vue: 'admin-reglages', onglet: 'general', libelle: 'Général', icone: SlidersHorizontal },
];

/** Ancienne adresse de Parametres (onglet, compte) -> page de l'Administration. */
export const adresseAdminDepuisParametres = (route: RouteApp): string => {
  const { onglet, ...reste } = route.requete;
  if (route.mode === 'nouveau') return ecrireRoute({ vue: 'admin-utilisateurs', mode: 'nouveau', requete: reste });
  if ((route.mode === 'modifier' || route.mode === 'detail') && route.id) {
    return ecrireRoute({ vue: 'admin-utilisateurs', mode: 'modifier', id: route.id, requete: reste });
  }
  const page = PAGES.find((p) => p.onglet === onglet) ?? PAGES[0];
  return ecrireRoute({ vue: page.vue, mode: 'liste', requete: reste });
};

const useAccesAdmin = () => {
  const { hasPermission, profile } = useAuth();
  // Reglages serveur (table settings) : politique reservee a l'administrateur
  // actif (is_admin) ; la fiche societe accepte aussi le droit settings.
  const estAdmin = profile?.role === 'admin';
  const accesPneus = estAdmin || hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  return { estAdmin, accesPneus };
};

/** Cadre commun : titre, navigation entre les pages (liens), contenu. */
const CadreAdmin = ({ vue, children }: { vue: string; children: ReactNode }) => {
  const { estAdmin, accesPneus } = useAccesAdmin();
  const pages = PAGES.filter((p) => !p.acces || (p.acces === 'admin' ? estAdmin : accesPneus));
  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-3xl font-bold text-texte">Administration</h1>
        <p className="mt-1 text-texte-2">Gestion des utilisateurs et paramètres système</p>
      </div>
      <nav aria-label="Pages de l'administration" className="flex gap-2 overflow-x-auto pb-2">
        {pages.map((p) => {
          const Icone = p.icone;
          const actif = p.vue === vue;
          return (
            <a key={p.vue} href={routeListe(p.vue)} aria-current={actif ? 'page' : undefined}
              className={`flex items-center gap-2 whitespace-nowrap rounded-lg px-4 py-2 text-sm transition-colors ${actif
                ? 'bg-action font-semibold text-action-texte'
                : 'border border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`}>
              <Icone className="h-4 w-4" aria-hidden="true" />
              {p.libelle}
            </a>
          );
        })}
      </nav>
      {children}
    </div>
  );
};

const ROLES: Record<string, { label: string; teinte: TeinteStatut }> = {
  admin: { label: 'Admin', teinte: 'danger' },
  director: { label: 'Directeur', teinte: 'controle' },
  operations_manager: { label: 'Opérations', teinte: 'info' },
  fleet_manager: { label: 'Flotte', teinte: 'controle' },
  maintenance_chief: { label: 'Maintenance', teinte: 'attention' },
  logistician: { label: 'Logisticien', teinte: 'info' },
  accountant: { label: 'Comptable', teinte: 'succes' },
  contract_manager: { label: 'Contrats', teinte: 'info' },
  driver: { label: 'Chauffeur', teinte: 'neutre' },
};
const STATUTS: Record<string, { label: string; teinte: TeinteStatut }> = {
  active: { label: 'Actif', teinte: 'succes' },
  inactive: { label: 'Inactif', teinte: 'neutre' },
  suspended: { label: 'Suspendu', teinte: 'danger' },
};

const PageUtilisateurs = () => {
  const { profile } = useAuth();
  const [users, setUsers] = useState<Profile[]>([]);
  const [loading, setLoading] = useState(true);
  const [erreurListe, setErreurListe] = useState('');
  const [searchTerm, setSearchTerm] = useState('');
  const [message] = useState(() => prendreAnnonce());

  useEffect(() => {
    supabase.from('profiles').select('*').order('created_at', { ascending: false })
      .then(({ data, error }) => {
        setErreurListe(error ? `Comptes indisponibles : ${error.message}` : '');
        setUsers((data as Profile[] | null) ?? []);
        setLoading(false);
      });
  }, []);

  const filteredUsers = users.filter((user) =>
    user.email?.toLowerCase().includes(searchTerm.toLowerCase())
    || user.full_name?.toLowerCase().includes(searchTerm.toLowerCase()));

  if (loading) return <Chargement />;

  return (
    <div className="rounded-xl border border-bordure bg-surface shadow-sm">
      <div className="border-b border-bordure p-6">
        <div className="mb-4 flex flex-wrap items-center justify-between gap-3">
          <h2 className="text-xl font-bold text-texte">Gestion des utilisateurs</h2>
          <button onClick={() => naviguer(routeNouveau('admin-utilisateurs'))}
            className="flex items-center gap-2 rounded-lg bg-action px-4 py-2 font-semibold text-action-texte hover:bg-action-survol">
            <Plus className="h-4 w-4" />
            Ajouter utilisateur
          </button>
        </div>
        <MessageErreur className="mb-3">{erreurListe}</MessageErreur>
        {message && <Bandeau niveau="succes" className="mb-3">{message}</Bandeau>}
        <div className="relative">
          <Search className="absolute left-3 top-1/2 h-5 w-5 -translate-y-1/2 text-texte-3" aria-hidden="true" />
          <input type="text" placeholder="Rechercher un utilisateur..." aria-label="Rechercher un utilisateur" value={searchTerm}
            onChange={(e) => setSearchTerm(e.target.value)} className="w-full rounded-lg border border-bordure-forte bg-surface py-2 pl-10 pr-4 text-texte" />
        </div>
      </div>

      <div className="overflow-x-auto">
        <table className="w-full">
          <thead className="border-b border-bordure bg-surface-2">
            <tr>
              {['Utilisateur', 'Rôle', 'Département', 'Statut', 'Créé le', 'Actions'].map((t) => (
                <th key={t} className="px-6 py-3 text-left text-xs font-medium uppercase text-texte-3">{t}</th>
              ))}
            </tr>
          </thead>
          <tbody className="divide-y divide-bordure">
            {filteredUsers.map((user) => {
              const nom = user.full_name || user.email;
              const role = ROLES[user.role] ?? { label: user.role, teinte: 'neutre' as const };
              const statut = STATUTS[user.status] ?? { label: user.status, teinte: 'neutre' as const };
              return (
                <tr key={user.id} className="hover:bg-surface-2">
                  <td className="px-6 py-4">
                    <div className="flex items-center gap-3">
                      {user.photo_url ? (
                        <img src={user.photo_url} alt="" className="h-10 w-10 rounded-full" />
                      ) : (
                        <div className="flex h-10 w-10 items-center justify-center rounded-full bg-info-doux">
                          <Users className="h-5 w-5 text-info-texte" aria-hidden="true" />
                        </div>
                      )}
                      <div>
                        <div className="font-medium text-texte">{user.full_name || 'Nom non défini'}</div>
                        <div className="text-sm text-texte-2">{user.email}</div>
                      </div>
                    </div>
                  </td>
                  <td className="px-6 py-4"><Badge teinte={role.teinte}>{role.label}</Badge></td>
                  <td className="px-6 py-4 text-sm text-texte-2">{user.department || '-'}</td>
                  <td className="px-6 py-4"><Badge teinte={statut.teinte}>{statut.label}</Badge></td>
                  <td className="px-6 py-4 text-sm text-texte-2">{new Date(user.created_at).toLocaleDateString('fr-FR')}</td>
                  <td className="px-6 py-4">
                    <div className="flex items-center gap-2">
                      <button onClick={() => naviguer(ecrireRoute({ vue: 'admin-utilisateurs', mode: 'modifier', id: user.id }))}
                        className="rounded p-1 text-info-texte hover:bg-info-doux" title="Modifier">
                        <Edit className="h-4 w-4" />
                      </button>
                      {user.id !== profile?.id && user.status === 'active' && (
                        <a href={routeAction('admin-utilisateurs', user.id, 'desactiver')} aria-label={`Désactiver ${nom}`}
                          className="flex items-center gap-1 rounded px-2 py-1 text-xs text-danger-texte hover:bg-danger-doux">
                          <UserX className="h-4 w-4" aria-hidden="true" /> Désactiver
                        </a>
                      )}
                      {user.id !== profile?.id && user.status !== 'active' && (
                        <a href={routeAction('admin-utilisateurs', user.id, 'reactiver')} aria-label={`Réactiver ${nom}`}
                          className="flex items-center gap-1 rounded px-2 py-1 text-xs text-succes-texte hover:bg-succes-doux">
                          <UserCheck className="h-4 w-4" aria-hidden="true" /> Réactiver
                        </a>
                      )}
                    </div>
                  </td>
                </tr>
              );
            })}
          </tbody>
        </table>
      </div>
    </div>
  );
};

const PageOrganisations = () => {
  const [organisations, setOrganisations] = useState<{ id: string; raison_sociale: string; statut: string }[]>([]);
  const [nouvelleOrg, setNouvelleOrg] = useState('');
  const [erreur, setErreur] = useState('');

  const charger = async () => {
    const { data, error } = await supabase.from('organisations').select('id, raison_sociale, statut').order('raison_sociale');
    if (error) setErreur(`Organisations indisponibles : ${error.message}`);
    setOrganisations((data as { id: string; raison_sociale: string; statut: string }[] | null) ?? []);
  };
  useEffect(() => { void charger(); }, []);

  const creerOrganisation = async () => {
    const nom = nouvelleOrg.trim();
    if (!nom) return;
    const { error } = await supabase.rpc('definir_organisation', { p_id: null, p_donnees: { raison_sociale: nom }, p_motif: null });
    if (error) { setErreur(`Organisation refusée par le serveur : ${error.message}`); return; }
    setErreur('');
    setNouvelleOrg('');
    void charger();
  };

  return (
    <div className="rounded-2xl border border-bordure bg-surface p-6">
      <h2 className="mb-1 text-lg font-semibold text-texte">Organisations</h2>
      <p className="mb-4 text-sm text-texte-2">
        Référentiel des organisations (D-038) : chaque site s'y rattache ; la création est réservée à l'administrateur.
      </p>
      <MessageErreur className="mb-3">{erreur}</MessageErreur>
      <div className="mb-4 flex gap-2">
        <input value={nouvelleOrg} onChange={(e) => setNouvelleOrg(e.target.value)} aria-label="Raison sociale de la nouvelle organisation"
          placeholder="Raison sociale de la nouvelle organisation" className="flex-1 rounded-lg border border-bordure-forte bg-surface px-4 py-2 text-texte" />
        <button onClick={creerOrganisation} className="flex items-center gap-1 rounded-lg bg-action px-4 py-2 text-sm font-semibold text-action-texte hover:bg-action-survol">
          <Plus className="h-4 w-4" /> Créer
        </button>
      </div>
      <table className="w-full">
        <thead className="border-b border-bordure bg-surface-2">
          <tr>
            <th className="px-6 py-3 text-left text-xs font-medium uppercase text-texte-3">Raison sociale</th>
            <th className="px-6 py-3 text-left text-xs font-medium uppercase text-texte-3">Statut</th>
          </tr>
        </thead>
        <tbody className="divide-y divide-bordure">
          {organisations.map((o) => (
            <tr key={o.id} className="hover:bg-surface-2">
              <td className="px-6 py-4 font-medium text-texte">{o.raison_sociale}</td>
              <td className="px-6 py-4 text-sm text-texte-2">{o.statut === 'active' ? 'Active' : 'Inactive'}</td>
            </tr>
          ))}
          {organisations.length === 0 && (
            <tr><td className="px-6 py-4 text-sm text-texte-3" colSpan={2}>Aucune organisation saisie.</td></tr>
          )}
        </tbody>
      </table>
    </div>
  );
};

/** Redirection des anciennes adresses de Parametres (onglets, comptes). */
const RedirectionParametres = ({ route }: { route: RouteApp }) => {
  useEffect(() => { naviguer(adresseAdminDepuisParametres(route), { remplacer: true }); }, [route]);
  return <Chargement />;
};

export const AdminSettingsView = () => {
  const route = useRoute();
  const { hasPermission } = useAuth();
  const { estAdmin, accesPneus } = useAccesAdmin();
  const { profile } = useAuth();
  const droitsPneusLecteur = droitsPneus(hasPermission, profile?.role);

  if (route.vue === 'settings') return <RedirectionParametres route={route} />;

  if (route.vue === 'admin-utilisateurs') {
    if (route.mode === 'nouveau') return <PageCompte />;
    if ((route.mode === 'modifier' || route.mode === 'detail') && route.id) return <PageCompte key={route.id} id={route.id} />;
    if (route.mode === 'action' && route.id && (route.action === 'desactiver' || route.action === 'reactiver')) {
      return <PageStatutCompte key={`${route.id}-${route.action}`} id={route.id} action={route.action} />;
    }
  }

  const contenu = (() => {
    switch (route.vue) {
      case 'admin-utilisateurs': return <PageUtilisateurs />;
      case 'admin-organisations': return <PageOrganisations />;
      case 'admin-affectations': return <AffectationsSites />;
      case 'admin-delegations': return <Delegations administration />;
      case 'admin-connexions': return <JournalConnexions />;
      case 'admin-referentiels': return <Referentiels />;
      case 'admin-catalogue-fiches': return estAdmin ? <CatalogueFichesView />
        : <MessageErreur>Catalogue des fiches réservé à l'administrateur.</MessageErreur>;
      case 'admin-pneus': return accesPneus ? <ParametragePneus droits={droitsPneusLecteur} />
        : <MessageErreur>Paramétrage des pneus réservé à l'administrateur et à l'écriture maintenance.</MessageErreur>;
      case 'admin-reglages': return (
        <div className="grid grid-cols-1 gap-6 xl:grid-cols-2">
          <FicheSociete peutEcrire={hasPermission('settings', 'edit') || hasPermission('settings', 'create')} />
          <ReglagesServeur peutEcrire={estAdmin} />
        </div>
      );
      default: return null;
    }
  })();

  return <CadreAdmin vue={route.vue}>{contenu}</CadreAdmin>;
};
