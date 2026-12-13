/**
 * Stockage de la file hors ligne (T6-04, TD-06, TD-13) : IndexedDB par
 * l'API native, sans dependance.
 *
 * - `file` : une operation par cle `id` (egal a son `clientId`) ;
 * - `meta` : liste blanche, horodatages de diagnostic.
 *
 * Repli : si IndexedDB est indisponible (navigation privee de certains
 * navigateurs, quota refuse), la file vit dans `localStorage` comme avant
 * T6 (cle `sigtb_offline_queue_v3`). Ce repli est aussi le retour arriere
 * documente du ticket : il est conserve jusqu'a la recette.
 */

import type { OfflineTransaction } from './fileHorsLigne';

export interface MagasinFile {
  readonly nature: 'indexeddb' | 'localstorage' | 'memoire';
  lireTout(): Promise<OfflineTransaction[]>;
  ecrire(transactions: OfflineTransaction[]): Promise<void>;
  retirer(ids: string[]): Promise<void>;
  lireMeta<T>(cle: string): Promise<T | undefined>;
  ecrireMeta(cle: string, valeur: unknown): Promise<void>;
}

export const NOM_BASE = 'sigtb-hors-ligne';
export const CLE_FILE_V3 = 'sigtb_offline_queue_v3';
export const CLE_FILE_V2 = 'sigtb_offline_queue_v2';
export const CLE_LISTE_LOCALE = 'sigtb_sync_liste_blanche_v1';
const CLE_META_LOCALE = 'sigtb_hors_ligne_meta_v1';

const copie = (t: OfflineTransaction): OfflineTransaction => JSON.parse(JSON.stringify(t)) as OfflineTransaction;

/** Magasin en memoire (tests vitest, et dernier repli sans aucun stockage). */
export function magasinMemoire(initial: OfflineTransaction[] = []): MagasinFile {
  const file = new Map(initial.map((t) => [t.id, copie(t)]));
  const meta = new Map<string, unknown>();
  return {
    nature: 'memoire',
    lireTout: async () => [...file.values()].map(copie),
    ecrire: async (ts) => { ts.forEach((t) => file.set(t.id, copie(t))); },
    retirer: async (ids) => { ids.forEach((id) => file.delete(id)); },
    lireMeta: async <T>(cle: string) => meta.get(cle) as T | undefined,
    ecrireMeta: async (cle, valeur) => { meta.set(cle, valeur); },
  };
}

/** Sous-ensemble de Storage utilise (injectable dans les tests). */
export interface StockageCleValeur {
  getItem(cle: string): string | null;
  setItem(cle: string, valeur: string): void;
  removeItem(cle: string): void;
}

const lireJson = (stockage: StockageCleValeur, cle: string): unknown => {
  const brut = stockage.getItem(cle);
  return brut === null ? undefined : JSON.parse(brut);
};

/** Repli `localStorage` (comportement anterieur a T6, conserve pour le retour arriere). */
export function magasinLocalStorage(stockage: StockageCleValeur): MagasinFile {
  const lire = () => lireFileV3(stockage);
  const ecrireTout = (ts: OfflineTransaction[]) => stockage.setItem(CLE_FILE_V3, JSON.stringify(ts));
  const meta = (): Record<string, unknown> => {
    const v = lireJson(stockage, CLE_META_LOCALE);
    return v && typeof v === 'object' ? (v as Record<string, unknown>) : {};
  };
  return {
    nature: 'localstorage',
    lireTout: async () => lire(),
    ecrire: async (ts) => {
      const parId = new Map(lire().map((t) => [t.id, t]));
      ts.forEach((t) => parId.set(t.id, t));
      ecrireTout([...parId.values()]);
    },
    retirer: async (ids) => { ecrireTout(lire().filter((t) => !ids.includes(t.id))); },
    lireMeta: async <T>(cle: string) => meta()[cle] as T | undefined,
    ecrireMeta: async (cle, valeur) => { stockage.setItem(CLE_META_LOCALE, JSON.stringify({ ...meta(), [cle]: valeur })); },
  };
}

const requete = <T>(r: IDBRequest<T>): Promise<T> => new Promise((ok, ko) => {
  r.onsuccess = () => ok(r.result);
  r.onerror = () => ko(r.error ?? new Error('Erreur IndexedDB'));
});

const fin = (tx: IDBTransaction): Promise<void> => new Promise((ok, ko) => {
  tx.oncomplete = () => ok();
  tx.onerror = () => ko(tx.error ?? new Error('Transaction IndexedDB en echec'));
  tx.onabort = () => ko(tx.error ?? new Error('Transaction IndexedDB annulee'));
});

/** Ouvre la base IndexedDB ; rejette si l'API est absente ou refusee. */
export async function ouvrirMagasinIndexedDb(fabrique: IDBFactory = indexedDB): Promise<MagasinFile> {
  const ouverture = fabrique.open(NOM_BASE, 1);
  ouverture.onupgradeneeded = () => {
    const db = ouverture.result;
    if (!db.objectStoreNames.contains('file')) db.createObjectStore('file', { keyPath: 'id' });
    if (!db.objectStoreNames.contains('meta')) db.createObjectStore('meta');
  };
  const db = await requete(ouverture);
  const magasin = (nom: 'file' | 'meta', mode: IDBTransactionMode) => {
    const tx = db.transaction(nom, mode);
    return { tx, store: tx.objectStore(nom) };
  };
  return {
    nature: 'indexeddb',
    lireTout: async () => {
      const { store } = magasin('file', 'readonly');
      return (await requete(store.getAll())) as OfflineTransaction[];
    },
    ecrire: async (ts) => {
      if (ts.length === 0) return;
      const { tx, store } = magasin('file', 'readwrite');
      ts.forEach((t) => store.put(copie(t)));
      await fin(tx);
    },
    retirer: async (ids) => {
      if (ids.length === 0) return;
      const { tx, store } = magasin('file', 'readwrite');
      ids.forEach((id) => store.delete(id));
      await fin(tx);
    },
    lireMeta: async <T>(cle: string) => {
      const { store } = magasin('meta', 'readonly');
      return (await requete(store.get(cle))) as T | undefined;
    },
    ecrireMeta: async (cle, valeur) => {
      const { tx, store } = magasin('meta', 'readwrite');
      store.put(valeur, cle);
      await fin(tx);
    },
  };
}

const estTransaction = (t: unknown): t is OfflineTransaction => {
  const o = t as Partial<OfflineTransaction> | null;
  return !!o && typeof o.id === 'string' && !!o.id.trim()
    && typeof o.clientId === 'string' && !!o.clientId.trim()
    && typeof o.fonction === 'string' && !!o.fonction.trim()
    && !!o.args && typeof o.args === 'object' && !Array.isArray(o.args);
};

const lireFileV3 = (stockage: StockageCleValeur): OfflineTransaction[] => {
  const file = lireJson(stockage, CLE_FILE_V3);
  if (file === undefined) return [];
  if (!Array.isArray(file) || !file.every(estTransaction)
    || new Set(file.map((t) => t.id)).size !== file.length) {
    throw new Error('Format de la file hors ligne v3 invalide');
  }
  return file;
};

/**
 * Reprise des files `localStorage` (v3 de D-154, v2 de D-100) dans le
 * magasin cible, sans perte : les elements sont ecrits AVANT que les cles
 * soient effacees ; une erreur d'ecriture laisse les cles intactes (la
 * reprise sera retentee au prochain chargement). Un element sans compte
 * est rattache a `compte` s'il est connu (session presente sur le poste),
 * sinon il reste « sans compte » et sera rattache au premier compte qui se
 * connecte (comportement anterieur : la file n'etait liee a aucun compte).
 * Renvoie le nombre d'elements repris.
 */
export async function reprendreFileLocalStorage(
  stockage: StockageCleValeur,
  cible: MagasinFile,
  compte: string | null,
): Promise<number> {
  // Repli localStorage : la cle v3 EST le magasin ; seule la v2 est reprise.
  const versLocal = cible.nature === 'localstorage';
  const v3 = lireFileV3(stockage);
  const v2 = lireJson(stockage, CLE_FILE_V2);
  if (v2 !== undefined && !Array.isArray(v2)) {
    throw new Error('Format de la file hors ligne v2 invalide');
  }
  const reprises: OfflineTransaction[] = versLocal ? [] :
    v3.map((t) => ({ ...t, compte: t.compte ?? compte ?? undefined }));
  const ids = new Set(v3.map((t) => t.id));
  for (const t of v2 ?? []) {
    // Les anciennes files pouvaient employer des identifiants numeriques.
    const id = Number.isFinite(t?.id) ? String(t.id) : t?.id;
    if (!estTransaction({ ...t, id })) throw new Error('Operation hors ligne v2 invalide');
    if (t.status === 'synced') continue;
    if (ids.has(id)) throw new Error('Identifiant hors ligne en double');
    ids.add(id);
    reprises.push({
      id, clientId: t.clientId, timestamp: Number(t.timestamp) || Date.now(),
      fonction: t.fonction, args: t.args,
      status: t.status === 'a_arbitrer' ? 'a_arbitrer' : 'en_attente',
      retryCount: 0, error: typeof t.error === 'string' ? t.error : undefined,
      compte: compte ?? undefined,
    });
  }
  if (reprises.length > 0) await cible.ecrire(reprises);
  const liste = versLocal ? null : lireJson(stockage, CLE_LISTE_LOCALE);
  if (Array.isArray(liste)) await cible.ecrireMeta('liste_blanche', liste);
  try {
    stockage.removeItem(CLE_FILE_V2);
    if (!versLocal) {
      stockage.removeItem(CLE_FILE_V3);
      stockage.removeItem(CLE_LISTE_LOCALE);
    }
  } catch { /* les elements sont deja dans la cible ; une reprise repetee est idempotente par id */ }
  return reprises.length;
}
