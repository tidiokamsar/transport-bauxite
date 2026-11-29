// Compteurs reels de Mon travail (lot M5, D-230 ; lot S1, D-260 proposee) :
// nombre exact de lignes d'une table ou vue existante, lu avec les droits du
// compte (RLS et perimetre de site appliques par le serveur), et lien direct
// sur le premier objet concerne. Une lecture refusee rend « indisponible »
// avec son motif, jamais un nombre.
import { supabase } from '../../lib/supabase';
import { debutDuJour, jourLocal, type DefCompteur, type DefPremier, type Filtre } from './espaces';

export type Compte = { n: number | null; erreur?: string };

/**
 * Interface reduite du constructeur postgrest-js (meme approche que
 * requeteListe.ts : la verification structurelle complete de ses types
 * depasse la profondeur d'instanciation de TypeScript).
 */
interface Filtrable extends PromiseLike<{ data: unknown; error: { message: string } | null; count: number | null }> {
  eq: (col: string, val: unknown) => Filtrable;
  in: (col: string, val: readonly unknown[]) => Filtrable;
  is: (col: string, val: null) => Filtrable;
  gte: (col: string, val: string) => Filtrable;
  gt: (col: string, val: number) => Filtrable;
  order: (col: string) => Filtrable;
  limit: (n: number) => Filtrable;
}

/** Applique les filtres d'un compteur ou d'une lecture ; site courant si la definition le prevoit. */
const filtrer = (q: Filtrable, filtres: Filtre[], site: string | null, colonneSite?: string): Filtrable => {
  let r = q;
  for (const f of filtres) {
    if (f.op === 'eq') r = r.eq(f.col, f.val);
    else if (f.op === 'in') r = r.in(f.col, f.val);
    else if (f.op === 'aujourdhui') r = r.eq(f.col, jourLocal());
    else if (f.op === 'est_nul') r = r.is(f.col, null);
    else if (f.op === 'depuis_aujourdhui') r = r.gte(f.col, debutDuJour());
    else r = r.gt(f.col, f.val);
  }
  return site && colonneSite ? r.eq(colonneSite, site) : r;
};

export const compter = async (c: DefCompteur, site: string | null = null): Promise<Compte> => {
  const requete = supabase.from(c.table).select('id', { count: 'exact', head: true }) as unknown as Filtrable;
  const { count, error } = await filtrer(requete, c.filtres, site, c.colonneSite);
  return error ? { n: null, erreur: error.message } : { n: count ?? 0 };
};

/** Adresse du premier objet concerne ; null sans ligne ou si la lecture echoue (la tuile garde son adresse). */
export const lirePremier = async (p: DefPremier, site: string | null): Promise<string | null> => {
  const requete = supabase.from(p.table).select(p.colonnes) as unknown as Filtrable;
  const { data, error } = await filtrer(requete, p.filtres, site, p.colonneSite).order(p.ordre).limit(1);
  const ligne = !error && Array.isArray(data) ? (data[0] as Record<string, unknown> | undefined) : undefined;
  return ligne ? p.lien(ligne) : null;
};
