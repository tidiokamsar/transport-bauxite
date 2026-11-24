import type { TeintePuce } from '../ui/Panneau';

// Rapports a produire (D-251) : libelles et synthese des etats calcules par
// rapports_a_produire. Aucune valeur n'est deduite ici.

export type EtatPlan = 'genere' | 'a_generer' | 'en_cours' | 'a_venir' | 'sans_donnees' | 'non_visible' | 'reserve';

export interface LignePlan {
  rang: number;
  famille: string;
  code: string;
  libelle: string;
  site_id: string | null;
  site: string | null;
  periode_debut: string;
  periode_fin: string;
  etat: EtatPlan;
  reference: string | null;
  document_id: string | null;
  statut_document: string | null;
  detail: string | null;
  calcule_le: string;
}

export const ETATS_PLAN: Record<EtatPlan, { texte: string; teinte: TeintePuce }> = {
  genere: { texte: 'Généré', teinte: 'vert' },
  a_generer: { texte: 'À générer', teinte: 'orange' },
  en_cours: { texte: 'Période en cours', teinte: 'bleu' },
  a_venir: { texte: 'À venir', teinte: 'gris' },
  sans_donnees: { texte: 'Sans donnée validée', teinte: 'gris' },
  non_visible: { texte: 'Non visible avec vos droits', teinte: 'gris' },
  reserve: { texte: 'Réservé aux comptes sans site', teinte: 'gris' },
};

export const FAMILLES_PLAN: Record<string, string> = {
  poste: 'Rapports de poste (figés)',
  journalier: 'Rapports journaliers (RAPPORT-JOUR)',
  mensuel: 'États mensuels de production',
  neemba: 'États contradictoires Neemba',
};

const ORDRE: EtatPlan[] = ['a_generer', 'genere', 'en_cours', 'a_venir', 'sans_donnees', 'non_visible', 'reserve'];

/** Nombre de rapports par etat, dans l'ordre d'action (a generer d'abord), etats absents omis. */
export const compterEtats = (lignes: Pick<LignePlan, 'etat'>[]) => {
  const n = new Map<string, number>();
  for (const l of lignes) n.set(l.etat, (n.get(l.etat) ?? 0) + 1);
  const connus = ORDRE.filter((e) => n.has(e)).map((etat) => ({ etat, nombre: n.get(etat) ?? 0 }));
  const autres = [...n.keys()].filter((e) => !ORDRE.includes(e as EtatPlan)).sort().map((etat) => ({ etat, nombre: n.get(etat) ?? 0 }));
  return [...connus, ...autres] as { etat: EtatPlan; nombre: number }[];
};
