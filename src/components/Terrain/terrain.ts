// Saisies terrain sur telephone (lot M8, D-241) : carburant, magasin par
// scan, pneus. Logique pure (sans React ni client Supabase), testee par
// vitest : controles avant envoi (memes regles que le serveur, qui reste
// seul juge), arguments des fonctions de la liste blanche hors ligne et
// recherche d'un code lu dans la copie de lecture du poste quand le reseau
// manque. Chaque geste porte une cle client creee une fois par l'ecran
// (`p_cle_client`) : un renvoi, en ligne ou par la file, ne double jamais
// l'ecriture.

import { lotsPourMouvement, type SuiviArticle } from '../Stock/stock';
import type { PlanScan } from '../Scan/codesScan';

/** Fonctions de la liste blanche (migration 20270110100000). */
export const FONCTION_TERRAIN = {
  reception: 'receptionner_livraison_cbg_terrain',
  inventaire: 'saisir_inventaire_carburant_terrain',
  transfert: 'transferer_carburant_terrain',
  mouvement: 'mouvement_stock_terrain',
  montage: 'monter_pneu',
  demontage: 'demonter_pneu',
  permutation: 'permuter_pneu_terrain',
} as const;

export const METHODES_MESURE = [
  { valeur: 'jauge', libelle: 'Jauge' }, { valeur: 'pige', libelle: 'Pige' },
  { valeur: 'compteur', libelle: 'Compteur' }, { valeur: 'autre', libelle: 'Autre' },
] as const;

/** Nombre saisi (virgule ou point decimal), null si vide ou illisible. */
export const nombreSaisi = (texte: string): number | null => {
  const t = texte.trim().replace(/\s/g, '').replace(',', '.');
  if (!t || !/^-?\d+(\.\d+)?$/.test(t)) return null;
  return Number(t);
};

/** Entier strictement positif saisi, null sinon. */
export const entierPositif = (texte: string): number | null => {
  const n = nombreSaisi(texte);
  return n !== null && Number.isInteger(n) && n > 0 ? n : null;
};

/** Date et heure locales (champ datetime-local) en ISO ; null si vide, illisible ou dans le futur (tolerance 5 min, comme le serveur). */
export const dateSaisie = (texte: string, maintenant = Date.now()): string | null => {
  if (!texte) return null;
  const d = new Date(texte);
  if (Number.isNaN(d.getTime()) || d.getTime() > maintenant + 5 * 60_000) return null;
  return d.toISOString();
};

/** Valeur d'un champ datetime-local pour maintenant (heure locale du poste). */
export const maintenantLocal = (d = new Date()) => {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};

// ---------------------------------------------------------------- carburant

export interface SaisieReception { livraison: string; cuve: string; quand: string; mesure: string; accepte: string; methode: string; motif: string }

/** Erreurs de la reception d'une livraison CBG (regles de receptionner_livraison_cbg). */
export const erreursReception = (f: SaisieReception, volumeDocument: number | null, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  const mesure = nombreSaisi(f.mesure);
  const accepte = nombreSaisi(f.accepte);
  if (!f.livraison) e.push('Livraison CBG requise.');
  if (!f.cuve) e.push('Cuve de réception requise.');
  if (!dateSaisie(f.quand, maintenant)) e.push('Date de réception requise, pas dans le futur.');
  if (mesure === null || mesure <= 0) e.push('Volume mesuré positif requis.');
  if (accepte === null || accepte <= 0) e.push('Volume accepté positif requis.');
  if (mesure !== null && accepte !== null && accepte > mesure) e.push('Le volume accepté ne dépasse pas le volume mesuré.');
  if (!METHODES_MESURE.some((m) => m.valeur === f.methode)) e.push('Méthode de mesure requise.');
  if (volumeDocument !== null && mesure !== null && accepte !== null && (mesure !== volumeDocument || accepte !== volumeDocument) && !f.motif.trim()) {
    e.push(`Écart avec le volume du bon CBG (${volumeDocument} L) : motif requis.`);
  }
  return e;
};

export const argsReception = (cle: string, f: SaisieReception, maintenant = Date.now()) => ({
  p_cle_client: cle, p_livraison_id: f.livraison, p_stockage_id: f.cuve, p_date: dateSaisie(f.quand, maintenant),
  p_volume_mesure: nombreSaisi(f.mesure), p_volume_accepte: nombreSaisi(f.accepte), p_methode: f.methode,
  p_motif_ecart: f.motif.trim() || null,
});

export interface SaisieInventaire { cuve: string; quand: string; mesure: string; methode: string; note: string }

export const erreursInventaire = (f: SaisieInventaire, capacite: number | null, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  const mesure = nombreSaisi(f.mesure);
  if (!f.cuve) e.push('Cuve requise.');
  if (!dateSaisie(f.quand, maintenant)) e.push('Date de mesure requise, pas dans le futur.');
  if (mesure === null || mesure < 0) e.push('Volume mesuré requis (0 ou plus).');
  else if (capacite !== null && mesure > capacite) e.push(`Volume mesuré au plus égal à la capacité de la cuve (${capacite} L).`);
  if (!METHODES_MESURE.some((m) => m.valeur === f.methode)) e.push('Méthode de mesure requise.');
  return e;
};

export const argsInventaire = (cle: string, f: SaisieInventaire, maintenant = Date.now()) => ({
  p_cle_client: cle, p_stockage_id: f.cuve, p_date: dateSaisie(f.quand, maintenant), p_volume_mesure: nombreSaisi(f.mesure),
  p_methode: f.methode, p_note: f.note.trim() || null,
});

export interface SaisieTransfert { source: string; destination: string; litres: string; quand: string; reference: string; note: string }

export const erreursTransfert = (f: SaisieTransfert, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  const litres = nombreSaisi(f.litres);
  if (!f.source || !f.destination) e.push('Cuves source et destination requises.');
  else if (f.source === f.destination) e.push('Source et destination identiques.');
  if (litres === null || litres <= 0) e.push('Quantité positive requise (litres).');
  if (!dateSaisie(f.quand, maintenant)) e.push('Date du transfert requise, pas dans le futur.');
  return e;
};

export const argsTransfert = (cle: string, f: SaisieTransfert, maintenant = Date.now()) => ({
  p_cle_client: cle, p_source_id: f.source, p_destination_id: f.destination, p_litres: nombreSaisi(f.litres),
  p_date: dateSaisie(f.quand, maintenant), p_reference: f.reference.trim() || null, p_note: f.note.trim() || null,
});

// ---------------------------------------------------------------- magasin

export type SensMouvement = 'exit' | 'entry';

export interface SaisieMouvement {
  sens: SensMouvement; article: string; depot: string; quantite: string; motif: string; quand: string;
  engin: string; ordre: string; reference: string; prix: string; lots: string;
}

export const erreursMouvement = (f: SaisieMouvement, suivi: SuiviArticle | null, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  const q = entierPositif(f.quantite);
  if (!f.article) e.push('Article requis : scannez son étiquette ou son code-barres.');
  if (!f.depot) e.push(f.sens === 'exit' ? 'Dépôt de sortie requis.' : 'Dépôt de réception requis.');
  if (q === null) e.push('Quantité entière positive requise.');
  if (!f.motif.trim()) e.push('Motif requis.');
  if (!dateSaisie(f.quand, maintenant)) e.push('Date requise, pas dans le futur.');
  if (f.sens === 'exit' && !f.engin && !f.ordre) e.push('Sortie : engin ou ordre de travail destinataire requis.');
  if (f.sens === 'entry' && f.prix.trim() && entierPositif(f.prix) === null) e.push('Prix unitaire : entier positif en GNF, ou vide.');
  if (suivi && suivi !== 'aucun' && lotsPourMouvement(suivi, f.lots, q) === null) {
    e.push(suivi === 'serie' ? 'Un numéro de série par unité (autant que la quantité).' : 'Lots « CODE QUANTITE », total égal à la quantité.');
  }
  return e;
};

export const argsMouvement = (cle: string, f: SaisieMouvement, suivi: SuiviArticle | null, maintenant = Date.now()) => {
  const q = entierPositif(f.quantite);
  const lots = suivi && suivi !== 'aucun' ? lotsPourMouvement(suivi, f.lots, q) : null;
  return {
    p_cle_client: cle, p_article: f.article, p_type: f.sens, p_quantite: q, p_motif: f.motif.trim(),
    p_depot_source: f.sens === 'exit' ? f.depot : null, p_depot_destination: f.sens === 'entry' ? f.depot : null,
    p_date: dateSaisie(f.quand, maintenant), p_vehicle_id: f.sens === 'exit' ? f.engin || null : null,
    p_ordre_maintenance: f.sens === 'exit' ? f.ordre || null : null, p_reference: f.reference.trim() || null,
    p_prix_unitaire: f.sens === 'entry' && f.prix.trim() ? entierPositif(f.prix) : null,
    p_lots: lots && lots.length ? lots : null,
  };
};

// ---------------------------------------------------------------- pneus

export type GestePneu = 'montage' | 'demontage' | 'permutation';

export interface SaisiePneu { geste: GestePneu; pneu: string; engin: string; position: string; quand: string; km: string; profondeur: string; motif: string; etat: string; site: string }

/** Gestes possibles selon l'etat du pneu (monte : demontage, permutation ; en stock : montage). */
export const gestesPossibles = (statut: string | null): GestePneu[] =>
  statut === 'active' ? ['demontage', 'permutation'] : statut === 'stored' ? ['montage'] : [];

export const LIBELLE_GESTE: Record<GestePneu, string> = { montage: 'Monter', demontage: 'Démonter', permutation: 'Permuter' };

export const erreursPneu = (f: SaisiePneu, maintenant = Date.now()): string[] => {
  const e: string[] = [];
  if (!f.pneu) e.push('Pneu requis : scannez son étiquette.');
  if (!dateSaisie(f.quand, maintenant)) e.push('Date requise, pas dans le futur.');
  if (f.km.trim() && (nombreSaisi(f.km) === null || (nombreSaisi(f.km) ?? 0) < 0)) e.push('Compteur : nombre positif, ou vide.');
  if (f.profondeur.trim() && (nombreSaisi(f.profondeur) === null || (nombreSaisi(f.profondeur) ?? 0) < 0)) e.push('Profondeur : nombre positif en mm, ou vide.');
  if (f.geste === 'montage') {
    if (!f.engin) e.push('Engin requis : scannez le QR du camion.');
    if (!f.position.trim()) e.push('Position requise.');
  }
  if (f.geste === 'permutation' && !f.position.trim()) e.push('Nouvelle position requise.');
  if (f.geste === 'demontage') {
    if (!f.motif.trim()) e.push('Motif du démontage requis.');
    if (f.etat !== 'stored' && f.etat !== 'damaged') e.push('État au démontage requis.');
    if (!f.site) e.push('Site de stockage du pneu requis.');
  }
  return e;
};

export const argsPneu = (cle: string, f: SaisiePneu, maintenant = Date.now()) => {
  const quand = dateSaisie(f.quand, maintenant);
  const km = f.km.trim() ? nombreSaisi(f.km) : null;
  const prof = f.profondeur.trim() ? nombreSaisi(f.profondeur) : null;
  if (f.geste === 'montage') {
    return { p_tire: f.pneu, p_vehicle: f.engin, p_position: f.position.trim(), p_date: quand, p_km: km, p_profondeur_mm: prof, p_cle_client: cle };
  }
  if (f.geste === 'demontage') {
    return { p_tire: f.pneu, p_motif: f.motif.trim(), p_etat: f.etat, p_site: f.site, p_date: quand, p_km: km, p_profondeur_mm: prof, p_cle_client: cle };
  }
  return { p_cle_client: cle, p_tire: f.pneu, p_position: f.position.trim(), p_date: quand, p_km: km, p_motif: f.motif.trim() || null };
};

export const fonctionGeste = (g: GestePneu) =>
  g === 'montage' ? FONCTION_TERRAIN.montage : g === 'demontage' ? FONCTION_TERRAIN.demontage : FONCTION_TERRAIN.permutation;

// ---------------------------------------------------------------- scan hors connexion

/** Code lu cherche dans une copie de lecture : meme correspondance exacte que le serveur (casse et espaces de bord ignores). */
export const chercherDansCopie = <T extends { id: string }>(plan: PlanScan, lignes: readonly T[] | null, champs: readonly (keyof T)[]): T | null => {
  if (!lignes || plan.action === 'message') return null;
  if (plan.action === 'ouvrir') return lignes.find((l) => l.id.toLowerCase() === plan.id.toLowerCase()) ?? null;
  const c = plan.code.trim().toUpperCase();
  if (!c) return null;
  for (const champ of champs) {
    const t = lignes.find((l) => { const v = l[champ]; return typeof v === 'string' && v.trim().toUpperCase() === c; });
    if (t) return t;
  }
  return null;
};

/** Message d'une saisie mise en file : jamais presentee comme enregistree. */
export const MESSAGE_EN_FILE = 'Saisie gardée sur ce téléphone, en attente de synchronisation : elle n\'est pas encore enregistrée par le serveur.';
