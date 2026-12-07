import { supabase } from './supabase';
import { fusionnerImmatriculations, type Immatriculation } from './immatriculationsFusion';

// Lecture des immatriculations lisibles (regle : immatriculationsFusion.ts).

export const lireImmatriculations = async (): Promise<{ engins: Immatriculation[]; erreur: string }> => {
  const [v, a] = await Promise.all([
    supabase.from('vehicles').select('id, registration'),
    supabase.from('engins_contrats_finance').select('id, registration'),
  ]);
  return {
    engins: fusionnerImmatriculations((v.data ?? []) as Immatriculation[], (a.data ?? []) as Immatriculation[]),
    erreur: v.error && a.error ? v.error.message : '',
  };
};
