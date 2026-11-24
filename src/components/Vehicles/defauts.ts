// Defauts du controle avant depart et releves de passation (D-232) : regles
// cote navigateur alignees sur la migration 20261231100000_defauts_releve
// (le serveur reste seul juge ; ces controles evitent un aller-retour inutile).

export interface DefautVehicule {
  id: string; vehicle_id: string; libelle: string; bloquant: boolean; observation: string; source: string;
  constate_le: string; nb_constats: number; dernier_constat_le: string; derniere_observation: string;
  statut: 'ouvert' | 'leve'; leve_le: string | null; motif_levee: string | null; piece_levee_id: string | null;
  immobilisation_id: string | null; ordre_travail_id: string | null;
}

export interface ReleveCamion {
  id: string; vehicle_id: string; driver_id: string; capture_le: string; recu_le: string;
  compteur_valeur: number; compteur_unite: 'km' | 'heure'; niveau_carburant: string | null;
  defauts_constates: string[]; defauts_deja_leves: string[]; remarque: string | null;
  incoherences: { code: string; valeur_precedente?: number }[];
}

export const COLONNES_DEFAUT = 'id, vehicle_id, libelle, bloquant, observation, source, constate_le, nb_constats, dernier_constat_le, '
  + 'derniere_observation, statut, leve_le, motif_levee, piece_levee_id, immobilisation_id, ordre_travail_id';
export const COLONNES_RELEVE = 'id, vehicle_id, driver_id, capture_le, recu_le, compteur_valeur, compteur_unite, niveau_carburant, '
  + 'defauts_constates, defauts_deja_leves, remarque, incoherences';

/** Longueur minimale du motif de levee, comme lever_defaut_vehicule. */
export const MOTIF_LEVEE_MIN = 5;
export const motifLeveeValide = (motif: string) => motif.trim().length >= MOTIF_LEVEE_MIN;

/** Niveaux de carburant estimes par le chauffeur (terrain_niveaux_carburant). */
export const NIVEAUX_CARBURANT: Record<string, string> = {
  reserve: 'Réserve', quart: '1/4', moitie: '1/2', trois_quarts: '3/4', plein: 'Plein',
};

/** Niveau declaratif, jamais converti en litres. */
export const libelleNiveau = (code: string | null) =>
  code ? `${NIVEAUX_CARBURANT[code] ?? code} (estimé par le chauffeur)` : 'Non déclaré';

export const libelleCompteur = (valeur: number, unite: string) =>
  `${Number(valeur).toLocaleString('fr-FR')} ${unite === 'heure' ? 'h' : 'km'} (déclaré)`;

const INCOHERENCES: Record<string, string> = {
  compteur_inferieur_a_la_releve_precedente: 'Compteur inférieur à la relève précédente',
  service_sur_un_autre_camion: 'Service ouvert sur un autre camion',
};
export const libelleIncoherence = (i: { code: string; valeur_precedente?: number }) =>
  `${INCOHERENCES[i.code] ?? i.code}${i.valeur_precedente !== undefined ? ` (${Number(i.valeur_precedente).toLocaleString('fr-FR')})` : ''}`;

/** Rattachement manuel : au moins une cible et un motif. */
export const rattachementValide = (immobilisation: string, ordre: string, motif: string) =>
  (immobilisation !== '' || ordre !== '') && motif.trim() !== '';
