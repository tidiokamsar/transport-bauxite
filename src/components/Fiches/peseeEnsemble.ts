// Vue d'ensemble de la pesee CBG (R7-1) : calculs purs sur les lignes de la
// derniere passe de rapprochement de chaque releve (v_rapprochements_pesee_courants).
// Le ticket CBG fait foi (D-192) : le tonnage officiel ne lit que le net CBG,
// une seule fois par ticket, hors releves annules ; la saisie KOGON n'est qu'un
// controle. Aucune valeur supposee : une ligne sans net CBG n'entre pas au total.

import { CLASSES } from './pesee';

export interface LignePesee {
  id: string;
  ticket: string | null;
  date_cbg: string | null;
  immatriculation_cbg: string | null;
  releve_id: string;
  trip_id: string | null;
  net_cbg: number | null;
  net_kogon: number | null;
  ecart_t: number | null;
  classes: string[];
}

export type EtatPesee = 'conforme' | 'a_traiter' | 'fiche_seule';

/** Conforme : toutes les classes sont « concordant » ; fiche KOGON sans ligne CBG a part ; le reste est a traiter. */
export const etatLigne = (l: LignePesee): EtatPesee => {
  if (l.classes.length > 0 && l.classes.every((c) => c === 'concordant')) return 'conforme';
  if (l.classes.includes('fiche_sans_ticket')) return 'fiche_seule';
  return 'a_traiter';
};

/** Libelle de la premiere classe non concordante, sinon « Concordant ». */
export const libelleEtat = (l: LignePesee): string => {
  const cle = l.classes.find((c) => c !== 'concordant') ?? (l.classes.length ? 'concordant' : null);
  return cle ? CLASSES[cle]?.libelle ?? cle : 'Non classée';
};

const cleTicket = (t: string | null) => (t ? t.trim().toUpperCase() : null);

export interface IndicateursPesee {
  /** Tickets CBG distincts lus sur les releves non annules. */
  tickets: number;
  /** Somme des nets CBG, un ticket compte une fois ; null si aucun net. */
  tonnage: number | null;
  /** Lignes conformes (classes toutes concordantes). */
  conformes: number;
  /** Lignes a traiter (ecart, doublon, ticket sans fiche, rotation non retrouvee, etc.). */
  aTraiter: number;
}

/**
 * Indicateurs de la selection. `annules` : releves annules, exclus de tout.
 * Un ticket present deux fois (meme releve ou deux releves) n'est compte qu'une
 * fois, avec le premier net lu dans l'ordre des lignes recues.
 */
export const indicateursPesee = (lignes: LignePesee[], annules: ReadonlySet<string> = new Set()): IndicateursPesee => {
  const vues = new Set<string>();
  let tickets = 0;
  let tonnage: number | null = null;
  let conformes = 0;
  let aTraiter = 0;
  for (const l of lignes) {
    if (annules.has(l.releve_id)) continue;
    const etat = etatLigne(l);
    if (etat === 'conforme') conformes++;
    else if (etat === 'a_traiter') aTraiter++;
    const cle = cleTicket(l.ticket);
    if (etat === 'fiche_seule') continue;
    if (cle) {
      if (vues.has(cle)) continue;
      vues.add(cle);
      tickets++;
    }
    if (l.net_cbg !== null && l.net_cbg !== undefined) tonnage = (tonnage ?? 0) + Number(l.net_cbg);
  }
  return { tickets, tonnage, conformes, aTraiter };
};

/** Premier et dernier jour du mois de `jour` (AAAA-MM-JJ), en date locale. */
export const moisDe = (jour: Date): { du: string; au: string } => {
  const iso = (d: Date) => `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
  return { du: iso(new Date(jour.getFullYear(), jour.getMonth(), 1)), au: iso(new Date(jour.getFullYear(), jour.getMonth() + 1, 0)) };
};

/** Jour suivant d'une date AAAA-MM-JJ (borne exclusive d'une periode sur un horodatage). */
export const lendemain = (jour: string): string => {
  const d = new Date(`${jour}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + 1);
  return d.toISOString().slice(0, 10);
};
