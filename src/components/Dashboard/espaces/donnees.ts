import { useEffect, useState } from 'react';
import { supabase } from '../../../lib/supabase';

// Donnees communes des espaces de la tour de controle (D-286) : filtres
// partages, lecture a etat explicite (undefined = en cours, null = echec).

export interface FiltresEspace { debut: string; fin: string; site: string; engin: string; relu: string | null }

/** undefined = lecture en cours ; null = echec ; sinon les lignes. */
export type Lecture<T> = { lignes: T[] | null | undefined; erreur: string; heure: Date | null };

export const useLecture = <T,>(lire: () => PromiseLike<{ data: unknown; error: { message: string } | null }>, cles: unknown[]): Lecture<T> => {
  const [etat, setEtat] = useState<Lecture<T>>({ lignes: undefined, erreur: '', heure: null });
  useEffect(() => {
    let actif = true;
    setEtat((e) => ({ ...e, lignes: undefined }));
    Promise.resolve(lire()).then(({ data, error }) => {
      if (!actif) return;
      setEtat({ lignes: error ? null : ((data ?? []) as T[]), erreur: error?.message ?? '', heure: new Date() });
    });
    return () => { actif = false; };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, cles);
  return etat;
};

/** Voyages et tonnage par voyage, source unique D-192 (v_tonnage_voyages). */
export interface TonnageVoyage {
  trip_id: string; jour: string; etat: string; departure_site_id: string | null; arrival_site_id: string | null;
  vehicle_id: string | null; shift_id: string | null; tonnes_retenues: number | null; tonnes_provisoires: number | null; source_tonnage: string;
}
export const lireTonnageVoyages = (f: FiltresEspace) => {
  let q = supabase.from('v_tonnage_voyages')
    .select('trip_id, jour, etat, departure_site_id, arrival_site_id, vehicle_id, shift_id, tonnes_retenues, tonnes_provisoires, source_tonnage')
    .gte('jour', f.debut).lte('jour', f.fin).limit(20000);
  if (f.site) q = q.or(`departure_site_id.eq.${f.site},arrival_site_id.eq.${f.site}`);
  if (f.engin) q = q.eq('vehicle_id', f.engin);
  return q;
};

export const ETATS_LIVRES = new Set(['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED']);

export const nombre = (n: number | null | undefined, d = 0) =>
  n === null || n === undefined || Number.isNaN(n) ? '—' : n.toLocaleString('fr-FR', { minimumFractionDigits: d, maximumFractionDigits: d });

