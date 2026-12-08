// Chaine des tonnages d'une journee (R7-2 ; 01_CONTEXTE_METIER, cartographie R3) :
// declare (releve terrain KOGON, controle), net officiel CBG, rapproche,
// admissible (ligne de reconciliation facturable). Quatre mesures distinctes,
// jamais additionnees entre elles ; chacune porte sa couverture (voyages
// renseignes sur voyages livres). Le facture se lit sur la facture, pas ici.
// Memes sources et memes regles que les vues serveur : releve KOGON effectif le
// plus recent, ligne de la derniere passe de rapprochement d'un releve non
// annule, sinon ticket CBG effectif ; un ticket CBG ne compte qu'une fois.
import { etatLigne } from '../Fiches/peseeEnsemble';

/** Etats d'un voyage livre (meme liste que v_rotations_statut.livre). */
export const ETATS_LIVRES = ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'] as const;
export const estLivre = (etat: string | null): boolean => (ETATS_LIVRES as readonly string[]).includes(etat ?? '');

export interface ReleveDeclare { id: string; trip_id: string | null; net: number | null; brut: number | null; tare: number | null; saisi_le: string }
export interface LigneRapprochee {
  id: string; trip_id: string | null; releve_id: string; ticket: string | null; net_cbg: number | null; classes: string[]; passe_le: string | null;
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
  /** Voyages livres renseignes. */
  voyages: number;
}

export interface ChaineTonnages {
  /** Voyages livres de la selection (base de la couverture). */
  livres: number;
  declare: Mesure;
  netCbg: Mesure;
  /** Tickets CBG deja comptes pour un autre voyage : non additionnes une seconde fois. */
  ticketsEnDouble: number;
  rapproche: Mesure;
  /** null : reconciliation non lisible avec les droits du lecteur. */
  admissible: Mesure | null;
  /** Voyages livres sans rapprochement concordant. */
  nonRapproches: number;
}

const nombre = (v: number | null | undefined): number | null => (v === null || v === undefined || !Number.isFinite(Number(v)) ? null : Number(v));
const plusRecent = <T>(liste: T[], cle: (x: T) => string): T | undefined =>
  [...liste].sort((a, b) => (cle(a) < cle(b) ? 1 : cle(a) > cle(b) ? -1 : 0))[0];
const cleTicket = (t: string | null) => (t ? t.trim().toUpperCase() : null);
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
  /** Net officiel CBG : ligne du releve rapproche, sinon ticket CBG effectif. */
  net: number | null;
  origineNet: 'releve' | 'ticket' | null;
  ticket: string | null;
  /** Classes de la ligne rapprochee ; null sans ligne de releve. */
  classes: string[] | null;
  /** Toutes les classes de la ligne sont « concordant » (regle de la pesee R7-1). */
  concordant: boolean;
  /** Tonnage retenu par une ligne de reconciliation facturable. */
  retenu: number | null;
}

export const lireVoyage = (id: string, s: SourcesChaine): LectureVoyage => {
  const kg = plusRecent(s.declares.filter((r) => r.trip_id === id), (r) => `${r.saisi_le}|${r.id}`);
  const ligne = plusRecent(
    s.rapprochements.filter((l) => l.trip_id === id && !s.relevesAnnules.has(l.releve_id) && nombre(l.net_cbg) !== null),
    (l) => `${l.passe_le ?? ''}|${l.id}`,
  );
  const ticket = ligne ? undefined : plusRecent(s.tickets.filter((t) => t.trip_id === id && nombre(t.net) !== null), (t) => t.cree_le);
  const r = s.retenus.find((x) => x.trip_id === id);
  return {
    declare: kg ? netDeclare(kg) : null,
    net: ligne ? nombre(ligne.net_cbg) : ticket ? nombre(ticket.net) : null,
    origineNet: ligne ? 'releve' : ticket ? 'ticket' : null,
    ticket: ligne ? ligne.ticket : ticket ? ticket.ticket : null,
    classes: ligne ? ligne.classes : null,
    concordant: ligne !== undefined && etatLigne({ ...ligne, date_cbg: null, immatriculation_cbg: null, net_kogon: null, ecart_t: null }) === 'conforme',
    retenu: r ? nombre(r.tonnes_retenues) : null,
  };
};

/**
 * Chaine des tonnages des voyages livres `livres` (identifiants), a partir des
 * sources lues pour ces voyages. Les lignes d'autres voyages sont ignorees.
 */
export const chaineTonnages = (livres: readonly string[], s: SourcesChaine): ChaineTonnages => {
  const ids = new Set(livres);
  const declare: Mesure = { tonnes: null, voyages: 0 };
  const netCbg: Mesure = { tonnes: null, voyages: 0 };
  const rapproche: Mesure = { tonnes: null, voyages: 0 };
  const admissible: Mesure = { tonnes: null, voyages: 0 };
  const lisible = s.retenus.every((r) => r.retenu_lisible !== false);
  const ticketsVus = new Set<string>();
  let ticketsEnDouble = 0;
  let nonRapproches = 0;

  for (const id of ids) {
    const l = lireVoyage(id, s);
    if (l.declare !== null) ajouter(declare, l.declare);
    const cle = cleTicket(l.ticket);
    const enDouble = cle !== null && ticketsVus.has(cle);
    if (cle !== null) ticketsVus.add(cle);
    if (l.net !== null && enDouble) ticketsEnDouble += 1;
    if (l.net !== null && !enDouble) ajouter(netCbg, l.net);
    if (l.concordant && !enDouble && l.net !== null) ajouter(rapproche, l.net);
    else nonRapproches += 1;
    if (lisible && l.retenu !== null) ajouter(admissible, l.retenu);
  }
  return { livres: ids.size, declare, netCbg, ticketsEnDouble, rapproche, admissible: lisible ? admissible : null, nonRapproches };
};
