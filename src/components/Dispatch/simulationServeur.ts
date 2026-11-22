// Simulation au serveur (D-165, lot 15) : types et libelles. Les resultats
// sont SIMULATED, stockes et immuables ; ils ne sont jamais melanges aux
// indicateurs reels.

import { routeAction } from '../ui/routeur';

export const routeScenario = (id: string) => routeAction('dispatch', 'simulation', id);

export const BANDEAU_SIMULATION = "SIMULATION : aucune donnée réelle n'est modifiée";

export interface Scenario {
  id: string;
  nom: string;
  description: string | null;
  site_id: string;
  date_base: string;
  shift_id: string | null;
  perimetre: 'shift' | 'journee';
  instant_base: string;
  cree_le: string;
}

export interface Hypothese {
  id: string;
  type: TypeHypothese;
  parametres: Record<string, unknown>;
  cree_le: string;
  retiree_le: string | null;
  motif_retrait: string | null;
}

export interface Totaux {
  rotations: number | null;
  rotations_permises_camions: number | null;
  capacite_chargement: number | null;
  file_rotations: number | null;
  attente_moyenne_min: number | null;
  camions_inactifs: number | null;
  camions_inactifs_equivalents: number | null;
  tonnage_t: number | null;
  tonnage_capacite_nominale_t: number | null;
  realise_voyages: number | null;
  realise_t: number | null;
  total_voyages: number | null;
  total_t: number | null;
}

export interface Projection {
  etiquette: 'SIMULATED';
  fenetre: { debut: string; fin: string; minutes: number };
  destination: { id: string | null; nom: string | null; changee: boolean };
  cycle: { mesure_min: number | null; supplement_min: number; retenu_min: number | null; source: string; rotations_mesurees: number | null; fiabilite_pct: number | null; nature: string };
  chargement: { mesure_min: number | null; evaluee: boolean; detail: string };
  camions: { id: string; immatriculation: string; capacite_t: number | null; etat_base: string; hypothetique: boolean; actif: boolean; disponible_min: number; rotations: number | null; causes: string[] }[];
  engins: { id: string; immatriculation: string; etat_base: string; actif: boolean; disponible_min: number; chargements: number | null; causes: string[] }[];
  totaux: Totaux;
  objectif: { voyages_cible: number | null; tonnes_cible: number | null; modifie: boolean; ecart_voyages: number | null; ecart_t: number | null; atteignable: boolean | null };
  hypotheses_appliquees: { id: string; type: string; effet: string }[];
  non_estimables: string[];
  entrees: { entree: string; mesuree: boolean; detail: string }[];
  confiance: { niveau: Confiance; part_mesuree_pct: number; motifs: string[]; regle: string };
  formules: Record<string, string>;
}

export interface Proposition {
  trip_id: string;
  reference: string;
  etat: string;
  origine: string;
  motif: string;
  actuel: { camion: string | null; engin: string | null };
  propose: { camion_id?: string | null; camion?: string | null; chauffeur?: string | null; engin?: string | null } | null;
  explication: string[];
  application: string;
}

export interface ResultatCalcul {
  etiquette: 'SIMULATED';
  avertissement: string;
  reference: Projection;
  scenario: Projection;
  ecarts: Record<string, number | null>;
  propositions: Proposition[];
}

export interface LigneResultat {
  id: string;
  scenario_id: string;
  numero: number;
  lance_le: string;
  rotations: number | null;
  tonnage_t: number | null;
  confiance: Confiance;
  part_mesuree_pct: number | null;
  empreinte: string;
  resultat: ResultatCalcul;
}

export type Confiance = 'elevee' | 'moyenne' | 'faible' | 'non_estimable';

export const CONFIANCE: Record<Confiance, { libelle: string; teinte: 'vert' | 'orange' | 'rouge' | 'gris' }> = {
  elevee: { libelle: 'confiance élevée', teinte: 'vert' },
  moyenne: { libelle: 'confiance moyenne', teinte: 'orange' },
  faible: { libelle: 'confiance faible', teinte: 'rouge' },
  non_estimable: { libelle: 'non estimable', teinte: 'gris' },
};

export type TypeHypothese = 'panne_camion' | 'panne_engin' | 'fermeture_route' | 'fermeture_zone' | 'saturation'
  | 'retard' | 'changement_destination' | 'ajout_ressource' | 'retrait_ressource' | 'objectif_modifie';

export type Champ = 'camion' | 'engin' | 'vehicule' | 'a_partir_de' | 'a_partir_de_facultatif' | 'jusqua' | 'detour_min' | 'route' | 'zone'
  | 'cible' | 'attente_supplementaire_min' | 'duree_min' | 'camion_facultatif' | 'destination' | 'categorie' | 'nombre' | 'capacite_t'
  | 'tonnes_cible' | 'voyages_cible';

/** Types d'hypotheses et champs saisis (les controles complets sont au serveur). */
export const TYPES_HYPOTHESE: { cle: TypeHypothese; libelle: string; champs: Champ[] }[] = [
  { cle: 'panne_camion', libelle: "Panne d'un camion", champs: ['camion', 'a_partir_de'] },
  { cle: 'panne_engin', libelle: "Panne d'une chargeuse ou pelle", champs: ['engin', 'a_partir_de'] },
  { cle: 'fermeture_route', libelle: "Fermeture d'une route", champs: ['route', 'a_partir_de', 'jusqua', 'detour_min'] },
  { cle: 'fermeture_zone', libelle: "Fermeture d'une zone ou d'un site", champs: ['zone', 'a_partir_de', 'jusqua', 'detour_min'] },
  { cle: 'saturation', libelle: 'Saturation (chargement ou destination)', champs: ['cible', 'attente_supplementaire_min'] },
  { cle: 'retard', libelle: 'Retard', champs: ['duree_min', 'camion_facultatif'] },
  { cle: 'changement_destination', libelle: 'Changement de destination', champs: ['destination'] },
  { cle: 'ajout_ressource', libelle: "Ajout d'une ressource", champs: ['vehicule', 'categorie', 'nombre', 'capacite_t', 'a_partir_de_facultatif'] },
  { cle: 'retrait_ressource', libelle: "Retrait d'une ressource", champs: ['vehicule', 'a_partir_de_facultatif'] },
  { cle: 'objectif_modifie', libelle: 'Objectif modifié', champs: ['voyages_cible', 'tonnes_cible'] },
];

export const libelleType = (t: string) => TYPES_HYPOTHESE.find((x) => x.cle === t)?.libelle ?? t;

const heure = (v: unknown) => (typeof v === 'string' && v ? new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' }) : '');

/** Resume lisible d'une hypothese normalisee par le serveur. */
export const resumeHypothese = (h: Pick<Hypothese, 'type' | 'parametres'>): string => {
  const p = h.parametres;
  const s = (k: string) => (p[k] === undefined || p[k] === null ? '' : String(p[k]));
  const periode = [s('a_partir_de') && `à partir du ${heure(p.a_partir_de)}`, s('jusqua') && `jusqu'au ${heure(p.jusqua)}`].filter(Boolean).join(' ');
  switch (h.type) {
    case 'panne_camion': case 'panne_engin': return `${s('immatriculation')} ${periode}`;
    case 'retrait_ressource': return `${s('immatriculation')} ${periode}`.trim();
    case 'ajout_ressource': return s('vehicle_id') ? `${s('immatriculation')} remis en service ${periode}`.trim()
      : `${s('nombre')} ${s('categorie')}(s)${s('capacite_t') ? ` de ${s('capacite_t')} t` : ''} ${periode}`.trim();
    case 'retard': return `${s('duree_min')} min, ${s('immatriculation') || 'tous les camions'}`;
    case 'fermeture_route': case 'fermeture_zone': return `${s('libelle')} ${periode}${s('detour_min') ? `, détour ${s('detour_min')} min` : ', sans détour saisi'}`;
    case 'saturation': return `${s('cible')} : +${s('attente_supplementaire_min')} min par rotation`;
    case 'changement_destination': return s('libelle');
    case 'objectif_modifie': return [s('voyages_cible') && `${s('voyages_cible')} voyages`, s('tonnes_cible') && `${s('tonnes_cible')} t`].filter(Boolean).join(', ');
    default: return JSON.stringify(p);
  }
};

/** Valeur affichee : « non estimable » plutot qu'un zero invente. */
export const valeur = (v: number | null | undefined, unite = ''): string =>
  v === null || v === undefined ? 'non estimable' : `${Number(v).toLocaleString('fr-FR', { maximumFractionDigits: 1 })}${unite}`;
