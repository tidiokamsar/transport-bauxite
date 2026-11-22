/**
 * File de saisie hors ligne SIGTB (D-100, raccordee a la porte unique D-154).
 *
 * Regles non negociees :
 * - une operation filee n'est JAMAIS presentee comme validee : le retour
 *   porte `file: true` et une erreur explicite, sans identifiant fictif ;
 * - la file est envoyee par lot a `synchroniser_saisies_mobile`, seule porte
 *   des saisies hors ligne (PWA et Android). Le serveur tient la liste
 *   blanche (`sync_operations_autorisees`) ; la copie locale ne sert qu'a
 *   refuser tot une fonction que le serveur refuserait ;
 * - chaque operation garde son identifiant client jusqu'a l'accuse serveur ;
 *   un renvoi apres une reponse perdue reutilise le meme identifiant et le
 *   serveur repond « deja_recu » avec le resultat d'origine ;
 * - une operation n'est retiree de la file qu'apres un accuse « accepte » ;
 *   un refus ou un conflit a arbitrer reste affiche avec son motif jusqu'a
 *   ce que la personne le retire elle-meme. Aucune correction automatique.
 */

import { supabase } from './supabase';
import { interpreterAccuse, type AccuseSync } from './accusesSync';

export { interpreterAccuse, type AccuseSync, type DecisionAccuse } from './accusesSync';

/**
 * en_attente : enregistree sur ce poste, pas encore envoyee.
 * envoye : lot parti, accuse pas encore recu (renvoye tel quel si la reponse se perd).
 * refuse, a_arbitrer : accuse serveur, motif conserve.
 */
export type StatutFile = 'en_attente' | 'envoye' | 'refuse' | 'a_arbitrer';

export interface OfflineTransaction {
  id: string;
  clientId: string;
  timestamp: number;
  fonction: string;
  args: Record<string, unknown>;
  status: StatutFile;
  retryCount: number;
  error?: string;
  envoyeLe?: number;
  accuseLe?: number;
}

/** Copie locale de la liste blanche serveur, utilisee avant le premier chargement. */
const LISTE_BLANCHE_INITIALE = [
  'saisir_ligne_rotation',
  'saisir_pointage_fiche',
  'saisir_ligne_carburant',
  'saisir_ligne_fiche',
  'enregistrer_brouillon_fiche',
  'saisir_releve_terrain_kogon',
];

const STORAGE_KEY = 'sigtb_offline_queue_v3';
const ANCIENNE_CLE = 'sigtb_offline_queue_v2';
const CLE_LISTE = 'sigtb_sync_liste_blanche_v1';
const TAILLE_LOT = 50;

function estErreurReseau(message: string): boolean {
  return /fetch|network|failed to fetch|timeout|load failed|connexion/i.test(message);
}

function lireStockage(cle: string): unknown {
  try {
    const brut = localStorage.getItem(cle);
    return brut ? JSON.parse(brut) : null;
  } catch {
    return null;
  }
}

class OfflineManager {
  private queue: OfflineTransaction[] = [];
  private isOnline: boolean = typeof navigator === 'undefined' ? false : navigator.onLine;
  private isSyncing = false;
  private confirmeesSession = 0;
  private listeBlanche = new Set<string>(LISTE_BLANCHE_INITIALE);
  private listeners: Set<(etat: { enLigne: boolean; fileActive: boolean }) => void> = new Set();
  private syncListeners: Set<(queue: OfflineTransaction[]) => void> = new Set();

  constructor() {
    this.loadQueue();
    const liste = lireStockage(CLE_LISTE);
    if (Array.isArray(liste) && liste.every((f) => typeof f === 'string')) this.listeBlanche = new Set(liste);
    if (typeof window !== 'undefined') this.setupEventListeners();
  }

  private setupEventListeners() {
    window.addEventListener('online', () => {
      this.isOnline = true;
      this.notifier();
      void this.syncQueue();
    });
    window.addEventListener('offline', () => {
      this.isOnline = false;
      this.notifier();
    });
    window.setInterval(() => {
      if (this.aEnvoyer().length > 0 && !this.isSyncing) void this.syncQueue();
    }, 30000);
  }

  private loadQueue() {
    const lue = lireStockage(STORAGE_KEY);
    if (Array.isArray(lue)) {
      this.queue = lue.filter((t): t is OfflineTransaction =>
        !!t && typeof t.id === 'string' && typeof t.clientId === 'string' && typeof t.fonction === 'string' && !!t.args);
      return;
    }
    // Reprise de la file D-100 : rien n'y avait ete confirme par la porte.
    const ancienne = lireStockage(ANCIENNE_CLE);
    if (Array.isArray(ancienne)) {
      this.queue = ancienne
        .filter((t) => !!t && typeof t.clientId === 'string' && typeof t.fonction === 'string' && !!t.args && t.status !== 'synced')
        .map((t) => ({
          id: String(t.id), clientId: String(t.clientId), timestamp: Number(t.timestamp) || Date.now(),
          fonction: String(t.fonction), args: t.args as Record<string, unknown>,
          status: t.status === 'a_arbitrer' ? 'a_arbitrer' : 'en_attente',
          retryCount: 0, error: typeof t.error === 'string' ? t.error : undefined,
        }));
      this.saveQueue();
      try { localStorage.removeItem(ANCIENNE_CLE); } catch { /* sans effet */ }
    }
  }

  private saveQueue() {
    try {
      localStorage.setItem(STORAGE_KEY, JSON.stringify(this.queue));
    } catch {
      // Stockage plein ou indisponible : la file reste en memoire, l'indicateur la montre.
    }
    this.syncListeners.forEach((cb) => cb(this.getQueue()));
    this.notifier();
  }

  private notifier() {
    this.listeners.forEach((cb) => cb({ enLigne: this.isOnline, fileActive: this.aFileActive() }));
  }

  private aFileActive(): boolean {
    return this.queue.length > 0;
  }

  private aEnvoyer(): OfflineTransaction[] {
    return this.queue.filter((t) => t.status === 'en_attente' || t.status === 'envoye');
  }

  public estHorsLigne(): boolean {
    return !this.isOnline;
  }

  /** Recharge la liste blanche depuis le serveur (source unique, D-154). */
  public async chargerListeBlanche(): Promise<void> {
    try {
      const { data, error } = await supabase.from('sync_operations_autorisees').select('fonction').eq('actif', true);
      if (error || !Array.isArray(data)) return;
      this.listeBlanche = new Set(data.map((l: { fonction: string }) => l.fonction));
      try { localStorage.setItem(CLE_LISTE, JSON.stringify([...this.listeBlanche])); } catch { /* sans effet */ }
    } catch {
      // Hors ligne : la derniere liste connue reste en vigueur.
    }
  }

  /** Met en file un appel RPC. Refuse toute fonction hors liste blanche. */
  public fileRpc(fonction: string, args: Record<string, unknown>): OfflineTransaction {
    if (!this.listeBlanche.has(fonction)) {
      throw new Error(`Saisie hors ligne non autorisee : ${fonction}`);
    }
    const clientId = crypto.randomUUID();
    const transaction: OfflineTransaction = {
      id: clientId, clientId, timestamp: Date.now(), fonction, args, status: 'en_attente', retryCount: 0,
    };
    this.queue.push(transaction);
    this.saveQueue();
    return { ...transaction };
  }

  /** Envoie la file par lots ; une operation n'est retiree qu'apres accuse « accepte ». */
  public async syncQueue(): Promise<void> {
    if (this.isSyncing || !this.isOnline) return;
    if (this.aEnvoyer().length === 0) return;
    this.isSyncing = true;
    this.notifier();
    try {
      void this.chargerListeBlanche();
      let lot = this.aEnvoyer().slice(0, TAILLE_LOT);
      while (lot.length > 0) {
        const maintenant = Date.now();
        lot.forEach((t) => { t.status = 'envoye'; t.envoyeLe = maintenant; });
        this.saveQueue();
        const corps = lot.map((t) => ({
          client_id: t.clientId, fonction: t.fonction, args: t.args, capture_le: new Date(t.timestamp).toISOString(),
        }));
        let accuses: AccuseSync[];
        try {
          const { data, error } = await supabase.rpc('synchroniser_saisies_mobile', { p_operations: corps });
          if (error) throw new Error(error.message);
          accuses = Array.isArray(data) ? (data as AccuseSync[]) : [];
        } catch (e) {
          // Reponse perdue ou lot refuse en bloc : les operations restent
          // « envoye » et repartiront avec le meme identifiant client.
          const message = e instanceof Error ? e.message : 'Erreur inconnue';
          lot.forEach((t) => { t.retryCount++; t.error = `Accuse non recu : ${message}`; });
          this.saveQueue();
          return;
        }
        const parClient = new Map(accuses.filter((a) => a.client_id).map((a) => [a.client_id as string, a]));
        const retirees = new Set<string>();
        for (const t of lot) {
          const decision = interpreterAccuse(parClient.get(t.clientId));
          t.accuseLe = Date.now();
          if (decision.action === 'retirer') {
            retirees.add(t.id);
            this.confirmeesSession++;
          } else if (decision.action === 'garder') {
            t.status = decision.status;
            t.error = decision.motif;
          } else {
            t.status = 'en_attente';
            t.retryCount++;
            t.error = decision.motif;
          }
        }
        this.queue = this.queue.filter((t) => !retirees.has(t.id));
        this.saveQueue();
        // Seules les operations sans accuse definitif repartent, au lot suivant ou plus tard.
        const restantes = this.aEnvoyer().filter((t) => !lot.includes(t));
        lot = restantes.slice(0, TAILLE_LOT);
      }
    } finally {
      this.isSyncing = false;
      this.notifier();
    }
  }

  public getQueueStatus() {
    const n = (s: StatutFile) => this.queue.filter((t) => t.status === s).length;
    return {
      total: this.queue.length,
      enAttente: n('en_attente'),
      envoye: n('envoye'),
      refuse: n('refuse'),
      aArbitrer: n('a_arbitrer'),
      confirmeesSession: this.confirmeesSession,
      isOnline: this.isOnline,
      isSyncing: this.isSyncing,
      fileActive: this.aFileActive(),
    };
  }

  public getQueue(): OfflineTransaction[] {
    return this.queue.map((t) => ({ ...t }));
  }

  /** Retire une operation refusee ou a arbitrer, sur action explicite de la personne. */
  public retirer(id: string) {
    const t = this.queue.find((x) => x.id === id);
    if (!t || (t.status !== 'refuse' && t.status !== 'a_arbitrer')) return;
    this.queue = this.queue.filter((x) => x.id !== id);
    this.saveQueue();
  }

  public onConnectionChange(callback: (etat: { enLigne: boolean; fileActive: boolean }) => void) {
    this.listeners.add(callback);
    callback({ enLigne: this.isOnline, fileActive: this.aFileActive() });
    return () => { this.listeners.delete(callback); };
  }

  public onSyncUpdate(callback: (queue: OfflineTransaction[]) => void) {
    this.syncListeners.add(callback);
    callback(this.getQueue());
    return () => { this.syncListeners.delete(callback); };
  }
}

export const offlineManager = new OfflineManager();

export interface ResultatSaisie {
  data: unknown;
  error: { message: string; code?: string } | null;
  /** Vrai si l'operation est en file et n'est PAS encore validee. */
  file: boolean;
  clientId?: string;
}

const enFile = (fonction: string, args: Record<string, unknown>, raison: string): ResultatSaisie => {
  const t = offlineManager.fileRpc(fonction, args);
  return {
    data: null,
    error: { code: 'EN_FILE', message: `${raison} : enregistrement en attente de synchronisation (non valide). Identifiant client ${t.clientId}.` },
    file: true,
    clientId: t.clientId,
  };
};

/**
 * Saisie terrain : ecrit immediatement si le serveur est joignable, sinon
 * met en file. Dans tous les cas, aucun succes n'est simule.
 */
export async function saisirHorsLigne(
  fonction: string,
  args: Record<string, unknown>,
): Promise<ResultatSaisie> {
  if (offlineManager.estHorsLigne()) return enFile(fonction, args, 'Hors ligne');
  try {
    const resultat = await supabase.rpc(fonction, args);
    if (resultat.error && estErreurReseau(resultat.error.message)) return enFile(fonction, args, 'Serveur injoignable');
    return { data: resultat.data, error: resultat.error, file: false };
  } catch (e) {
    if (estErreurReseau(e instanceof Error ? e.message : '')) return enFile(fonction, args, 'Serveur injoignable');
    throw e;
  }
}

/** Etat public de la file, fonde sur la file reelle. */
export function etatHorsLigne() {
  const s = offlineManager.getQueueStatus();
  return { enLigne: s.isOnline, fileActive: s.fileActive, enAttente: s.enAttente + s.envoye, aArbitrer: s.aArbitrer, refuse: s.refuse };
}
