// Chaine des tonnages d'une journee (R7-2 ; 01_CONTEXTE_METIER, cartographie R3) :
// declare (releve terrain KOGON, controle), net officiel CBG (ligne du releve
// officiel CBG seulement, D-081), rapproche, admissible (ligne de
// reconciliation facturable). Mesures distinctes, jamais additionnees entre
// elles ; chacune porte sa couverture (voyages renseignes sur voyages de la
// chaine). Le facture se lit sur la facture, pas ici.
// Memes regles que etat_mensuel_production_donnees (20261201170000) : releve
// KOGON le plus recent (saisi_le decroissant, puis plus petit identifiant),
// ligne de la derniere passe de rapprochement d'un releve CBG non annule
// (passe_le decroissant, puis plus petit identifiant). Le ticket saisi par
// l'agent KOGON (tickets_pesee_cbg) n'est pas la pesee officielle : sans ligne
// du releve CBG, il reste une valeur provisoire, affichee a part.
import { etatLigne } from '../Fiches/peseeEnsemble';

/** Etats d'un voyage de la chaine (meme liste que v_rotations_statut.livre). */
export const ETATS_LIVRES = ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'] as const;
export const estLivre = (etat: string | null): boolean => (ETATS_LIVRES as readonly string[]).includes(etat ?? '');

export interface ReleveDeclare { id: string; trip_id: string | null; net: number | null; brut: number | null; tare: number | null; saisi_le: string }
export interface LigneRapprochee {
  id: string; trip_id: string | null; releve_id: string; ligne_id: string | null; ticket: string | null; net_cbg: number | null; classes: string[]; passe_le: string | null;
}
export interface TicketEffectif { trip_id: string | null; ticket: string | null; net: number | null; cree_le: string }
export interface LigneRetenue { trip_id: string; tonnes_retenues: number | null; retenu_lisible: boolean | null }

export interface SourcesChaine {
  declares: ReleveDeclare[];
  rapprochements: LigneRapprochee[];
  /** Releves CBG annules : leurs lignes sont ignorees. */
  relevesAnnules: ReadonlySet<string>;
  tickets: TicketEffectif[];
  retenus: LigneRetenue[];
}

export interface Mesure {
  /** Somme en tonnes ; null si aucun voyage n'est renseigne. */
  tonnes: number | null;
  /** Voyages renseignes. */
  voyages: number;
}

export interface ChaineTonnages {
  /** Voyages de la chaine (livres, acceptes, clotures ou en litige) : base de la couverture. */
  livres: number;
  declare: Mesure;
  /** Net du releve officiel CBG rapproche. */
  netCbg: Mesure;
  /** Voyages sans ligne du releve CBG mais avec un ticket saisi par KOGON : provisoire, jamais ajoute au net officiel. */
  ticketSaisi: Mesure;
  /** Voyages dont le numero de ticket figure sur plusieurs voyages : aucun n'est compte. */
  ticketsEnDouble: number;
  rapproche: Mesure;
  /** null : reconciliation non lisible avec les droits du lecteur. */
  admissible: Mesure | null;
  /** Voyages sans rapprochement concordant. */
  nonRapproches: number;
}

const nombre = (v: number | null | undefined): number | null => (v === null || v === undefined || !Number.isFinite(Number(v)) ? null : Number(v));
/** Premier element selon : date decroissante, puis identifiant croissant (ORDER BY date DESC, id). */
const premier = <T extends { id: string }>(liste: T[], date: (x: T) => string): T | undefined =>
  [...liste].sort((a, b) => (date(a) < date(b) ? 1 : date(a) > date(b) ? -1 : a.id < b.id ? -1 : a.id > b.id ? 1 : 0))[0];
const cleTicket = (t: string | null) => (t && t.trim() ? t.trim().toUpperCase() : null);
const ajouter = (m: Mesure, v: number) => { m.tonnes = (m.tonnes ?? 0) + v; m.voyages += 1; };

/** Net declare d'un releve KOGON : net saisi, sinon brut moins tare ; null si incalculable. */
export const netDeclare = (r: ReleveDeclare): number | null => {
  const net = nombre(r.net);
  if (net !== null) return net;
  const brut = nombre(r.brut); const tare = nombre(r.tare);
  return brut !== null && tare !== null ? brut - tare : null;
};

/** Lecture d'un voyage dans les sources de la chaine. */
export interface LectureVoyage {
  /** Net declare par le releve KOGON effectif le plus recent. */
  declare: number | null;
  /** Net officiel CBG : ligne du releve CBG rapproche ; null sans ligne. */
  net: number | null;
  /** Ticket de la ligne du releve CBG, sinon ticket saisi par KOGON. */
  ticket: string | null;
  /** Ticket saisi par l'agent KOGON, lu seulement quand aucune ligne du releve CBG n'est rapprochee. */
  ticketSaisi: { ticket: string | null; net: number | null } | null;
  /** Classes de la ligne rapprochee ; null sans ligne de releve. */
  classes: string[] | null;
  /** Toutes les classes de la ligne sont « concordant » (regle de la pesee R7-1). */
  concordant: boolean;
  /** Tonnage retenu par une ligne de reconciliation facturable. */
  retenu: number | null;
}

export const lireVoyage = (id: string, s: SourcesChaine): LectureVoyage => {
  const kg = premier(s.declares.filter((r) => r.trip_id === id), (r) => r.saisi_le);
  const ligne = premier(
    s.rapprochements.filter((l) => l.trip_id === id && l.ligne_id !== null && !s.relevesAnnules.has(l.releve_id)),
    (l) => l.passe_le ?? '',
  );
  const tk = ligne ? undefined : s.tickets.find((t) => t.trip_id === id);
  const r = s.retenus.find((x) => x.trip_id === id);
  return {
    declare: kg ? netDeclare(kg) : null,
    net: ligne ? nombre(ligne.net_cbg) : null,
    ticket: ligne ? ligne.ticket : tk ? tk.ticket : null,
    ticketSaisi: tk ? { ticket: tk.ticket, net: nombre(tk.net) } : null,
    classes: ligne ? ligne.classes : null,
    concordant: ligne !== undefined && etatLigne({ ...ligne, date_cbg: null, immatriculation_cbg: null, net_kogon: null, ecart_t: null }) === 'conforme',
    retenu: r ? nombre(r.tonnes_retenues) : null,
  };
};

/**
 * Chaine des tonnages des voyages `livres` (identifiants), a partir des
 * sources lues pour ces voyages. Les lignes d'autres voyages sont ignorees.
 * Un numero de ticket present sur plusieurs voyages n'est compte pour aucun
 * d'eux (anomalie ticket_double de la reconciliation) : pas d'attribution
 * arbitraire a l'un des voyages.
 */
export const chaineTonnages = (livres: readonly string[], s: SourcesChaine): ChaineTonnages => {
  const ids = [...new Set(livres)];
  const lectures = new Map(ids.map((id) => [id, lireVoyage(id, s)]));
  const occurrences = new Map<string, number>();
  for (const l of lectures.values()) {
    const cle = cleTicket(l.ticket);
    if (cle !== null) occurrences.set(cle, (occurrences.get(cle) ?? 0) + 1);
  }
  const declare: Mesure = { tonnes: null, voyages: 0 };
  const netCbg: Mesure = { tonnes: null, voyages: 0 };
  const ticketSaisi: Mesure = { tonnes: null, voyages: 0 };
  const rapproche: Mesure = { tonnes: null, voyages: 0 };
  const admissible: Mesure = { tonnes: null, voyages: 0 };
  const lisible = s.retenus.every((r) => r.retenu_lisible !== false);
  let ticketsEnDouble = 0;
  let nonRapproches = 0;

  for (const l of lectures.values()) {
    if (l.declare !== null) ajouter(declare, l.declare);
    const cle = cleTicket(l.ticket);
    const enDouble = cle !== null && (occurrences.get(cle) ?? 0) > 1;
    if (enDouble) ticketsEnDouble += 1;
    else if (l.net !== null) ajouter(netCbg, l.net);
    else if (l.ticketSaisi?.net != null) ajouter(ticketSaisi, l.ticketSaisi.net);
    if (l.concordant && !enDouble && l.net !== null) ajouter(rapproche, l.net);
    else nonRapproches += 1;
    if (lisible && l.retenu !== null) ajouter(admissible, l.retenu);
  }
  return { livres: ids.length, declare, netCbg, ticketSaisi, ticketsEnDouble, rapproche, admissible: lisible ? admissible : null, nonRapproches };
};
