/**
 * Page « Saisies hors connexion » (T6-07) : libelles des etats et export pour
 * l'assistance, fonctions pures testees par vitest. Aucun etat ne dit
 * « synchronise » : une saisie acceptee par le serveur quitte la file.
 */

import type { DiagnosticFile, OfflineTransaction, StatutFile } from './fileHorsLigne';

export type EtatAffiche = 'en_attente' | 'en_cours' | 'envoyee' | 'refusee' | 'a_arbitrer' | 'abandonnee' | 'corrigee';

export const LIBELLES_ETAT: Record<EtatAffiche, string> = {
  en_attente: 'En attente d\'envoi',
  en_cours: 'En cours d\'envoi',
  envoyee: 'Envoyée, accusé du serveur attendu',
  refusee: 'Refusée par le serveur',
  a_arbitrer: 'À arbitrer',
  abandonnee: 'Abandonnée (conservée sur ce poste)',
  corrigee: 'Corrigée par une nouvelle saisie (conservée sur ce poste)',
};

/** Etat affiche : une saisie « envoye » est « en cours d'envoi » tant que l'envoi tourne. */
export function etatAffiche(statut: StatutFile, envoiEnCours: boolean): EtatAffiche {
  switch (statut) {
    case 'en_attente': return 'en_attente';
    case 'envoye': return envoiEnCours ? 'en_cours' : 'envoyee';
    case 'refuse': return 'refusee';
    case 'a_arbitrer': return 'a_arbitrer';
    case 'abandonne': return 'abandonnee';
    case 'remplacee': return 'corrigee';
  }
}

/** Ordre d'affichage : ce qui demande une action d'abord, les abandons a la fin. */
const RANG: Record<StatutFile, number> = { a_arbitrer: 0, refuse: 1, en_attente: 2, envoye: 3, remplacee: 4, abandonne: 5 };

export function trierJournal(journal: OfflineTransaction[]): OfflineTransaction[] {
  return [...journal].sort((a, b) => RANG[a.status] - RANG[b.status] || b.timestamp - a.timestamp);
}

const iso = (ms: number | undefined | null) => (typeof ms === 'number' ? new Date(ms).toISOString() : null);

/**
 * Document d'assistance : seulement les saisies du compte connecte et le
 * diagnostic du poste (le nombre de saisies d'autres comptes n'y figure pas).
 */
export function documentAssistance(
  journal: OfflineTransaction[],
  diagnostic: DiagnosticFile,
  contexte: { maintenant: number; enLigne: boolean; userAgent?: string },
) {
  const compte = diagnostic.compte;
  return {
    format: 'sigtb-saisies-hors-ligne/1',
    genere_le: new Date(contexte.maintenant).toISOString(),
    compte,
    poste: {
      en_ligne: contexte.enLigne,
      stockage: diagnostic.stockage,
      derniere_synchro: iso(diagnostic.derniereSynchro),
      dernier_contact: iso(diagnostic.dernierContact),
      navigateur: contexte.userAgent ?? null,
    },
    saisies: journal.filter((t) => compte !== null && t.compte === compte).map((t) => ({
      client_id: t.clientId,
      fonction: t.fonction,
      saisie_le: iso(t.timestamp),
      statut: t.status,
      statut_avant_abandon: t.statutAvantAbandon ?? null,
      motif_serveur: t.error ?? null,
      essais: t.retryCount,
      envoyee_le: iso(t.envoyeLe),
      accuse_le: iso(t.accuseLe),
      abandonnee_le: iso(t.abandonneLe),
      corrige_client_id: t.corrigeDe ?? null,
      remplacee_par: t.remplaceePar ?? null,
      remplacee_le: iso(t.remplaceeLe),
      statut_avant_remplacement: t.statutAvantRemplacement ?? null,
      valeurs: t.args,
    })),
  };
}

/** Nom du fichier d'export : sigtb-saisies-hors-ligne-AAAAMMJJ-HHMM.json (heure UTC). */
export const nomFichierAssistance = (maintenant: number): string =>
  `sigtb-saisies-hors-ligne-${new Date(maintenant).toISOString().slice(0, 16).replace(/[-:]/g, '').replace('T', '-')}.json`;
