// Logique pure de la page des delais (lot T3, D-196 (5)) : regroupement par
// famille et lecture du champ heures. Aucune valeur par defaut.

export interface DelaiFiche {
  code: string;
  nom: string;
  module: string | null;
  etape: string;
  rang: number;
  cle: string;
  delai_heures: number | null;
  modifie_le: string | null;
}

export interface EntreeJournalDelai {
  id: number;
  cle: string;
  avant: number | null;
  apres: number | null;
  motif: string;
  auteur: string | null;
  le: string;
}

/** Etapes dans l'ordre de la vue serveur (rang 1 a 3). */
export const ETAPES_DELAI: Record<string, string> = {
  retour: 'retour',
  saisie: 'saisie',
  validation: 'validation',
};

export interface FamilleDelais { code: string; nom: string; etapes: Record<string, DelaiFiche> }

/** Une ligne par famille, ordre du code ; etapes indexees par nom. */
export const groupeParFamille = (lignes: DelaiFiche[]): FamilleDelais[] => {
  const parCode = new Map<string, FamilleDelais>();
  for (const l of lignes) {
    const f = parCode.get(l.code) ?? { code: l.code, nom: l.nom, etapes: {} };
    f.etapes[l.etape] = l;
    parCode.set(l.code, f);
  }
  return [...parCode.values()].sort((a, b) => a.code.localeCompare(b.code));
};

/**
 * Champ heures : vide = aucun delai (null) ; entier de 1 a 8760 ; sinon
 * 'invalide'. Aucune valeur n'est deduite ni completee.
 */
export const lireHeures = (texte: string): number | null | 'invalide' => {
  const t = texte.trim();
  if (t === '') return null;
  if (!/^\d{1,4}$/.test(t)) return 'invalide';
  const n = Number(t);
  return n >= 1 && n <= 8760 ? n : 'invalide';
};
