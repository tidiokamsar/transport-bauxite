/**
 * Copies de lecture par liste (T6-05, doc 22 section 8.2) : derniere liste
 * lue en ligne, conservee sur le poste pour etre consultee hors connexion,
 * toujours datee (« hors connexion, donnees du JJ/MM HH:MM ») et jamais
 * presentee comme actuelle.
 *
 * Regles :
 * - seulement les listes de la doc 22 section 8.2 : referentiels (engins,
 *   chauffeurs, sites, shifts) et, depuis D-210, listes du terrain (fiches
 *   du poste, postes de travail) et, depuis D-241, referentiels des saisies
 *   terrain (cuves, livraisons a receptionner, depots, articles, pneus,
 *   positions, ordres de travail) ; ni montants de factures, ni donnees RH,
 *   ni indicateurs ;
 * - rattachees au compte (`auth.uid`) : un compte ne lit jamais la copie
 *   d'un autre ; elles viennent de requetes faites sous sa session (RLS) ;
 * - bornees au perimetre site du compte (D-210 : site du profil, ou
 *   « global ») : apres un changement d'affectation, une copie de l'ancien
 *   site n'est plus lue ; une liste qui depend d'un contexte (fiches : date
 *   et site choisis) n'est copiee et relue que pour ce contexte, affiche ;
 * - effacees a la deconnexion et a l'expiration de session (`offline.ts`) ;
 * - base IndexedDB distincte de la file (`sigtb-copies-lecture`) : effacer
 *   les copies ne touche jamais une saisie en attente.
 */

export const VUES_COPIABLES: readonly string[] = ['vehicles', 'drivers', 'sites', 'shifts', 'fiches', 'postes',
  // D-241 (lot M8) : referentiels des saisies terrain (cuves, livraisons CBG non receptionnees, depots,
  // articles, pneus et positions des engins, ordres de travail ouverts) ; aucun montant ni prix.
  'terrain-cuves', 'terrain-livraisons', 'terrain-depots', 'terrain-articles', 'terrain-pneus', 'terrain-positions', 'terrain-ordres', 'terrain-engins', 'terrain-sites'];
/** Listes qui dependent d'un contexte (date, site choisi) : copiees et relues pour ce contexte seulement. */
export const VUES_A_CONTEXTE: readonly string[] = ['fiches'];
/** Copies gardees au plus par compte et par liste a contexte (les plus recentes) : D-210, revue M-2. */
export const MAX_CONTEXTES_COPIES = 20;
/** Vue technique : dernier perimetre site lu pour le compte (affichage hors ligne sans profil). */
const VUE_PERIMETRE = '__perimetre__';
/** Au-dela, la liste n'est pas copiee (le stockage du poste n'est pas un entrepot). */
export const MAX_LIGNES_COPIE = 2000;
export const NOM_BASE_COPIES = 'sigtb-copies-lecture';

/** Borne d'une copie (D-210) : perimetre site du compte et contexte de la liste. */
export interface BorneCopie {
  /** Site du profil, ou 'global' pour un compte sans site. */
  perimetre: string;
  /** Contexte de la liste (ex. date et site des fiches), cle de la copie. */
  contexte?: string;
  /** Libelle du contexte affiche avec la copie. */
  libelleContexte?: string;
}

export interface CopieLecture<T = unknown> {
  compte: string;
  vue: string;
  perimetre?: string;
  contexte?: string;
  libelleContexte?: string;
  /** Heure locale de la lecture en ligne copiee (ms). */
  copieLe: number;
  lignes: T[];
}

export interface MagasinCopies {
  lire(cle: string): Promise<CopieLecture | undefined>;
  ecrire(cle: string, copie: CopieLecture): Promise<void>;
  vider(): Promise<void>;
  cles(): Promise<string[]>;
  retirer(cle: string): Promise<void>;
}

export const estCopiable = (vue: string): boolean => VUES_COPIABLES.includes(vue);
export const cleCopie = (compte: string, vue: string, borne?: BorneCopie): string =>
  borne ? `${compte}:${borne.perimetre}:${vue}${borne.contexte ? `:${borne.contexte}` : ''}` : `${compte}:${vue}`;

/** Copie permise : liste copiable, compte connu, contexte present si la liste en exige un. */
const permise = (compte: string | null, vue: string, borne?: BorneCopie): compte is string =>
  !!compte && estCopiable(vue) && (!VUES_A_CONTEXTE.includes(vue) || !!borne?.contexte);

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
    cles: async () => [...m.keys()],
    retirer: async (cle) => { m.delete(cle); },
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
    cles: async () => ((await requete(store('readonly').getAllKeys())) as IDBValidKey[]).map(String),
    retirer: async (cle) => { await requete(store('readwrite').delete(cle)); },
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
  async enregistrer(compte: string | null, vue: string, lignes: unknown[], borne?: BorneCopie): Promise<boolean> {
    if (!permise(compte, vue, borne) || lignes.length > MAX_LIGNES_COPIE) return false;
    let serialisees: unknown[];
    try {
      serialisees = JSON.parse(JSON.stringify(lignes)) as unknown[];
    } catch {
      return false;
    }
    try {
      const copie: CopieLecture = { compte, vue, copieLe: this.maintenant(), lignes: serialisees };
      if (borne) {
        copie.perimetre = borne.perimetre;
        if (borne.contexte) copie.contexte = borne.contexte;
        if (borne.libelleContexte) copie.libelleContexte = borne.libelleContexte;
      }
      const magasin = await this.acces();
      await magasin.ecrire(cleCopie(compte, vue, borne), copie);
      if (borne && VUES_A_CONTEXTE.includes(vue)) await this.borner(magasin, compte, vue);
      return true;
    } catch {
      return false;
    }
  }

  /** Copie du compte pour cette liste, ou null (aucune, autre compte, stockage indisponible). */
  async lire<T = unknown>(compte: string | null, vue: string, borne?: BorneCopie): Promise<CopieLecture<T> | null> {
    if (!permise(compte, vue, borne)) return null;
    try {
      const c = await (await this.acces()).lire(cleCopie(compte, vue, borne));
      if (!c || c.compte !== compte || c.vue !== vue || !Array.isArray(c.lignes) || typeof c.copieLe !== 'number') return null;
      // Copie d'un autre perimetre ou d'un autre contexte : jamais presentee.
      if (borne && (c.perimetre !== borne.perimetre || (c.contexte ?? undefined) !== (borne.contexte ?? undefined))) return null;
      return c as CopieLecture<T>;
    } catch {
      return null;
    }
  }

  /** Garde les MAX_CONTEXTES_COPIES copies les plus recentes du compte pour une liste a contexte. */
  private async borner(magasin: MagasinCopies, compte: string, vue: string): Promise<void> {
    const prefixe = `${compte}:`;
    const lues: { cle: string; copieLe: number }[] = [];
    for (const cle of await magasin.cles()) {
      if (!cle.startsWith(prefixe)) continue;
      const c = await magasin.lire(cle);
      if (c && c.compte === compte && c.vue === vue) lues.push({ cle, copieLe: c.copieLe });
    }
    lues.sort((a, b) => b.copieLe - a.copieLe);
    for (const { cle } of lues.slice(MAX_CONTEXTES_COPIES)) await magasin.retirer(cle);
  }

  /** Memorise le perimetre site du profil lu en ligne (M-1) ; efface avec les copies a la deconnexion. */
  async memoriserPerimetre(compte: string | null, perimetre: string): Promise<void> {
    if (!compte) return;
    try {
      await (await this.acces()).ecrire(`perimetre:${compte}`, { compte, vue: VUE_PERIMETRE, perimetre, copieLe: this.maintenant(), lignes: [] });
    } catch {
      // Stockage indisponible : aucune copie ne sera relue hors ligne sans profil.
    }
  }

  /** Dernier perimetre memorise pour ce compte, ou null. */
  async perimetreMemorise(compte: string | null): Promise<string | null> {
    if (!compte) return null;
    try {
      const c = await (await this.acces()).lire(`perimetre:${compte}`);
      return c && c.compte === compte && c.vue === VUE_PERIMETRE && typeof c.perimetre === 'string' ? c.perimetre : null;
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
