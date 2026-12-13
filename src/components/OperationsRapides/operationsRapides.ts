// Saisies rapides (lot S3, D-262 proposee ; mandat de simplification 5.3 et
// 7 ; audit, irritants 1, 3 et 9) : les operations les plus frequentes du
// terrain sur UN ecran court, depuis Mon travail ou la fiche du camion.
// Ce fichier ne fait que deduire et presenter : les ecritures passent par les
// fonctions serveur existantes (avancer_voyage, saisir_releve_compteur,
// creer_demande_atelier), qui gardent tous leurs controles (ordre des
// etapes, heure reelle jamais dans le futur ni avant la derniere etape,
// droits, sites autorises). Aucune pesee KOGON : le poids officiel vient du
// releve CBG (regle conservee). Fichier pur, teste par vitest.

import { ETATS, type Etat } from '../Trips/cycle';
import { ecrireRoute } from '../ui/routeur';

export type IdOperation = 'chargement' | 'dechargement' | 'releve-km' | 'panne' | 'plein' | 'pointage';

export interface OperationRapide {
  id: IdOperation;
  /** Ecran (route du catalogue). */
  vue: string;
  libelle: string;
  aide: string;
  /** Module dont l'ecriture est exigee ; `lecture` : lire l'un des modules suffit (le serveur decide). */
  ecriture?: string;
  lecture?: string[];
}

/** Ordre d'affichage : chaine J1 d'abord, puis le parc et les fiches. */
export const OPERATIONS_RAPIDES: OperationRapide[] = [
  { id: 'chargement', vue: 'saisie-chargement', libelle: 'Déclarer un chargement', aide: 'Arrivée, début et fin du chargement, observation et photo, sur un seul écran', ecriture: 'trips' },
  { id: 'dechargement', vue: 'saisie-dechargement', libelle: 'Déclarer un déchargement', aide: 'Départ, arrivée, déchargement et photo du ticket CBG', ecriture: 'trips' },
  { id: 'releve-km', vue: 'saisie-releve-km', libelle: 'Relevé kilométrique', aide: 'Compteur du camion au bon moment du voyage, avec la photo', ecriture: 'trips' },
  { id: 'panne', vue: 'saisie-panne', libelle: 'Signaler une panne', aide: 'Demande à l\'atelier KOGON, avec photo, même sans réseau', lecture: ['vehicles', 'maintenance'] },
  { id: 'plein', vue: 'saisie-plein', libelle: 'Enregistrer les pleins du poste', aide: 'Retrouve la fiche de distribution du jour et ouvre sa saisie', ecriture: 'fuel' },
  { id: 'pointage', vue: 'saisie-pointage', libelle: 'Pointer les heures des engins', aide: 'Retrouve la fiche de pointage du jour et ouvre sa saisie', ecriture: 'maintenance' },
];

export const operation = (id: IdOperation): OperationRapide => OPERATIONS_RAPIDES.find((o) => o.id === id) as OperationRapide;

export interface DroitsSaisie {
  peutLire: (vue: string) => boolean;
  peutEcrire: (module: string) => boolean;
  peutLireModule: (module: string) => boolean;
}

/** Operations proposees au compte : ecran lisible et droit d'ecriture (ou de lecture) du module. */
export const operationsPermises = (d: DroitsSaisie): OperationRapide[] =>
  OPERATIONS_RAPIDES.filter((o) => d.peutLire(o.vue)
    && (!o.ecriture || d.peutEcrire(o.ecriture))
    && (!o.lecture || o.lecture.some((m) => d.peutLireModule(m))));

/** Adresse d'une saisie rapide, camion (et voyage) du contexte en parametre. */
export const routeOperation = (id: IdOperation, contexte: { camion?: string | null; voyage?: string | null; moment?: string | null; fiche?: 'FKM-VOYAGE' } = {}): string => {
  const requete: Record<string, string> = {};
  if (contexte.camion) requete.camion = contexte.camion;
  if (contexte.voyage) requete.voyage = contexte.voyage;
  if (contexte.moment) requete.moment = contexte.moment;
  if (id === 'releve-km' && contexte.fiche) requete.fiche = contexte.fiche;
  return ecrireRoute({ vue: operation(id).vue, mode: 'liste', requete });
};

// ---------------------------------------------------------------- etapes du voyage

/**
 * Chemin normal d'un voyage sans pesee KOGON (D-138 : KOGON ne pese pas ;
 * LOADED vers IN_TRANSIT et UNLOADING vers DELIVERED sont des transitions
 * admises par transition_voyage_autorisee, miroir dans cycle.ts).
 */
export const CHEMIN: Etat[] = ['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED'];

export type OperationVoyage = 'chargement' | 'dechargement';

/** Etapes enregistrees par chaque ecran, dans l'ordre. */
export const ETAPES: Record<OperationVoyage, Etat[]> = {
  chargement: ['AT_LOADING', 'LOADING', 'LOADED'],
  dechargement: ['IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED'],
};

/** Etats depuis lesquels l'ecran peut enregistrer au moins une etape. */
export const ETATS_ADMIS: Record<OperationVoyage, Etat[]> = {
  chargement: ['ASSIGNED', 'AT_LOADING', 'LOADING'],
  // WEIGHED_OUT / WEIGHED_IN : voyages anterieurs a D-138 (pesee retiree) ; ils reprennent le chemin normal.
  dechargement: ['LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'WEIGHED_IN'],
};

const RANG: Partial<Record<Etat, number>> = { ...Object.fromEntries(CHEMIN.map((e, i) => [e, i])), WEIGHED_OUT: 3, WEIGHED_IN: 6 };

/**
 * Etapes restant a enregistrer depuis l'etat du voyage, ou le motif pour
 * lequel l'ecran ne peut rien enregistrer (jamais une etape sautee).
 */
export const etapesRestantes = (etat: string | null | undefined, op: OperationVoyage): { etapes: Etat[]; motif: string | null } => {
  const e = (etat ?? '') as Etat;
  if (!ETATS_ADMIS[op].includes(e)) {
    const rang = RANG[e];
    const libelle = ETATS[e]?.libelle ?? (etat || 'inconnu');
    if (e === 'DRAFT' || e === 'PLANNED') return { etapes: [], motif: `Voyage « ${libelle} » : affectez d'abord le camion et le chauffeur (Dispatch).` };
    if (rang === undefined) return { etapes: [], motif: `Voyage « ${libelle} » : aucune étape normale à enregistrer.` };
    if (op === 'chargement') return { etapes: [], motif: `Chargement déjà déclaré (voyage « ${libelle} »).` };
    if (rang < 3) return { etapes: [], motif: `Chargement pas encore déclaré (voyage « ${libelle} ») : déclarez d'abord le chargement.` };
    return { etapes: [], motif: `Déchargement déjà déclaré (voyage « ${libelle} »).` };
  }
  const depuis = RANG[e] as number;
  return { etapes: ETAPES[op].filter((x) => (RANG[x] as number) > depuis), motif: null };
};

/** Libelle d'une etape a l'ecran (verbe de l'evenement). */
export const libelleEtape = (e: Etat) => ETATS[e].action;

export interface VoyageCandidat {
  id: string;
  reference: string;
  planned_date: string;
  vehicle_id: string | null;
  etat: string | null;
  etat_modifie_le?: string | null;
}

/**
 * Voyage du camion pour l'operation : parmi les voyages du jour (et de la
 * veille, poste de nuit) que l'ecran peut faire avancer, d'abord celui deja
 * engage (le plus avance), sinon le premier prevu (date, puis reference).
 */
export const voyagesDuCamion = <T extends VoyageCandidat>(voyages: readonly T[], camion: string, op: OperationVoyage): T[] =>
  voyages
    .filter((v) => v.vehicle_id === camion && ETATS_ADMIS[op].includes((v.etat ?? '') as Etat))
    .sort((a, b) => (RANG[(b.etat ?? '') as Etat] ?? 0) - (RANG[(a.etat ?? '') as Etat] ?? 0)
      || a.planned_date.localeCompare(b.planned_date) || a.reference.localeCompare(b.reference));

/**
 * Controle des heures saisies (miroir des controles d'avancer_voyage, qui
 * reste seul juge) : chaque heure lisible, pas dans le futur (5 minutes de
 * tolerance comme le serveur), pas avant la derniere etape connue, et dans
 * l'ordre des etapes.
 */
export const erreursHeures = (heures: readonly string[], derniere: string | null, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  let avant = derniere ? Date.parse(derniere) : Number.NEGATIVE_INFINITY;
  heures.forEach((h, i) => {
    const t = Date.parse(h);
    if (!h || Number.isNaN(t)) { e.push(`Heure ${i + 1} : à indiquer.`); return; }
    if (t > maintenant + 5 * 60_000) e.push(`Heure ${i + 1} : dans le futur.`);
    // Precision a la minute du champ : une heure egale a la minute de la derniere etape est admise.
    if (t + 59_999 < avant) e.push(i === 0 && derniere ? `Heure ${i + 1} : avant la dernière étape enregistrée.` : `Heure ${i + 1} : avant l'heure précédente.`);
    avant = Math.max(avant, t);
  });
  return e;
};

/**
 * Heure envoyee au serveur : celle du champ, ramenee a la derniere etape
 * quand elle tombe dans la meme minute (le champ ne porte pas les secondes ;
 * le serveur refuse une heure anterieure a la derniere etape).
 */
export const heureEnvoyee = (local: string, derniere: string | null): string => {
  const t = new Date(local).getTime();
  const d = derniere ? Date.parse(derniere) : Number.NaN;
  return new Date(!Number.isNaN(d) && t < d ? d : t).toISOString();
};

// ---------------------------------------------------------------- releve kilometrique

export type MomentKm = 'depart_charge' | 'arrivee_depot' | 'fin_rotation' | 'autre';

export const MOMENTS_KM: { id: MomentKm; libelle: string }[] = [
  { id: 'depart_charge', libelle: 'Départ chargé' },
  { id: 'arrivee_depot', libelle: 'Arrivée au dépôt' },
  { id: 'fin_rotation', libelle: 'Fin de rotation' },
  { id: 'autre', libelle: 'Hors rotation' },
];

/**
 * Moment du releve deduit de l'etat du voyage et des releves deja saisis :
 * le premier moment manquant que l'etat permet (depart charge des que le
 * camion est charge, arrivee au depot a destination, fin de rotation une
 * fois livre). Sans voyage : releve hors rotation.
 */
export const momentProbable = (etat: string | null | undefined, dejaSaisis: readonly string[]): MomentKm => {
  const rang = RANG[(etat ?? '') as Etat];
  const livre = ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'].includes(etat ?? '');
  const possibles: MomentKm[] = [];
  if (livre || (rang !== undefined && rang >= 3)) possibles.push('depart_charge');
  if (livre || (rang !== undefined && rang >= 5)) possibles.push('arrivee_depot');
  if (livre) possibles.push('fin_rotation');
  return possibles.find((m) => !dejaSaisis.includes(m)) ?? 'autre';
};

/** Valeur du compteur lue (virgule ou point, espaces ignores) ; null si illisible ou negative. */
export const lireCompteur = (s: string): number | null => {
  const t = s.replace(/\s/g, '').replace(',', '.');
  if (!/^\d+(\.\d+)?$/.test(t)) return null;
  return Number(t);
};

/** Avertissement (jamais un blocage : le serveur controle) quand le compteur recule. */
export const reculCompteur = (valeur: number | null, precedent: number | null): string | null =>
  valeur !== null && precedent !== null && valeur < precedent
    ? `Le compteur est inférieur au dernier relevé connu (${precedent.toLocaleString('fr-FR')} km) : vérifiez la saisie.`
    : null;
