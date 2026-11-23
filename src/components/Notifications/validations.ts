import { adresseCanonique } from '../ui/routeur';

// File de validations (D-056, lot T3) : element tel que rendu par la
// fonction serveur mes_validations, et mises en forme pures (testees).

export interface ElementValidation {
  categorie: string;
  objet: string;
  reference: string | null;
  detail: string | null;
  depuis: string | null;
  ecran: string;
  objet_id?: string | null;
  role_attendu?: string | null;
  lien?: string | null;
  age_heures?: number | null;
}

/** Anciennete lisible : « moins d'une heure », « 5 h », « 3 j » (au-dela de 48 h). */
export const libelleAge = (heures: number | null | undefined): string => {
  if (heures === null || heures === undefined || !Number.isFinite(heures) || heures < 0) return 'ancienneté inconnue';
  if (heures < 1) return "moins d'une heure";
  if (heures < 48) return `${Math.floor(heures)} h`;
  return `${Math.floor(heures / 24)} j`;
};

/** Teinte de l'anciennete : sans delai parametre (KD-07), seul l'ordre de grandeur est signale. */
export const teinteAge = (heures: number | null | undefined): 'gris' | 'orange' | 'rouge' => {
  if (heures === null || heures === undefined || heures < 24) return 'gris';
  return heures < 72 ? 'orange' : 'rouge';
};

/** Regroupe par categorie, les plus anciens d'abord, categories dans l'ordre de leur element le plus ancien. */
export const regrouperParCategorie = (elements: ElementValidation[]): { categorie: string; elements: ElementValidation[] }[] => {
  const tries = [...elements].sort((a, b) => (a.depuis ?? '').localeCompare(b.depuis ?? ''));
  const groupes = new Map<string, ElementValidation[]>();
  for (const e of tries) {
    const liste = groupes.get(e.categorie);
    if (liste) liste.push(e); else groupes.set(e.categorie, [e]);
  }
  return [...groupes.entries()].map(([categorie, liste]) => ({ categorie, elements: liste }));
};

/**
 * Adresse de la page d'action : le lien serveur s'il est sur l'application,
 * sinon aucune. Le serveur produit encore l'ancienne forme `#/vue/id` (aucune
 * migration modifiee, lot T4) : elle est convertie en adresse sans `#` ; la
 * forme `/pilier/module/id` est acceptee telle quelle.
 */
export const lienAction = (e: ElementValidation): string | null => {
  if (!e.lien) return null;
  if (e.lien.startsWith('#/')) return adresseCanonique(e.lien);
  if (e.lien.startsWith('/') && !e.lien.startsWith('//')) return e.lien;
  return null;
};
