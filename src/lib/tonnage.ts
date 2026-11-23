import { supabase } from './supabase';
import { tonnageDepuisVue, type LigneTonnageVue, type TonnageVoyage } from './tonnageVue';

export { tonnageDepuisVue, type LigneTonnageVue, type TonnageVoyage };

/** Tonnages des voyages livres demandes (les voyages non livres n'ont pas de ligne). */
export const chargerTonnages = async (ids: string[]): Promise<Map<string, TonnageVoyage>> => {
  const resultat = new Map<string, TonnageVoyage>();
  const uniques = [...new Set(ids.filter(Boolean))];
  for (let i = 0; i < uniques.length; i += 200) {
    const { data, error } = await supabase
      .from('v_tonnage_voyages')
      .select('trip_id, tonnes_retenues, tonnes_provisoires, source_tonnage, statut_ligne')
      .in('trip_id', uniques.slice(i, i + 200));
    if (error) throw error;
    for (const l of (data ?? []) as LigneTonnageVue[]) resultat.set(l.trip_id, tonnageDepuisVue(l));
  }
  return resultat;
};
