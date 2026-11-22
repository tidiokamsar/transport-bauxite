import { supabase } from '../../lib/supabase';
import { routeSaisieFiche } from '../Fiches/socle/socle';
import { routeAction } from '../ui/routeur';
import { VUE_IMMOBILISATIONS } from './immobilisations';

// Adresses et lecture de la fiche de remise en service FRET (D-143).

/** Page d'impression d'une FRET depuis une immobilisation. */
export const routeImpressionRemise = (immobilisationId: string) => routeAction(VUE_IMMOBILISATIONS, immobilisationId, 'remise-service');
/** Page « Saisir une fiche » de la Maintenance (immobilisations). */
export const routeSaisieRemise = (numero?: string) => routeSaisieFiche(VUE_IMMOBILISATIONS, numero);

export interface RemiseService {
  fiche_id: string; numero: string; etat: string; vehicle_id: string; immobilisation_id: string; date_fiche: string; valide_le: string | null;
  fin_travaux: string | null; decision: string | null; reserves: string | null; application: string | null;
}

export const lireRemises = async (colonne: 'vehicle_id' | 'immobilisation_id', valeur: string) => {
  const { data, error } = await supabase.from('v_remises_service')
    .select('fiche_id, numero, etat, vehicle_id, immobilisation_id, date_fiche, valide_le, fin_travaux, decision, reserves, application')
    .eq(colonne, valeur).order('date_fiche', { ascending: false }).limit(50);
  return { lignes: error ? null : ((data ?? []) as RemiseService[]), erreur: error ? `Remises en service indisponibles : ${error.message}` : '' };
};

