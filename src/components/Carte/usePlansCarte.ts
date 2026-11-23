import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import type { ZoneCarte } from './CoucheZones';
import { COLONNES_PLANS_CARTE, selectionnerPlans, selectionnerZones, type PlanAffichable, type PlanCarte } from './plansCarte';

// Lecture des plans de site valides et, sur demande, des zones et pistes
// en vigueur, pour la surimpression d'une carte (D-209 proposee). Lecture
// par les vues security_invoker existantes (v_plans_site, v_zones_site) :
// la RLS de l'appelant s'applique, aucune lecture n'est contournee.

export interface DonneesPlansCarte {
  plans: PlanAffichable[];
  zones: ZoneCarte[];
  /** Message explicite si une lecture a echoue ; la carte reste utilisable. */
  erreur: string;
  charge: boolean;
}

const COLONNES_ZONES = 'id, site_id, code, libelle, type, categorie, statut, en_vigueur, couleur, geometrie, alerte_entree, alerte_sortie, modifie_le';

export const usePlansCarte = (site: string | null, { actif = true, zones: avecZones = false } = {}): DonneesPlansCarte => {
  const [d, setD] = useState<DonneesPlansCarte>({ plans: [], zones: [], erreur: '', charge: false });

  useEffect(() => {
    if (!actif) return;
    let vivant = true;
    let qPlans = supabase.from('v_plans_site').select(COLONNES_PLANS_CARTE).eq('statut', 'valide').is('retire_le', null);
    if (site) qPlans = qPlans.eq('site_id', site);
    let qZones = supabase.from('v_zones_site').select(COLONNES_ZONES).eq('statut', 'en_service');
    if (site) qZones = qZones.eq('site_id', site);
    Promise.all([qPlans.order('nom'), avecZones ? qZones.order('code') : Promise.resolve({ data: [], error: null })])
      .then(([rP, rZ]) => {
        if (!vivant) return;
        const erreurs = [
          rP.error ? `Plans de site illisibles : ${rP.error.message}` : '',
          rZ.error ? `Zones et pistes illisibles : ${rZ.error.message}` : '',
        ].filter(Boolean);
        setD({
          plans: selectionnerPlans(Array.isArray(rP.data) ? (rP.data as unknown as PlanCarte[]) : [], site),
          zones: selectionnerZones(Array.isArray(rZ.data) ? (rZ.data as unknown as (ZoneCarte & { site_id: string | null; en_vigueur: boolean | null })[]) : [], site),
          erreur: erreurs.join(' '),
          charge: true,
        });
      })
      .catch((e: unknown) => {
        if (vivant) setD({ plans: [], zones: [], erreur: `Plans de site illisibles : ${e instanceof Error ? e.message : 'erreur inconnue'}`, charge: true });
      });
    return () => { vivant = false; };
  }, [site, actif, avecZones]);

  return d;
};
