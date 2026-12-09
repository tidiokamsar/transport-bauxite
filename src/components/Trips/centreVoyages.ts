// Centre de suivi du cycle de transport (R7-2) : onglets de l'ecran
// Voyages & Rotations, portes par l'adresse (?onglet=). Le voyage (trips) reste
// l'objet unique (D-088) : une rotation est ce meme voyage lu comme un cycle
// d'etapes enchaine par camion et par poste (trips.shift_sequence).
import { PHASES, type Phase } from './cycle';
import type { Voyage } from './types';

export type OngletVoyages = 'ensemble' | 'voyages' | 'rotations' | 'etapes' | 'tickets' | 'ecarts' | 'rapports';

export const ONGLETS_VOYAGES: readonly (readonly [OngletVoyages, string])[] = [
  ['ensemble', 'Vue d\'ensemble'],
  ['voyages', 'Voyages'],
  ['rotations', 'Rotations'],
  ['etapes', 'Étapes'],
  ['tickets', 'Tickets CBG'],
  ['ecarts', 'Écarts et contrôles'],
  ['rapports', 'Rapports'],
];

const estOnglet = (v: string | undefined): v is OngletVoyages => ONGLETS_VOYAGES.some(([id]) => id === v);

/** Filtres de la liste : une adresse qui en porte un ouvre la liste des voyages. */
const FILTRES_LISTE = ['statut', 'phase', 'camion', 'chauffeur', 'voyage', 'rotation'] as const;

/**
 * Onglet ouvert : celui de l'adresse s'il existe ; sinon la liste des voyages
 * quand l'adresse porte un filtre (lien d'un autre ecran, favori) ; sinon la
 * vue d'ensemble.
 */
export const ongletDepuisRequete = (requete: Record<string, string>): OngletVoyages => {
  if (estOnglet(requete.onglet)) return requete.onglet;
  return FILTRES_LISTE.some((k) => Boolean(requete[k])) ? 'voyages' : 'ensemble';
};

export const estPhase = (v: string | undefined): v is Phase => Boolean(v) && Object.prototype.hasOwnProperty.call(PHASES, v as string);

/**
 * Rotations du jour par camion, dans l'ordre des postes (work_shifts.shift_order,
 * fourni par `ordrePoste`), puis du rang (trips.shift_sequence) ; rang absent en fin.
 */
export interface GroupeRotations { camion: string | null; rotations: Voyage[] }

export const grouperParCamion = (voyages: Voyage[], ordrePoste: (id: string | null) => number): GroupeRotations[] => {
  const groupes = new Map<string, GroupeRotations>();
  for (const v of voyages) {
    const cle = v.vehicle_id ?? '';
    if (!groupes.has(cle)) groupes.set(cle, { camion: v.vehicle_id, rotations: [] });
    groupes.get(cle)!.rotations.push(v);
  }
  const rang = (v: Voyage) => (v.shift_sequence ?? Number.MAX_SAFE_INTEGER);
  for (const g of groupes.values()) {
    g.rotations.sort((a, b) => ordrePoste(a.shift_id) - ordrePoste(b.shift_id) || rang(a) - rang(b)
      || (a.etat_modifie_le ?? '').localeCompare(b.etat_modifie_le ?? '') || a.reference.localeCompare(b.reference));
  }
  return [...groupes.values()];
};
