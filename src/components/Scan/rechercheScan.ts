import { supabase } from '../../lib/supabase';
import { choisirCorrespondance, messageIntrouvable, type ObjetScan, type PlanScan } from './codesScan';

// Recherche d'un code lu (D-219) dans le perimetre de l'utilisateur (RLS) :
// pneus par code SIGTB, numero de serie ou numero saisi ; articles par
// item_code. Le resultat du serveur est verifie ligne a ligne
// (choisirCorrespondance) : une fiche ne s'ouvre que sur un code identique.

export type ResultatRecherche = { id: string } | { message: string };

interface LignePneu { id: string; code_sigtb: string | null; numero_serie: string | null; tire_number: string | null }
interface LigneArticle { id: string; item_code: string | null }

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

const rechercherArticle = async (code: string): Promise<ResultatRecherche> => {
  const reponses = await Promise.all(variantes(code).map((v) => supabase.from('stock_items').select('id, item_code').eq('item_code', v).limit(5)));
  const erreur = reponses.find((r) => r.error)?.error;
  if (erreur) return { message: `Recherche impossible : ${erreur.message}` };
  const a = choisirCorrespondance(reponses.flatMap((r) => (r.data ?? []) as LigneArticle[]), code, ['item_code']);
  return a ? { id: a.id } : { message: messageIntrouvable('article', code.trim()) };
};

/** Fiche d'une adresse scannee : verifie qu'elle existe dans le perimetre avant de l'ouvrir. */
const verifierFiche = async (objet: ObjetScan, id: string): Promise<ResultatRecherche> => {
  const r = objet === 'pneu'
    ? await supabase.from('tires').select('id').eq('id', id).limit(1)
    : await supabase.from('stock_items').select('id').eq('id', id).limit(1);
  if (r.error) return { message: `Recherche impossible : ${r.error.message}` };
  const trouve = ((r.data ?? []) as { id: string }[]).some((l) => l.id === id);
  return trouve ? { id } : { message: `Aucun ${objet === 'pneu' ? 'pneu' : 'article'} pour cette étiquette dans votre périmètre.` };
};

/** Execute le plan : identifiant de la fiche a ouvrir, ou message a afficher. */
export const executerPlan = async (plan: PlanScan): Promise<ResultatRecherche & { objet?: ObjetScan }> => {
  if (plan.action === 'message') return { message: plan.message };
  const r = plan.action === 'ouvrir'
    ? await verifierFiche(plan.objet, plan.id)
    : plan.objet === 'pneu' ? await rechercherPneu(plan.code) : await rechercherArticle(plan.code);
  return { ...r, objet: plan.objet };
};
