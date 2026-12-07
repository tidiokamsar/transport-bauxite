import type { TeintePuce } from '../ui/Panneau';

// HSE (D-054) : memes regles que les fonctions serveur.

export type ResultatPoint = 'conforme' | 'non_conforme' | 'sans_objet';
export interface PointControle { id: string; libelle: string; categorie: string; bloquant: boolean; ordre: number; actif: boolean; types_vehicule?: string[] | null; preuve_levee_requise?: boolean }

// D-217 : un point sans type (NULL ou liste vide) s'applique a tous les engins ; meme regle
// que point_controle_applicable cote serveur.
export const pointApplicable = (p: Pick<PointControle, 'types_vehicule'>, type: string | null | undefined) =>
  !p.types_vehicule || p.types_vehicule.length === 0 || (!!type && p.types_vehicule.includes(type));

export const libelleTypesPoint = (types: string[] | null | undefined, libelles: Record<string, string>) =>
  !types || types.length === 0 ? 'Tous les engins' : types.map((t) => libelles[t] ?? t).join(', ');
export interface Reponse { resultat: ResultatPoint | ''; observation: string }

// D-279 (HSEC 2) : vocabulaire de l'inspection pre-operationnelle sur les trois resultats du serveur.
export const RESULTATS_CONTROLE: Record<string, { texte: string; teinte: TeintePuce }> = {
  conforme: { texte: 'Apte (conforme)', teinte: 'vert' },
  reserves: { texte: 'Apte avec réserves', teinte: 'orange' },
  non_conforme: { texte: 'Immobilisé (bloqué HSE)', teinte: 'rouge' },
};

// D-279 (HSEC 1) : prise de poste du conducteur ; memes regles que enregistrer_prise_poste_hse.
export type Alcoolemie = 'realise_negatif' | 'realise_positif' | 'non_realise';
export type Stupefiants = 'realise_negatif' | 'realise_positif' | 'non_realise' | 'non_requis';
export type Aptitude = 'apte' | 'inapte' | 'en_attente';

export const ALCOOLEMIE: Record<Alcoolemie, string> = {
  realise_negatif: 'Réalisée, négative', realise_positif: 'Réalisée, positive', non_realise: 'Non réalisée',
};
export const STUPEFIANTS: Record<Stupefiants, string> = {
  realise_negatif: 'Réalisé, négatif', realise_positif: 'Réalisé, positif', non_realise: 'Non réalisé', non_requis: 'Non requis',
};
export const APTITUDES: Record<Aptitude, { texte: string; teinte: TeintePuce }> = {
  apte: { texte: 'Apte', teinte: 'vert' },
  inapte: { texte: 'Inapte', teinte: 'rouge' },
  en_attente: { texte: 'En attente de prise de poste', teinte: 'gris' },
};

export interface SaisiePrisePoste {
  alcoolemie: Alcoolemie | ''; stupefiants: Stupefiants | ''; decision: 'apte' | 'inapte' | '';
  motif_inaptitude: string; chauffeur_remplacant: string; driver_id: string;
}

// Premier motif de refus attendu du serveur, ou null : la saisie peut partir.
export const refusPrisePoste = (f: SaisiePrisePoste): string | null => {
  if (!f.driver_id) return 'Choisir le chauffeur.';
  if (!f.alcoolemie || !f.stupefiants || !f.decision) return 'Renseigner l’alcoolémie, le dépistage et la décision.';
  if (f.decision === 'apte' && f.alcoolemie !== 'realise_negatif') return 'Alcoolémie non réalisée ou positive : le chauffeur est inapte.';
  if (f.decision === 'apte' && f.stupefiants === 'realise_positif') return 'Dépistage de stupéfiants positif : le chauffeur est inapte.';
  if (f.decision === 'inapte' && f.motif_inaptitude.trim().length < 5) return 'Motif d’inaptitude de 5 caractères au moins.';
  if (f.chauffeur_remplacant && (f.decision !== 'inapte' || f.chauffeur_remplacant === f.driver_id)) return 'Remplaçant : seulement pour un chauffeur inapte, et différent de lui.';
  return null;
};

export const CATEGORIES_POINT: Record<string, string> = {
  freinage: 'Freinage', pneumatiques: 'Pneumatiques', eclairage: 'Éclairage', fluides: 'Fluides',
  securite: 'Sécurité', documents: 'Documents', cabine: 'Cabine', autre: 'Autre',
};

export const TYPES_INCIDENT: Record<string, string> = {
  accident: 'Accident', presque_accident: 'Presque-accident', blessure: 'Blessure', environnement: 'Environnement',
  materiel: 'Dégât matériel', securite: 'Sûreté / sécurité', autre: 'Autre',
};

export const GRAVITES: Record<string, { texte: string; teinte: TeintePuce }> = {
  minor: { texte: 'Mineure', teinte: 'gris' },
  moderate: { texte: 'Modérée', teinte: 'orange' },
  severe: { texte: 'Grave', teinte: 'rouge' },
  critical: { texte: 'Critique', teinte: 'rouge' },
};

export const STATUTS_INCIDENT: Record<string, { texte: string; teinte: TeintePuce }> = {
  ouvert: { texte: 'Ouvert', teinte: 'bleu' },
  en_analyse: { texte: 'En analyse', teinte: 'orange' },
  clos: { texte: 'Clos', teinte: 'vert' },
};

// Resultat attendu (le serveur le recalcule) ; null tant qu'un point manque.
export const resultatControle = (points: PointControle[], reponses: Record<string, Reponse>) => {
  const actifs = points.filter((p) => p.actif);
  if (actifs.length === 0) return null;
  let bloquant = false; let reserve = false;
  for (const p of actifs) {
    const r = reponses[p.id];
    if (!r?.resultat) return null;
    if (r.resultat === 'non_conforme') {
      if (!r.observation.trim()) return null;
      if (p.bloquant) bloquant = true; else reserve = true;
    }
  }
  return bloquant ? 'non_conforme' : reserve ? 'reserves' : 'conforme';
};

// HSE complementaire (D-068) : EPI, risques, plans de prevention, inspections.
export const TYPES_EPI: Record<string, string> = {
  casque: 'Casque', chaussures: 'Chaussures de sécurité', gilet: 'Gilet haute visibilité', gants: 'Gants', lunettes: 'Lunettes',
  protection_auditive: 'Protection auditive', masque: 'Masque', harnais: 'Harnais', combinaison: 'Combinaison', autre: 'Autre',
};
export const ETATS_RESTITUTION: Record<string, string> = { bon: 'Bon état', use: 'Usé', endommage: 'Endommagé', perdu: 'Perdu' };
export const STATUTS_DOTATION: Record<string, { texte: string; teinte: TeintePuce }> = {
  remis: { texte: 'Remis', teinte: 'bleu' }, restitue: { texte: 'Restitué', teinte: 'gris' },
  remplace: { texte: 'Renouvelé', teinte: 'vert' }, annule: { texte: 'Annulé', teinte: 'gris' },
};
export const ETATS_PLAN: Record<string, { texte: string; teinte: TeintePuce }> = {
  brouillon: { texte: 'À signer', teinte: 'orange' }, a_venir: { texte: 'Signé, à venir', teinte: 'bleu' },
  en_vigueur: { texte: 'En vigueur', teinte: 'vert' }, expire: { texte: 'Expiré', teinte: 'rouge' },
  remplace: { texte: 'Remplacé', teinte: 'gris' }, annule: { texte: 'Annulé', teinte: 'gris' },
};
export const STATUTS_INSPECTION: Record<string, { texte: string; teinte: TeintePuce }> = {
  planifiee: { texte: 'Planifiée', teinte: 'bleu' }, realisee: { texte: 'Réalisée', teinte: 'vert' }, annulee: { texte: 'Annulée', teinte: 'gris' },
};
export const GRAVITES_CONSTAT: Record<string, string> = { observation: 'Observation', mineur: 'Mineur', majeur: 'Majeur', critique: 'Critique' };

/** Echeance d'un EPI remis : atteinte (le jour meme compris) ou a venir ; null sans echeance saisie. */
export const etatEcheanceEpi = (echeance: string | null, aujourdhui: string): 'echue' | 'a_venir' | null =>
  !echeance ? null : echeance <= aujourdhui ? 'echue' : 'a_venir';

/** Criticite affichee : produit des cotations saisies (1 a 5), sans classement suppose. */
export const criticite = (gravite: number | null, probabilite: number | null) =>
  gravite == null || probabilite == null ? null : gravite * probabilite;
