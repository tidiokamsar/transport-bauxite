import { supabase } from '../../lib/supabase';

/** Image privee du bucket `pieces` en adresse locale (lecture soumise a la RLS du plan). */
export const lireImagePlan = async (chemin: string): Promise<string> => {
  const { data, error } = await supabase.storage.from('pieces').download(chemin);
  if (error || !data) throw new Error(`Image du plan illisible : ${error?.message ?? 'fichier absent'}`);
  return URL.createObjectURL(data);
};
