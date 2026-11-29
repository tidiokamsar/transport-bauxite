import { supabase } from '../../lib/supabase';
import { LIBELLE_OBJET, choisirCorrespondance, messageIntrouvable, motifExact, type ObjetScan, type PlanScan } from './codesScan';

// Recherche d'un code lu (D-219) dans le perimetre de l'utilisateur (RLS) :
// pneus par code SIGTB, numero de serie ou numero saisi ; articles par
// item_code ou code-barres fabricant (D-241) ; engins par immatriculation exacte (D-233). Le resultat du
// serveur est verifie ligne a ligne (choisirCorrespondance) : une fiche ne
// s'ouvre que sur un code identique.

/** `engin` : immatriculation et type de l'engin trouve (D-233, preselection de la distribution). */
export type ResultatRecherche = { id: string; engin?: { registration: string; vehicle_type: string | null } } | { message: string };

interface LignePneu { id: string; code_sigtb: string | null; numero_serie: string | null; tire_number: string | null }
interface LigneArticle { id: string; item_code: string | null; code_barres_fabricant: string | null }
export interface LigneEngin { id: string; registration: string | null; vehicle_type: string | null }

const COLONNES_ENGIN = 'id, registration, vehicle_type';

const COLONNES_PNEU = 'id, code_sigtb, numero_serie, tire_number';

const variantes = (code: string) => [...new Set([code.trim(), code.trim().toUpperCase()])];

const rechercherPneu = async (code: string): Promise<ResultatRecherche> => {
  const valeurs = variantes(code);
  const reponses = await Promise.all(['code_sigtb', 'numero_serie', 'tire_number']
    .flatMap((champ) => valeurs.map((v) => supabase.from('tires').select(COLONNES_PNEU).eq(champ, v).limit(5))));
  const erreur = reponses.find((r) => r.error)?.error;
  if (erreur) return { message: `Recherche impossible : ${erreur.message}` };
  const lignes = reponses.flatMap((r) => (r.data ?? []) as LignePneu[]);
  const p = choisirCorrespondance(lignes, code, ['code_sigtb', 'numero_serie', 'tire_number']);
  return p ? { id: p.id } : { message: messageIntrouvable('pneu', code.trim()) };
};

// D-241 : un article se trouve aussi par le code-barres de son fabricant, quand il est renseigne.
const rechercherArticle = async (code: string): Promise<ResultatRecherche> => {
  const reponses = await Promise.all(['item_code', 'code_barres_fabricant'].flatMap((champ) => variantes(code)
    .map((v) => supabase.from('stock_items').select('id, item_code, code_barres_fabricant').eq(champ, v).limit(5))));
  const erreur = reponses.find((r) => r.error)?.error;
  if (erreur) return { message: `Recherche impossible : ${erreur.message}` };
  const a = choisirCorrespondance(reponses.flatMap((r) => (r.data ?? []) as LigneArticle[]), code, ['item_code', 'code_barres_fabricant']);
  return a ? { id: a.id } : { message: messageIntrouvable('article', code.trim()) };
};

const rechercherEngin = async (code: string): Promise<ResultatRecherche> => {
  const r = await supabase.from('vehicles').select(COLONNES_ENGIN).ilike('registration', motifExact(code)).limit(5);
  if (r.error) return { message: `Recherche impossible : ${r.error.message}` };
  const e = choisirCorrespondance((r.data ?? []) as LigneEngin[], code, ['registration']);
  return e ? { id: e.id, engin: { registration: e.registration ?? '', vehicle_type: e.vehicle_type } } : { message: messageIntrouvable('engin', code.trim()) };
};

const TABLE: Record<ObjetScan, string> = { pneu: 'tires', article: 'stock_items', engin: 'vehicles' };

/** Fiche d'une adresse scannee : verifie qu'elle existe dans le perimetre avant de l'ouvrir. */
const verifierFiche = async (objet: ObjetScan, id: string): Promise<ResultatRecherche> => {
  const r = await supabase.from(TABLE[objet]).select(objet === 'engin' ? COLONNES_ENGIN : 'id').eq('id', id).limit(1);
  if (r.error) return { message: `Recherche impossible : ${r.error.message}` };
  const trouve = ((r.data ?? []) as unknown as LigneEngin[]).find((l) => l.id === id);
  if (!trouve) return { message: `Aucun ${LIBELLE_OBJET[objet]} pour cette étiquette dans vos sites autorisés.` };
  return objet === 'engin' ? { id, engin: { registration: trouve.registration ?? '', vehicle_type: trouve.vehicle_type } } : { id };
};

/** Execute le plan : identifiant de la fiche a ouvrir, ou message a afficher. */
export const executerPlan = async (plan: PlanScan): Promise<ResultatRecherche & { objet?: ObjetScan }> => {
  if (plan.action === 'message') return { message: plan.message };
  const r = plan.action === 'ouvrir'
    ? await verifierFiche(plan.objet, plan.id)
    : plan.objet === 'pneu' ? await rechercherPneu(plan.code) : plan.objet === 'engin' ? await rechercherEngin(plan.code) : await rechercherArticle(plan.code);
  return { ...r, objet: plan.objet };
};
