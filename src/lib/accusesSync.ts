/**
 * Accuses de la porte de synchronisation (D-154) : interpretation locale,
 * sans dependance (testee par vitest).
 */

/** Accuse renvoye par `synchroniser_saisies_mobile`, une entree par ligne. */
export interface AccuseSync {
  rang?: number;
  client_id?: string | null;
  accuse?: 'accepte' | 'deja_recu' | 'refuse' | 'a_arbitrer';
  statut?: string;
  statut_origine?: string;
  code?: string | null;
  motif?: string | null;
  reessayable?: boolean;
  resultat?: unknown;
}

export type DecisionAccuse =
  | { action: 'retirer' }
  | { action: 'garder'; status: 'refuse' | 'a_arbitrer'; motif: string }
  | { action: 'renvoyer'; motif: string };

/** Traduit un accuse serveur en decision locale (fonction pure, testee). */
export function interpreterAccuse(a: AccuseSync | undefined): DecisionAccuse {
  if (!a) return { action: 'renvoyer', motif: 'Aucun accuse recu pour cette operation : elle sera renvoyee.' };
  const effectif = a.accuse === 'deja_recu' ? a.statut_origine : (a.accuse ?? a.statut);
  if (effectif === 'accepte' || effectif === 'ok') return { action: 'retirer' };
  const motif = a.motif || (a.code ? `Code ${a.code}` : 'Refus sans motif');
  if (a.reessayable) return { action: 'renvoyer', motif };
  if (effectif === 'a_arbitrer') return { action: 'garder', status: 'a_arbitrer', motif };
  return { action: 'garder', status: 'refuse', motif };
}
