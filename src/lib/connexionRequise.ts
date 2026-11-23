/**
 * Actions qui exigent une connexion (T6-06, doc 22 section 9) : fonction
 * pure, testee par vitest. Hors connexion, seule une fonction de la liste
 * blanche `sync_operations_autorisees` peut etre mise en file ; toute autre
 * action est desactivee avec ce motif, jamais tentee puis echouee.
 */

export const LIBELLE_CONNEXION_REQUISE = 'Nécessite une connexion';

export const MOTIF_CONNEXION_REQUISE =
  'Nécessite une connexion : cette décision doit être vérifiée par le serveur au moment où elle est prise.';

/**
 * Renvoie le motif d'interdiction, ou null si l'action est possible.
 * `fonctionHorsLigne` : fonction serveur appelee par l'action quand elle passe
 * par la file hors ligne (`saisirHorsLigne`) ; absente, l'action exige le reseau.
 */
export function motifConnexionRequise(
  enLigne: boolean,
  fonctionHorsLigne: string | undefined,
  estAutorisee: (fonction: string) => boolean,
): string | null {
  if (enLigne) return null;
  if (fonctionHorsLigne && estAutorisee(fonctionHorsLigne)) return null;
  return MOTIF_CONNEXION_REQUISE;
}
