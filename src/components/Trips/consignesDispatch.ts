// Consignes du dispatch au chauffeur (D-215). Lecture : v_consignes_chauffeur
// (perimetre du lecteur : voyage ou site du poste) ; ecriture par
// envoyer_consigne_chauffeur et annuler_consigne_chauffeur seulement. La
// tablette du camion accuse la lecture ; ici, libelles et etat lu / non lu tels
// que le serveur les donne, sans valeur calculee presentee comme mesuree.

export interface ConsigneChauffeur {
  id: string;
  groupe_id: string;
  cible: 'voyage' | 'poste' | 'camion';
  vehicle_id: string;
  immatriculation: string | null;
  trip_id: string | null;
  trip_reference: string | null;
  poste_id: string | null;
  site_nom: string | null;
  categorie: string;
  texte: string;
  emise_par_nom: string | null;
  emise_le: string;
  expire_le: string;
  expiree: boolean;
  annulee_le: string | null;
  annulee_par_nom: string | null;
  motif_annulation: string | null;
  lu_le: string | null;
  lu_recu_le: string | null;
  lu_par_chauffeur_nom: string | null;
}

export const VUE_CONSIGNES = 'v_consignes_chauffeur';
export const COLONNES_CONSIGNES = 'id, groupe_id, cible, vehicle_id, immatriculation, trip_id, trip_reference, poste_id, site_nom, '
  + 'categorie, texte, emise_par_nom, emise_le, expire_le, expiree, annulee_le, annulee_par_nom, motif_annulation, '
  + 'lu_le, lu_recu_le, lu_par_chauffeur_nom';

/** Categories admises par le serveur (consignes_categories), dans l'ordre du formulaire. */
export const CATEGORIES_CONSIGNE: { code: string; libelle: string }[] = [
  { code: 'information', libelle: 'Information' },
  { code: 'itineraire', libelle: 'Itinéraire' },
  { code: 'chargement', libelle: 'Chargement' },
  { code: 'dechargement', libelle: 'Déchargement' },
  { code: 'attente', libelle: 'Attente' },
  { code: 'securite', libelle: 'Sécurité' },
  { code: 'autre', libelle: 'Autre' },
];

/** Durees de validite proposees (le serveur admet 1 a 72 heures). */
export const DUREES_HEURES = [2, 6, 12, 24, 72];
export const DUREE_DEFAUT_HEURES = 12;

export const libelleCategorie = (c: string): string => CATEGORIES_CONSIGNE.find((x) => x.code === c)?.libelle ?? c;

/** Texte accepte par le serveur : 3 a 500 caracteres utiles. */
export const texteConsigneValide = (t: string): boolean => {
  const n = t.trim().length;
  return n >= 3 && n <= 500;
};

/** Motif d'annulation accepte par le serveur : 5 a 500 caracteres. */
export const motifAnnulationValide = (m: string): boolean => {
  const n = m.trim().length;
  return n >= 5 && n <= 500;
};

export type EtatConsigne = 'lue' | 'non_lue' | 'expiree' | 'annulee';

/** Etat affiche : annulee et lue priment ; une consigne non lue et expiree n'est plus attendue. */
export const etatConsigne = (c: Pick<ConsigneChauffeur, 'annulee_le' | 'lu_le' | 'expiree'>): EtatConsigne => {
  if (c.annulee_le) return 'annulee';
  if (c.lu_le) return 'lue';
  if (c.expiree) return 'expiree';
  return 'non_lue';
};

export const LIBELLES_ETAT: Record<EtatConsigne, string> = {
  lue: 'Lue',
  non_lue: 'Non lue',
  expiree: 'Expirée sans lecture',
  annulee: 'Annulée',
};

/** Destinataire lisible. */
export const destinataire = (c: Pick<ConsigneChauffeur, 'cible' | 'immatriculation' | 'trip_reference'>): string => {
  const camion = `camion ${c.immatriculation ?? '—'}`;
  if (c.cible === 'voyage') return `${camion} (voyage ${c.trip_reference ?? '—'})`;
  if (c.cible === 'poste') return `${camion} (tout le poste)`;
  return camion;
};
