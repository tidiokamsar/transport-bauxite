/**
 * File de saisie hors ligne SIGTB (D-100, porte unique D-154, T6-04) :
 * raccordement du coeur `FileHorsLigne` au navigateur et a Supabase.
 *
 * - Stockage : IndexedDB (`sigtb-hors-ligne`), repli `localStorage` si
 *   IndexedDB est indisponible ; reprise transparente des files
 *   `localStorage` anterieures (v3 et v2) au premier chargement.
 * - Envoi : lots de 50 a `synchroniser_saisies_mobile`, seule porte des
 *   saisies hors ligne. Declencheurs : retour du reseau, toutes les 30 s
 *   s'il reste des operations, retour du focus, bouton « Envoyer
 *   maintenant », connexion d'un compte.
 * - Verrou entre onglets (`navigator.locks`) : un seul onglet envoie ; les
 *   autres relisent le stockage sur message `BroadcastChannel`.
 * - Compte (TD-13) : suivi par `onAuthStateChange` ; la file d'un compte
 *   deconnecte reste sur le poste, invisible, jusqu'a sa reconnexion.
 */

import { supabase } from './supabase';
import { FileHorsLigne } from './fileHorsLigne';
import { copiesLecture } from './copiesLecture';
import { PLATEFORME_PWA, VERSION_PWA, refusDepuisControle, refusDepuisErreur, signalerRefusVersion } from './versionApplication';
import type { AccuseSync } from './accusesSync';
import {
  magasinLocalStorage, magasinMemoire, ouvrirMagasinIndexedDb, reprendreFileLocalStorage, type MagasinFile,
} from './stockageHorsLigne';

export { interpreterAccuse, type AccuseSync, type DecisionAccuse } from './accusesSync';
export {
  ABANDON_PERMIS, CORRECTION_PERMISE, LISTE_BLANCHE_INITIALE, peutCorriger, type OfflineTransaction, type StatutFile, type DiagnosticFile,
  type ResultatAbandon, type ResultatCorrection,
} from './fileHorsLigne';

const CANAL = 'sigtb-file-hors-ligne';
const navigateur = typeof window !== 'undefined';

function estErreurReseau(message: string): boolean {
  return /fetch|network|failed to fetch|timeout|load failed|connexion/i.test(message);
}

async function ouvrirMagasin(): Promise<MagasinFile> {
  let magasin: MagasinFile;
  try {
    if (typeof indexedDB === 'undefined') throw new Error('IndexedDB absent');
    magasin = await ouvrirMagasinIndexedDb();
  } catch {
    try {
      magasin = magasinLocalStorage(localStorage);
    } catch {
      magasin = magasinMemoire();
    }
  }
  try {
    // Les elements repris sans compte sont rattaches au premier compte connecte.
    await reprendreFileLocalStorage(localStorage, magasin, null);
  } catch {
    // Reprise impossible : les cles localStorage restent intactes, nouvel essai au prochain chargement.
  }
  // Evite l'eviction de la file par le navigateur sur les postes installes.
  void navigator.storage?.persist?.().catch(() => false);
  return magasin;
}

const canal: BroadcastChannel | null = navigateur && typeof BroadcastChannel !== 'undefined' ? new BroadcastChannel(CANAL) : null;

export const offlineManager = new FileHorsLigne({
  magasin: navigateur ? ouvrirMagasin() : Promise.resolve(magasinMemoire()),
  envoyerLot: async (operations) => {
    const { data, error } = await supabase.rpc('synchroniser_saisies_mobile', { p_operations: operations });
    if (error) {
      // Version refusee (D-210) : rien n'est traite, les saisies restent en file ; ecran bloquant.
      const refus = refusDepuisErreur(error.message, error.hint);
      if (refus) signalerRefusVersion(refus);
      throw new Error(error.message);
    }
    return Array.isArray(data) ? (data as AccuseSync[]) : [];
  },
  chargerListe: async () => {
    // Fonctions ouvertes aux comptes seulement : celles de l'appareil Android (D-221) sont refusees par la porte des comptes.
    const { data, error } = await supabase.from('sync_operations_autorisees').select('fonction')
      .eq('actif', true).contains('emetteurs', ['compte']);
    if (error || !Array.isArray(data)) return null;
    return data.map((l: { fonction: string }) => l.fonction);
  },
  verrou: async (fn) => {
    const locks = typeof navigator !== 'undefined' ? navigator.locks : undefined;
    if (!locks) { await fn(); return true; }
    let obtenu = false;
    await locks.request(CANAL, { ifAvailable: true }, async (verrou) => {
      if (!verrou) return;
      obtenu = true;
      await fn();
    });
    return obtenu;
  },
  diffuser: () => canal?.postMessage('modifiee'),
}, typeof navigator === 'undefined' ? false : navigator.onLine);

if (navigateur) {
  canal?.addEventListener('message', () => { void offlineManager.recharger(); });
  window.addEventListener('online', () => offlineManager.definirEnLigne(true));
  window.addEventListener('offline', () => offlineManager.definirEnLigne(false));
  window.addEventListener('focus', () => { void offlineManager.syncQueue(); });
  window.setInterval(() => {
    if (offlineManager.getQueueStatus().enAttente + offlineManager.getQueueStatus().envoye > 0) void offlineManager.syncQueue();
  }, 30000);
  supabase.auth.onAuthStateChange((_evenement, session) => {
    void offlineManager.definirCompte(session?.user?.id ?? null);
    // Copies de lecture (T6-05) : effacees a la deconnexion et a l'expiration de session.
    if (!session) void copiesLecture.effacerTout();
  });
}

export interface ResultatSaisie {
  data: unknown;
  error: { message: string; code?: string } | null;
  /** Vrai si l'operation est en file et n'est PAS encore validee. */
  file: boolean;
  clientId?: string;
}

const enFile = async (fonction: string, args: Record<string, unknown>, raison: string): Promise<ResultatSaisie> => {
  let t;
  try {
    t = await offlineManager.fileRpc(fonction, args);
  } catch (e) {
    // Rien n'est enregistre : la personne le voit et garde sa saisie a l'ecran.
    const detail = e instanceof Error ? e.message : 'stockage local indisponible';
    return { data: null, error: { code: 'NON_ENREGISTRE', message: `${raison} et saisie NON enregistree sur ce poste : ${detail}` }, file: false };
  }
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
    offlineManager.marquerContact();
    return { data: resultat.data, error: resultat.error, file: false };
  } catch (e) {
    if (estErreurReseau(e instanceof Error ? e.message : '')) return enFile(fonction, args, 'Serveur injoignable');
    throw e;
  }
}

/** Etat public de la file du compte connecte, fonde sur la file reelle. */
export function etatHorsLigne() {
  const s = offlineManager.getQueueStatus();
  return { enLigne: s.isOnline, fileActive: s.fileActive, enAttente: s.enAttente + s.envoye, aArbitrer: s.aArbitrer, refuse: s.refuse };
}

/**
 * Controle de la version de la PWA contre la version minimale du serveur
 * (D-210). Publie le refus (ecran bloquant) ou le leve si la version est
 * acceptee ; sans reponse du serveur, rien ne change.
 */
export async function controlerVersionApplication(): Promise<void> {
  const { data, error } = await supabase.rpc('verifier_version_application', { p_plateforme: PLATEFORME_PWA, p_version: VERSION_PWA });
  if (error) return;
  offlineManager.marquerContact();
  signalerRefusVersion(refusDepuisControle(data));
}
