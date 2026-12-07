// Etat operationnel calcule par le serveur (D-277) : libelles, motifs,
// teintes et statut de flotte. Module leger, sans dependance, pour que les
// ecrans charges au demarrage (barre du haut, controles du Dispatch)
// n'embarquent pas tout le service cartographique.

/**
 * Etat operationnel calcule par le serveur (D-277, etat_operationnel_engin),
 * dans l'ordre de la regle : le premier etat vrai l'emporte. Distinct du
 * statut administratif de la flotte (vehicles.status, LIBELLES_STATUT_FLOTTE).
 */
export const LIBELLES_ETAT_OPERATIONNEL: Record<string, string> = {
  immobilise: 'Immobilisé',
  bloque_hse: 'Bloqué HSE',
  inconnu: 'Inconnu',
  indisponible: 'Indisponible',
  en_attente: 'En attente (arrêt)',
  en_rotation: 'En rotation',
  en_poste: 'En poste',
  sorti_base_vie: 'Sorti de la base vie',
  preaffecte: 'Préaffecté',
  disponible: 'Disponible',
};

/** Code de motif de l'etat calcule (D-277) ; null = disponible, sans motif. */
export const LIBELLES_MOTIF_ETAT: Record<string, string> = {
  immobilisation: 'Immobilisation ouverte',
  defaut_bloquant: 'Défaut bloquant ouvert du contrôle avant départ',
  pneu_critique: 'Défaut critique ouvert sur un pneu monté',
  defaut_bloquant_et_pneu_critique: 'Défaut bloquant ouvert et défaut critique sur un pneu monté',
  statut_absent: 'Statut de flotte non renseigné',
  rotations_multiples: 'Plusieurs rotations ouvertes pour cet engin',
  statut_flotte: 'Statut de flotte autre qu’actif',
  hors_flotte: 'Hors flotte (vendu)',
  arret: 'Arrêt déclaré ouvert',
  rotation: 'Rotation en cours',
  poste: 'Dans l’équipe d’un poste ouvert ou en cours',
  voyage_affecte: 'Voyage affecté, non engagé (prévu entre hier et demain)',
  sortie_base_vie_ouverte: 'Sorti de la base vie sans retour pointé',
};

/** Teinte d'affichage de l'etat calcule (Puce). */
export const TEINTES_ETAT_OPERATIONNEL: Record<string, 'vert' | 'bleu' | 'orange' | 'rouge' | 'gris' | 'violet'> = {
  immobilise: 'rouge',
  bloque_hse: 'rouge',
  inconnu: 'gris',
  indisponible: 'gris',
  en_attente: 'orange',
  sorti_base_vie: 'orange',
  en_rotation: 'violet',
  en_poste: 'bleu',
  preaffecte: 'bleu',
  disponible: 'vert',
};

/** Etat calcule d'un engin (etat_operationnel_engin, ou colonnes de v_etats_flotte). */
export interface EtatCalcule { etat: string | null; depuis: string | null; motif: string | null }

/** Etats calcules qui excluent un camion de toute recommandation d'affectation (D-277). */
export const ETATS_NON_AFFECTABLES = ['immobilise', 'bloque_hse', 'inconnu', 'indisponible'] as const;

/** Libelle d'un etat calcule ; absent = « sans données », jamais un etat suppose. */
export const libelleEtatOperationnel = (etat: string | null | undefined): string =>
  (etat ? LIBELLES_ETAT_OPERATIONNEL[etat] ?? etat : 'Sans données');

/** Libelle d'un code de motif ; null = aucun motif (etat disponible). */
export const libelleMotifEtat = (motif: string | null | undefined): string | null =>
  (motif ? LIBELLES_MOTIF_ETAT[motif] ?? motif : null);

/** Statut administratif de la flotte (vehicles.status), jamais l'etat operationnel. */
export const LIBELLES_STATUT_FLOTTE: Record<string, string> = {
  active: 'Actif',
  maintenance: 'En maintenance',
  immobilized: 'Immobilisé (statut de flotte)',
  sold: 'Vendu',
};

/** Heure « depuis » d'un etat ; NULL (rotation sans depart journalise, etat
 * disponible...) = « heure inconnue », jamais une heure supposee. */
export const formaterDepuis = (iso: string | null | undefined): string =>
  (iso ? new Date(iso).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : 'heure inconnue');
