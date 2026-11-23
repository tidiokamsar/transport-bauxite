import { ecrireRoute, type RouteApp } from '../ui/routeur';

// Sous-pages routees du Dispatch (lot T4 restes, T4-11) : chaque ancien
// onglet a son adresse (/operations/dispatch/<page>), declaree dans
// src/routes/catalogue.ts. Les memes composants lisent les memes donnees ;
// seule l'adresse change. L'ancienne forme ?onglet=<cle> est redirigee.

export type OngletDispatch = 'affectations' | 'recommandations' | 'ressources' | 'simulation' | 'voyages' | 'supervision' | 'shift' | 'journal';

export const ONGLETS_DISPATCH: { cle: OngletDispatch; libelle: string; vue: string }[] = [
  { cle: 'affectations', libelle: 'Affectations', vue: 'dispatch' },
  { cle: 'recommandations', libelle: 'Recommandations', vue: 'dispatch-recommandations' },
  { cle: 'ressources', libelle: 'Ressources', vue: 'dispatch-ressources' },
  { cle: 'simulation', libelle: 'Simulation', vue: 'dispatch-simulation' },
  { cle: 'voyages', libelle: 'Voyages par état', vue: 'dispatch-voyages' },
  { cle: 'supervision', libelle: 'Supervision', vue: 'dispatch-supervision' },
  { cle: 'shift', libelle: 'Shift et préparation', vue: 'dispatch-shift' },
  { cle: 'journal', libelle: 'Journal', vue: 'dispatch-journal' },
];

/** Sous-page affichee pour une route du Dispatch (affectations par defaut). */
export const ongletDeRoute = (route: Pick<RouteApp, 'vue'>): OngletDispatch =>
  ONGLETS_DISPATCH.find((o) => o.vue === route.vue)?.cle ?? 'affectations';

/** Adresse d'une sous-page ; la requete (contexte date, site, ressources) est conservee, sans `onglet`. */
export const adresseOnglet = (cle: OngletDispatch, requete: Record<string, string> = {}): string => {
  const reste = Object.fromEntries(Object.entries(requete).filter(([k]) => k !== 'onglet'));
  const vue = ONGLETS_DISPATCH.find((o) => o.cle === cle)?.vue ?? 'dispatch';
  return ecrireRoute({ vue, mode: 'liste', requete: reste });
};

/** Ancienne adresse `/operations/dispatch?onglet=<cle>` : sous-page equivalente, sinon null. */
export const redirectionOnglet = (route: RouteApp): string | null => {
  if (route.vue !== 'dispatch' || route.mode !== 'liste' || !route.requete.onglet) return null;
  const o = ONGLETS_DISPATCH.find((x) => x.cle === route.requete.onglet);
  return adresseOnglet(o?.cle ?? 'affectations', route.requete);
};
