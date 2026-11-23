import { Users, Building2, SlidersHorizontal, MapPin, History, ListOrdered, FileStack, CircleDot, UserCheck } from 'lucide-react';
import { ecrireRoute, type RouteApp } from '../ui/routeur';

// Pages de l'Administration (lot T4 restes) et redirection des anciennes
// adresses de Parametres (onglets, comptes). Teste par pagesAdmin.test.ts.

/** Pages de l'Administration, dans l'ordre des anciens onglets. */
export const PAGES_ADMIN: { vue: string; onglet: string; libelle: string; icone: typeof Users; acces?: 'admin' | 'pneus' }[] = [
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
  const page = PAGES_ADMIN.find((p) => p.onglet === onglet) ?? PAGES_ADMIN[0];
  return ecrireRoute({ vue: page.vue, mode: 'liste', requete: reste });
};
