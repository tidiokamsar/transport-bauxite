// Lecture d'une requete pour les pages standard (D-090) : soit les lignes,
// soit l'erreur du serveur prefixee de ce qui etait lu. Une lecture refusee
// n'est jamais presentee comme une liste vide.

export interface Lecture<T> { lignes: T[] | null; erreur: string }

export const lire = async <T,>(
  requete: PromiseLike<{ data: unknown; error: { message: string } | null }>,
  quoi: string,
): Promise<Lecture<T>> => {
  const { data, error } = await requete;
  if (error) return { lignes: null, erreur: `Lecture impossible (${quoi}) : ${error.message}` };
  return { lignes: (Array.isArray(data) ? data : data ? [data] : []) as T[], erreur: '' };
};

/** Libelle d'une lecture refusee faute de droit (jamais presentee comme vide). */
export const PAS_DE_DROIT_LECTURE = 'Pas de droit de lecture';

/**
 * Refus de droit : code 42501, ou message de refus de PostgreSQL ou de
 * PostgREST. Limite : une politique RLS qui filtre rend une liste vide sans
 * erreur ; ce cas ne se distingue pas d'une absence de donnees.
 */
export const estRefusDeDroit = (e: { code?: string | null; message?: string | null } | null | undefined): boolean =>
  Boolean(e && (e.code === '42501' || /permission denied|row-level security|insufficient privilege/i.test(e.message ?? '')));

/** Comme `lire`, mais un refus de droit devient « Pas de droit de lecture (quoi). ». */
export const lireAvecDroit = async <T,>(
  requete: PromiseLike<{ data: unknown; error: { message: string; code?: string | null } | null }>,
  quoi: string,
): Promise<Lecture<T>> => {
  const { data, error } = await requete;
  if (error) {
    return { lignes: null, erreur: estRefusDeDroit(error) ? `${PAS_DE_DROIT_LECTURE} (${quoi}).` : `Lecture impossible (${quoi}) : ${error.message}` };
  }
  return { lignes: (Array.isArray(data) ? data : data ? [data] : []) as T[], erreur: '' };
};

/** Ligne d'identifiant `id` dans un resultat (robuste a une reponse non filtree). */
export const trouver = <T extends { id: string },>(lignes: T[] | null, id: string): T | null =>
  (lignes ?? []).find((l) => l.id === id) ?? null;

/** Identifiant sans caractere de la syntaxe des filtres PostgREST (virgule, point, parenthese) : utilisable dans .or(). */
export const identifiantSur = (id: string) => /^[A-Za-z0-9-]{1,64}$/.test(id);
