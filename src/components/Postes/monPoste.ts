// « Mon poste » du chef de poste (lot M7, D-240) : regles pures de l'ecran
// (choix du poste, consignes structurees, objectif), sans React ni client
// Supabase. Testees par vitest.

import { posteExploitable } from './postes';

export const VUE_MON_POSTE = 'mon-poste-chef';
export const FONCTION_CLOTURE = 'cloturer_poste_consignes';

/** Consignes de sortie structurees (postes.consignes_sortie_detail, D-240). */
export interface ConsignesDetail {
  points_attention: string | null;
  camions_indisponibles: { vehicle_id: string; immatriculation: string }[];
  consignes_securite: string | null;
  remarque: string | null;
  poste_source?: string;
  cloture_le?: string;
}

export interface SaisieCloture {
  points_attention: string;
  camions_indisponibles: string[];
  consignes_securite: string;
  remarque: string;
  rapport: string;
  motif: string;
}

export const CLOTURE_VIDE: SaisieCloture = {
  points_attention: '', camions_indisponibles: [], consignes_securite: '', remarque: '', rapport: '', motif: '',
};

export const CHAMP_MAX = 2000;

/** Miroir des controles de cloturer_poste_consignes (le serveur reste juge). */
export const erreursCloture = (s: SaisieCloture, voyagesNonTermines: number): Record<string, string> => {
  const e: Record<string, string> = {};
  const vide = !s.points_attention.trim() && !s.consignes_securite.trim() && !s.remarque.trim() && s.camions_indisponibles.length === 0;
  if (vide) e.consignes = 'Renseigner au moins un champ de consigne (même « rien à signaler »).';
  for (const k of ['points_attention', 'consignes_securite', 'remarque'] as const) {
    if (s[k].trim().length > CHAMP_MAX) e[k] = `${CHAMP_MAX} caractères au plus.`;
  }
  if (voyagesNonTermines > 0 && !s.motif.trim()) {
    e.motif = `${voyagesNonTermines} voyage(s) non terminé(s) : motif de clôture obligatoire.`;
  }
  return e;
};

const texte = (v: string) => v.trim() || null;

/** Arguments de cloturer_poste_consignes ; version du poste pour le controle de concurrence. */
export const argsCloture = (posteId: string, s: SaisieCloture, version: number | null): Record<string, unknown> => ({
  p_poste_id: posteId,
  p_points_attention: texte(s.points_attention),
  p_camions_indisponibles: Array.from(new Set(s.camions_indisponibles)),
  p_consignes_securite: texte(s.consignes_securite),
  p_remarque: texte(s.remarque),
  p_rapport: texte(s.rapport),
  p_motif: texte(s.motif),
  p_version: version,
});

/** Lecture defensive du jsonb ; null si absent ou mal forme. */
export const lireConsignesDetail = (x: unknown): ConsignesDetail | null => {
  if (!x || typeof x !== 'object' || Array.isArray(x)) return null;
  const o = x as Record<string, unknown>;
  const s = (k: string) => (typeof o[k] === 'string' && (o[k] as string).trim() ? (o[k] as string) : null);
  const camions = Array.isArray(o.camions_indisponibles)
    ? (o.camions_indisponibles as unknown[]).filter((c): c is { vehicle_id: string; immatriculation: string } =>
      !!c && typeof c === 'object' && typeof (c as { vehicle_id?: unknown }).vehicle_id === 'string')
    : [];
  return {
    points_attention: s('points_attention'), camions_indisponibles: camions, consignes_securite: s('consignes_securite'), remarque: s('remarque'),
    poste_source: s('poste_source') ?? undefined, cloture_le: s('cloture_le') ?? undefined,
  };
};

export interface PosteResume { id: string; statut: string; responsable_id: string | null; date_poste: string; ouvert_le: string }

/**
 * Poste affiche : celui demande (?poste=) s'il est lisible, sinon le poste
 * ouvert ou en cours dont l'utilisateur est responsable, sinon aucun (choix).
 */
export const choisirPoste = <P extends PosteResume>(postes: P[], demande: string | null | undefined, utilisateur: string | undefined): P | null => {
  if (demande) return postes.find((p) => p.id === demande) ?? null;
  const miens = postes.filter((p) => posteExploitable(p.statut) && p.responsable_id === utilisateur)
    .sort((a, b) => b.ouvert_le.localeCompare(a.ouvert_le));
  return miens[0] ?? null;
};

export interface Objectif { tonnes_cible: number | null; voyages_cible: number | null; tonnes_livrees: number | null; voyages_livres: number | null }

/** Objectif et realise : jamais de valeur inventee (absence = « sans données »). */
export const lignesObjectif = (objectifs: Objectif[]): { libelle: string; valeur: string }[] => {
  if (objectifs.length === 0) return [{ libelle: 'Objectif du poste', valeur: 'sans données (aucun objectif défini pour ce shift)' }];
  const somme = (k: keyof Objectif) => {
    const v = objectifs.map((o) => o[k]).filter((x): x is number => typeof x === 'number');
    return v.length === 0 ? null : v.reduce((a, b) => a + Number(b), 0);
  };
  const fmt = (n: number | null, u: string) => (n === null ? 'sans données' : `${n.toLocaleString('fr-FR')} ${u}`);
  return [
    { libelle: 'Tonnes : objectif', valeur: fmt(somme('tonnes_cible'), 't') },
    { libelle: 'Tonnes : livré (provisoire D-223)', valeur: fmt(somme('tonnes_livrees'), 't') },
    { libelle: 'Voyages : objectif', valeur: fmt(somme('voyages_cible'), 'voyage(s)') },
    { libelle: 'Voyages : livrés', valeur: fmt(somme('voyages_livres'), 'voyage(s)') },
  ];
};

/** Etats termines (miroir de voyages_non_termines_poste : tout autre etat exige un motif de cloture). */
export const ETATS_TERMINES = ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED'];
export const voyageNonTermine = (etat: string) => !ETATS_TERMINES.includes(etat);
/** Rotation en cours : engagee (arrivee au chargement et au-dela), pas encore livree. */
export const voyageEnCours = (etat: string) => voyageNonTermine(etat) && !['DRAFT', 'PLANNED', 'ASSIGNED'].includes(etat);
