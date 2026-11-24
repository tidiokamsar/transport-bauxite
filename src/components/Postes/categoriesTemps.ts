// Temps et arrets (D-231) : libelles des classes et imputations du catalogue
// `codes_temps`, et regroupement des lignes de `rapport_temps_poste` par
// camion, classe et imputation. Aucune valeur calculee ici n'est estimee :
// les heures viennent du serveur, le regroupement ne fait que les sommer.

export const CLASSES_TEMPS: { classe: string; libelle: string }[] = [
  { classe: 'productif', libelle: 'Productif' },
  { classe: 'attente_productive', libelle: 'Attente dans le cycle' },
  { classe: 'non_productif', libelle: 'Non productif' },
  { classe: 'retard_operationnel', libelle: 'Retard opérationnel' },
  { classe: 'attente_operationnelle', libelle: 'Attente opérationnelle' },
  { classe: 'attente_externe', libelle: 'Attente externe' },
  { classe: 'indisponible', libelle: 'Indisponible (arrêt technique)' },
  { classe: 'hors_service', libelle: 'Hors service' },
];

export const IMPUTATIONS_TEMPS: { code: string; libelle: string }[] = [
  { code: 'kogon', libelle: 'KOGON' },
  { code: 'neemba', libelle: 'Neemba' },
  { code: 'cbg', libelle: 'CBG' },
  { code: 'externe', libelle: 'Externe' },
];

export const SAISIES_TEMPS: Record<string, string> = {
  calcule: 'Calculé (étapes du voyage)',
  chauffeur: 'Chauffeur et bureau',
  bureau: 'Bureau seulement',
};

export const libelleClasse = (c: string | null): string => {
  if (c === 'non_renseigne') return 'Non renseigné';
  if (c === 'non_classe') return 'Code absent du catalogue';
  return CLASSES_TEMPS.find((x) => x.classe === c)?.libelle ?? (c ?? 'Non renseigné');
};

export const libelleImputation = (i: string | null): string => {
  if (i === null) return '-';
  if (i === 'a_definir') return 'À définir';
  return IMPUTATIONS_TEMPS.find((x) => x.code === i)?.libelle ?? i;
};

/** Ligne de `rapport_temps_poste` (D-231). */
export interface LigneTempsPoste {
  poste_debut: string; poste_fin: string; compte_jusqu_a: string;
  vehicle_id: string; immatriculation: string | null;
  code: string | null; code_libelle: string | null; classe: string; classe_libelle: string;
  imputation: string | null; heures: number; part_pct: number | null; nature: string; source: string;
  heures_poste: number; couverture_pct: number | null; arrets_ouverts: number; arrets_a_qualifier: number;
  fiabilite: string; periode: string; calcule_le: string;
}

export interface CamionTemps {
  vehicle_id: string;
  immatriculation: string;
  heures_poste: number;
  couverture_pct: number | null;
  arrets_ouverts: number;
  arrets_a_qualifier: number;
  fiabilite: string;
  lignes: LigneTempsPoste[];
}

/** Lignes regroupees par camion, dans l'ordre du serveur. */
export const parCamion = (lignes: LigneTempsPoste[]): CamionTemps[] => {
  const m = new Map<string, CamionTemps>();
  for (const l of lignes) {
    const c = m.get(l.vehicle_id) ?? {
      vehicle_id: l.vehicle_id, immatriculation: l.immatriculation ?? 'Camion', heures_poste: l.heures_poste,
      couverture_pct: l.couverture_pct, arrets_ouverts: l.arrets_ouverts, arrets_a_qualifier: l.arrets_a_qualifier,
      fiabilite: l.fiabilite, lignes: [],
    };
    c.lignes.push(l);
    m.set(l.vehicle_id, c);
  }
  return [...m.values()];
};

export interface Cumul { cle: string; libelle: string; heures: number }

const arrondi = (n: number) => Math.round(n * 100) / 100;

/** Somme des heures par cle, dans l'ordre de premiere apparition. */
const cumuler = (lignes: LigneTempsPoste[], cle: (l: LigneTempsPoste) => string, libelle: (k: string) => string): Cumul[] => {
  const m = new Map<string, number>();
  for (const l of lignes) m.set(cle(l), (m.get(cle(l)) ?? 0) + l.heures);
  return [...m.entries()].map(([k, h]) => ({ cle: k, libelle: libelle(k), heures: arrondi(h) }));
};

/** Heures par classe (le non renseigne compris). */
export const parClasse = (lignes: LigneTempsPoste[]): Cumul[] => cumuler(lignes, (l) => l.classe, libelleClasse);

/** Heures par imputation ; le temps non renseigne n'a pas d'imputation. */
export const parImputation = (lignes: LigneTempsPoste[]): Cumul[] =>
  cumuler(lignes.filter((l) => l.code !== null), (l) => l.imputation ?? 'a_definir', libelleImputation);

export const formatHeures = (h: number): string => {
  const min = Math.round(h * 60);
  return `${Math.floor(min / 60)} h ${String(min % 60).padStart(2, '0')}`;
};
