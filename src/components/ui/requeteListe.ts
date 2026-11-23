import { supabase } from '../../lib/supabase';
import type { RequetePaginable } from './listeServeur';

// Requete de base d'une liste paginee cote serveur (T2-17) : colonnes lues
// et compte exact. Le constructeur postgrest-js offre or/eq/order/range et
// se resout en { data, error, count } ; la conversion vers l'interface
// reduite RequetePaginable est faite ici seulement, la verification
// structurelle complete des types postgrest-js depassant la profondeur
// d'instanciation de TypeScript (TS2589).

/** Meme conversion pour une requete deja filtree par le module (periode, site...). */
export const paginable = <T,>(requete: PromiseLike<unknown>): RequetePaginable<T> => requete as unknown as RequetePaginable<T>;

export const requetePaginee =<T,>(table: string, colonnes: string): RequetePaginable<T> =>
  supabase.from(table).select(colonnes, { count: 'exact' }) as unknown as RequetePaginable<T>;
