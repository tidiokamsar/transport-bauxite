import { lireAffine, type Affine } from './calage';

// Plans de site en surimpression des cartes (D-209 proposee, suite de
// D-206) : selection des plans affichables et memorisation par utilisateur
// des choix d'affichage. Logique pure, testee (plansCarte.test.ts).
//
// La lecture passe par v_plans_site (security_invoker) : la RLS de
// plans_site (plan_site_lisible) reste seule juge de ce qui est lisible.
// Le filtre ci-dessous ne fait que retenir, parmi les lignes lisibles,
// celles qui peuvent etre posees sur une carte : plan valide, non retire,
// image presente, calage complet, site courant.

export interface PlanCarte {
  id: string;
  site_id: string;
  nom: string;
  site_nom: string;
  statut: string;
  chemin: string | null;
  largeur_px: number | null;
  hauteur_px: number | null;
  transformation: unknown;
  opacite_defaut: number;
  erreur_max_m: number | null;
  date_document: string | null;
  source_document: string;
  cale_le: string | null;
  retire_le: string | null;
}

export const COLONNES_PLANS_CARTE =
  'id, site_id, nom, site_nom, statut, chemin, largeur_px, hauteur_px, transformation, opacite_defaut, erreur_max_m, date_document, source_document, cale_le, retire_le';

/** Plan affichable : la transformation est deja lue et les dimensions connues. */
export interface PlanAffichable extends PlanCarte {
  affine: Affine;
  largeur: number;
  hauteur: number;
  chemin: string;
}

/**
 * Plans posables sur la carte : valides, non retires, avec image et calage
 * complets, du site courant (site null : tous les sites lisibles), tries
 * par nom.
 */
export const selectionnerPlans = (lignes: readonly PlanCarte[], site: string | null): PlanAffichable[] =>
  lignes
    .filter((p) => p.statut === 'valide' && !p.retire_le && (!site || p.site_id === site))
    .flatMap((p) => {
      const affine = lireAffine(p.transformation);
      const largeur = Number(p.largeur_px);
      const hauteur = Number(p.hauteur_px);
      if (!p.chemin || !affine || !(largeur > 0) || !(hauteur > 0)) return [];
      return [{ ...p, chemin: p.chemin, affine, largeur, hauteur }];
    })
    .sort((a, b) => a.nom.localeCompare(b.nom, 'fr'));

// ---------------------------------------------------------------------
// Zones et pistes validees (referentiel geographique, D-158)
// ---------------------------------------------------------------------

export interface ZoneLue {
  site_id: string | null;
  statut: string;
  en_vigueur?: boolean | null;
  geometrie: unknown;
}

/** Zones et pistes en service et en vigueur du site courant, avec une forme dessinee. */
export const selectionnerZones = <Z extends ZoneLue>(zones: readonly Z[], site: string | null): Z[] =>
  zones.filter((z) => z.statut === 'en_service' && z.en_vigueur !== false && z.geometrie && (!site || z.site_id === site));

// ---------------------------------------------------------------------
// Memorisation par utilisateur (localStorage, jamais en base)
// ---------------------------------------------------------------------

export const OPACITE_MIN = 0.1;
export const OPACITE_MAX = 1;

export interface ChoixPlan { visible: boolean; opacite: number }
export interface PreferencesPlans {
  plans: Record<string, ChoixPlan>;
  zones: boolean;
}

export const cleStockagePlans = (utilisateur: string) => `sigtb.carte.plans.${utilisateur}`;

const borner = (o: number) => Math.min(OPACITE_MAX, Math.max(OPACITE_MIN, o));

/** Preferences relues ; tout contenu illisible ou mal forme est ignore. */
export const lirePreferences = (brut: string | null): PreferencesPlans => {
  if (!brut) return { plans: {}, zones: false };
  try {
    const o = JSON.parse(brut) as { plans?: unknown; zones?: unknown };
    const plans: Record<string, ChoixPlan> = {};
    if (o && typeof o.plans === 'object' && o.plans !== null) {
      for (const [id, v] of Object.entries(o.plans as Record<string, unknown>)) {
        const c = v as { visible?: unknown; opacite?: unknown } | null;
        if (!c || typeof c.visible !== 'boolean' || typeof c.opacite !== 'number' || !Number.isFinite(c.opacite)) continue;
        plans[id] = { visible: c.visible, opacite: borner(c.opacite) };
      }
    }
    return { plans, zones: o?.zones === true };
  } catch {
    return { plans: {}, zones: false };
  }
};

/** Lecture protegee (stockage indisponible : preferences vides). */
export const chargerPreferences = (stockage: Pick<Storage, 'getItem'> | null, utilisateur: string | null): PreferencesPlans => {
  if (!stockage || !utilisateur) return { plans: {}, zones: false };
  try {
    return lirePreferences(stockage.getItem(cleStockagePlans(utilisateur)));
  } catch {
    return { plans: {}, zones: false };
  }
};

/** Ecriture protegee ; renvoie false si le stockage est indisponible (le choix vaut alors pour la session). */
export const enregistrerPreferences = (
  stockage: Pick<Storage, 'setItem'> | null, utilisateur: string | null, p: PreferencesPlans,
): boolean => {
  if (!stockage || !utilisateur) return false;
  try {
    stockage.setItem(cleStockagePlans(utilisateur), JSON.stringify(p));
    return true;
  } catch {
    return false;
  }
};

/** Choix d'un plan : memorise, sinon masque avec l'opacite par defaut du plan (aucun plan affiche par defaut, D-206). */
export const choixDuPlan = (p: PreferencesPlans, plan: Pick<PlanCarte, 'id' | 'opacite_defaut'>): ChoixPlan =>
  p.plans[plan.id] ?? { visible: false, opacite: borner(Number(plan.opacite_defaut) || 0.6) };

export const modifierChoix = (
  p: PreferencesPlans, plan: Pick<PlanCarte, 'id' | 'opacite_defaut'>, changement: Partial<ChoixPlan>,
): PreferencesPlans => {
  const c = { ...choixDuPlan(p, plan), ...changement };
  return { ...p, plans: { ...p.plans, [plan.id]: { visible: c.visible, opacite: borner(c.opacite) } } };
};

/** Date courte lisible (jj/mm/aaaa) ; null : « non renseignée ». */
export const dateCourte = (iso: string | null): string => {
  if (!iso) return 'non renseignée';
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? 'non renseignée' : d.toLocaleDateString('fr-FR');
};
