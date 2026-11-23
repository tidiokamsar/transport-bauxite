/**
 * Copies de lecture par liste (T6-05, doc 22 section 8.2) : derniere liste
 * lue en ligne, conservee sur le poste pour etre consultee hors connexion,
 * toujours datee (« hors connexion, donnees du JJ/MM HH:MM ») et jamais
 * presentee comme actuelle.
 *
 * Regles :
 * - seulement les referentiels de la doc 22 (engins, chauffeurs, sites,
 *   shifts) : ni montants de factures, ni donnees RH, ni indicateurs ;
 * - rattachees au compte (`auth.uid`) : un compte ne lit jamais la copie
 *   d'un autre ; elles viennent de requetes faites sous sa session (RLS) ;
 * - effacees a la deconnexion et a l'expiration de session (`offline.ts`) ;
 * - base IndexedDB distincte de la file (`sigtb-copies-lecture`) : effacer
 *   les copies ne touche jamais une saisie en attente.
 */

export const VUES_COPIABLES: readonly string[] = ['vehicles', 'drivers', 'sites', 'shifts'];
/** Au-dela, la liste n'est pas copiee (le stockage du poste n'est pas un entrepot). */
export const MAX_LIGNES_COPIE = 2000;
export const NOM_BASE_COPIES = 'sigtb-copies-lecture';

export interface CopieLecture<T = unknown> {
  compte: string;
  vue: string;
  /** Heure locale de la lecture en ligne copiee (ms). */
  copieLe: number;
  lignes: T[];
}

export interface MagasinCopies {
  lire(cle: string): Promise<CopieLecture | undefined>;
  ecrire(cle: string, copie: CopieLecture): Promise<void>;
  vider(): Promise<void>;
}

export const estCopiable = (vue: string): boolean => VUES_COPIABLES.includes(vue);
export const cleCopie = (compte: string, vue: string): string => `${compte}:${vue}`;

/** JJ/MM HH:MM, heure locale du poste. */
export const formaterDateCopie = (ms: number): string => new Date(ms).toLocaleString('fr-FR', {
  day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit',
});

export function magasinCopiesMemoire(): MagasinCopies {
  const m = new Map<string, CopieLecture>();
  return {
    lire: async (cle) => {
      const c = m.get(cle);
      return c ? (JSON.parse(JSON.stringify(c)) as CopieLecture) : undefined;
    },
    ecrire: async (cle, copie) => { m.set(cle, JSON.parse(JSON.stringify(copie)) as CopieLecture); },
    vider: async () => { m.clear(); },
  };
}

const requete = <T>(r: IDBRequest<T>): Promise<T> => new Promise((ok, ko) => {
  r.onsuccess = () => ok(r.result);
  r.onerror = () => ko(r.error ?? new Error('Erreur IndexedDB'));
});

export async function ouvrirMagasinCopiesIndexedDb(fabrique: IDBFactory = indexedDB): Promise<MagasinCopies> {
  const ouverture = fabrique.open(NOM_BASE_COPIES, 1);
  ouverture.onupgradeneeded = () => {
    if (!ouverture.result.objectStoreNames.contains('copies')) ouverture.result.createObjectStore('copies');
  };
  const db = await requete(ouverture);
  const store = (mode: IDBTransactionMode) => db.transaction('copies', mode).objectStore('copies');
  return {
    lire: async (cle) => (await requete(store('readonly').get(cle))) as CopieLecture | undefined,
    ecrire: async (cle, copie) => { await requete(store('readwrite').put(copie, cle)); },
    vider: async () => { await requete(store('readwrite').clear()); },
  };
}

export class CopiesLecture {
  private magasin: Promise<MagasinCopies> | null = null;

  constructor(
    private readonly ouvrir: () => Promise<MagasinCopies>,
    private readonly maintenant: () => number = () => Date.now(),
  ) {}

  private acces(): Promise<MagasinCopies> {
    if (!this.magasin) this.magasin = this.ouvrir();
    return this.magasin;
  }

  /** Copie une liste lue en ligne ; renvoie false si elle n'est pas copiable. */
  async enregistrer(compte: string | null, vue: string, lignes: unknown[]): Promise<boolean> {
    if (!compte || !estCopiable(vue) || lignes.length > MAX_LIGNES_COPIE) return false;
    let serialisees: unknown[];
    try {
      serialisees = JSON.parse(JSON.stringify(lignes)) as unknown[];
    } catch {
      return false;
    }
    try {
      await (await this.acces()).ecrire(cleCopie(compte, vue), { compte, vue, copieLe: this.maintenant(), lignes: serialisees });
      return true;
    } catch {
      return false;
    }
  }

  /** Copie du compte pour cette liste, ou null (aucune, autre compte, stockage indisponible). */
  async lire<T = unknown>(compte: string | null, vue: string): Promise<CopieLecture<T> | null> {
    if (!compte || !estCopiable(vue)) return null;
    try {
      const c = await (await this.acces()).lire(cleCopie(compte, vue));
      if (!c || c.compte !== compte || c.vue !== vue || !Array.isArray(c.lignes) || typeof c.copieLe !== 'number') return null;
      return c as CopieLecture<T>;
    } catch {
      return null;
    }
  }

  /** Deconnexion ou fin de session : toutes les copies du poste sont effacees. */
  async effacerTout(): Promise<void> {
    try {
      await (await this.acces()).vider();
    } catch {
      // Stockage indisponible : aucune copie n'a pu y etre ecrite.
    }
  }
}

export const copiesLecture = new CopiesLecture(async () => {
  if (typeof indexedDB === 'undefined') return magasinCopiesMemoire();
  try {
    return await ouvrirMagasinCopiesIndexedDb();
  } catch {
    return magasinCopiesMemoire();
  }
});
