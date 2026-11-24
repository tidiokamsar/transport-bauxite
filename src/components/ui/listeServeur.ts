import { valeursFiltre, type EtatListe, type SensTri } from './liste';

// Pagination serveur de PageListe (lot T2-17, R-04) : la page, le tri, la
// recherche et les filtres simples sont traduits en requete PostgREST
// (.range, .order, .or, .eq) avec un compte exact ; la liste n'est plus
// chargee en entier ni tronquee a la limite du serveur. Regles pures,
// testees dans listeServeur.test.ts. Aucune ecriture ici.

/** Plafond de lignes renvoyees par PostgREST par requete (PGRST_DB_MAX_ROWS, deploy/vps/docker-compose.yml). */
export const LIMITE_SERVEUR = 1000;

/** Taille des lots de l'export CSV d'une liste paginee cote serveur. */
export const TAILLE_LOT_EXPORT = 1000;

/** Nombre maximal de lignes exportees en une fois (au-dela : message, jamais de troncature muette). */
export const PLAFOND_EXPORT = 50000;

export interface ReponseServeur<T> {
  data: T[] | null;
  error: { message: string; code?: string } | null;
  count?: number | null;
}

/**
 * Sous-ensemble du constructeur de requetes PostgREST utilise par la
 * pagination serveur (supabase.from(...).select(..., { count: 'exact' })).
 */
export interface RequetePaginable<T> extends PromiseLike<ReponseServeur<T>> {
  or(filtres: string): RequetePaginable<T>;
  eq(colonne: string, valeur: string): RequetePaginable<T>;
  order(colonne: string, options?: { ascending?: boolean; nullsFirst?: boolean }): RequetePaginable<T>;
  range(debut: number, fin: number): RequetePaginable<T>;
}

/**
 * Filtre traduit en requete : egalite sur une colonne (plusieurs valeurs
 * possibles, D-252), ou fonction propre au module (une seule valeur).
 */
export interface FiltreServeur<T> {
  id: string;
  /** Colonne PostgREST comparee par egalite a la valeur choisie. */
  champ?: string;
  /** Traduction libre (plage, in, is null...) ; prioritaire sur champ. */
  appliquer?: (q: RequetePaginable<T>, valeur: string) => RequetePaginable<T>;
}

export interface DefinitionServeur<T> {
  /** Colonnes de la recherche (ilike, l'une ou l'autre). Sans colonne : pas de recherche serveur. */
  recherche?: string[];
  /** Colonne PostgREST de chaque colonne de liste triable cote serveur (id de colonne -> colonne). */
  tri?: Record<string, string>;
  /** Tri applique quand l'adresse n'en porte pas (et toujours en second, pour un ordre stable). */
  triDefaut?: { colonne: string; sens: SensTri };
  filtres?: FiltreServeur<T>[];
}

/** Bornes inclusives de .range() pour une page (1 = premiere). */
export const bornesPage = (page: number, taille: number) => {
  const p = Math.max(1, Math.floor(page));
  const t = Math.max(1, Math.floor(taille));
  return { debut: (p - 1) * t, fin: p * t - 1 };
};

/** Valeur d'un filtre .or() entre guillemets : virgules, points et parentheses ne cassent plus la syntaxe. */
const guillemets = (v: string) => `"${v.replace(/\\/g, '\\\\').replace(/"/g, '\\"')}"`;

/** Filtre .or() de la recherche (ilike sur chaque colonne), ou null si rien a chercher. */
export const filtreRecherche = (colonnes: string[] | undefined, texte: string): string | null => {
  const t = texte.trim().replace(/[*%]/g, ' ').replace(/\s+/g, ' ').trim();
  if (!t || !colonnes?.length) return null;
  return colonnes.map((c) => `${c}.ilike.${guillemets(`*${t}*`)}`).join(',');
};

/** Applique recherche, filtres, tri et page a la requete de base. */
export const appliquerEtatServeur = <T,>(
  base: RequetePaginable<T>,
  etat: Pick<EtatListe, 'recherche' | 'filtres' | 'tri' | 'sens' | 'page' | 'taille'>,
  def: DefinitionServeur<T>,
  bornes = bornesPage(etat.page, etat.taille),
): RequetePaginable<T> => {
  let q = base;
  const ou = filtreRecherche(def.recherche, etat.recherche);
  if (ou) q = q.or(ou);
  for (const f of def.filtres ?? []) {
    const v = etat.filtres[f.id];
    if (!v) continue;
    if (f.appliquer) q = f.appliquer(q, v);
    else if (f.champ) {
      // Plusieurs valeurs (D-252) : l'une ou l'autre, par un filtre in.() entre guillemets.
      const vals = valeursFiltre(v);
      q = vals.length > 1 ? q.or(`${f.champ}.in.(${vals.map(guillemets).join(',')})`) : q.eq(f.champ, vals[0] ?? v);
    }
  }
  const colonneTri = etat.tri ? def.tri?.[etat.tri] : undefined;
  if (colonneTri) q = q.order(colonneTri, { ascending: etat.sens === 'asc', nullsFirst: false });
  if (def.triDefaut && def.triDefaut.colonne !== colonneTri) q = q.order(def.triDefaut.colonne, { ascending: def.triDefaut.sens === 'asc', nullsFirst: false });
  return q.range(bornes.debut, bornes.fin);
};

/** Position dans la liste complete, d'apres le compte exact du serveur. */
export const paginationServeur = (total: number, page: number, taille: number, nbLignes: number) => {
  const pages = Math.max(1, Math.ceil(total / taille));
  const p = Math.max(1, page);
  const debut = nbLignes ? (p - 1) * taille + 1 : 0;
  return { page: p, pages, debut, fin: nbLignes ? debut + nbLignes - 1 : 0, horsLimites: total > 0 && p > pages };
};

/** Vrai quand une lecture non paginee a renvoye exactement sa limite : la liste peut etre incomplete. */
export const limiteAtteinte = (nbLignes: number | null | undefined, limite = LIMITE_SERVEUR) =>
  typeof nbLignes === 'number' && limite > 0 && nbLignes >= limite;

/** Message d'avertissement d'une lecture qui a atteint sa limite (null sinon). */
export const messageLimite = (nbLignes: number | null | undefined, limite = LIMITE_SERVEUR, quoi = 'lignes') =>
  limiteAtteinte(nbLignes, limite)
    ? `Affichage limité aux ${limite.toLocaleString('fr-FR')} ${quoi} les plus récentes : la liste peut être incomplète. Restreignez la période ou les filtres.`
    : null;

/**
 * Lit toutes les lignes correspondant a l'etat (recherche, filtres, tri) par
 * lots, pour l'export : la limite du serveur n'ampute jamais l'export.
 */
export const lireParLots = async <T,>(
  base: () => RequetePaginable<T>,
  etat: Pick<EtatListe, 'recherche' | 'filtres' | 'tri' | 'sens'>,
  def: DefinitionServeur<T>,
  { lot = TAILLE_LOT_EXPORT, plafond = PLAFOND_EXPORT } = {},
): Promise<{ lignes: T[]; erreur: string; plafonne: boolean }> => {
  const toutes: T[] = [];
  for (let debut = 0; debut < plafond; debut += lot) {
    const fin = Math.min(debut + lot, plafond) - 1;
    const { data, error } = await appliquerEtatServeur(base(), { ...etat, page: 1, taille: lot }, def, { debut, fin });
    if (error) return { lignes: toutes, erreur: error.message, plafonne: false };
    const page = data ?? [];
    toutes.push(...page);
    if (page.length < fin - debut + 1) return { lignes: toutes, erreur: '', plafonne: false };
  }
  return { lignes: toutes, erreur: '', plafonne: true };
};

const SANS_ETAT = { recherche: '', filtres: {}, tri: null, sens: 'asc' as SensTri };

/**
 * Lit toutes les lignes d'une requete bornee (periode, site...) par lots de
 * 1 000, ordre stable par `colonneStable` en second : pour les ecrans qui
 * calculent des totaux sur l'ensemble (un total ne doit jamais porter sur
 * une liste amputee par la limite du serveur).
 */
export const lireTout = <T,>(
  base: () => RequetePaginable<T>,
  colonneStable = 'id',
  options?: { lot?: number; plafond?: number },
) => lireParLots(base, SANS_ETAT, { triDefaut: { colonne: colonneStable, sens: 'asc' } }, options);
