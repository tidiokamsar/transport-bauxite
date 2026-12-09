import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import type { LigneRapprochee, LigneRetenue, ReleveDeclare, SourcesChaine, TicketEffectif } from './chaineTonnages';

// Lecture des sources de la chaine des tonnages (R7-2) pour des voyages
// donnes : vues serveur a security_invoker, donc droits et perimetre du lecteur.

const LOT = 200;

export const parLots = async <T,>(ids: string[], lire: (lot: string[]) => PromiseLike<{ data: unknown; error: { message: string } | null }>): Promise<T[]> => {
  const resultat: T[] = [];
  for (let i = 0; i < ids.length; i += LOT) {
    const { data, error } = await lire(ids.slice(i, i + LOT));
    if (error) throw new Error(error.message);
    resultat.push(...((data ?? []) as T[]));
  }
  return resultat;
};

export const chargerSourcesChaine = async (ids: string[]): Promise<SourcesChaine> => {
  const [declares, rapprochements, tickets, retenus] = await Promise.all([
    parLots<ReleveDeclare>(ids, (l) => supabase.from('v_releves_terrain_kogon_effectifs').select('id, trip_id, net, brut, tare, saisi_le').in('trip_id', l)),
    parLots<LigneRapprochee>(ids, (l) => supabase.from('v_rapprochements_pesee_courants').select('id, trip_id, releve_id, ligne_id, ticket, net_cbg, classes, passe_le').in('trip_id', l)),
    parLots<TicketEffectif>(ids, (l) => supabase.from('v_tickets_pesee_cbg_effectifs').select('trip_id, ticket, net, cree_le').in('trip_id', l)),
    parLots<LigneRetenue>(ids, (l) => supabase.from('v_tonnage_voyages').select('trip_id, tonnes_retenues, retenu_lisible').in('trip_id', l)),
  ]);
  const releves = [...new Set(rapprochements.map((r) => r.releve_id))];
  const statuts = await parLots<{ id: string; statut: string | null }>(releves, (l) => supabase.from('releves_cbg').select('id, statut').in('id', l));
  return { declares, rapprochements, relevesAnnules: new Set(statuts.filter((r) => r.statut === 'annule').map((r) => r.id)), tickets, retenus };
};

export interface EtatSources { sources: SourcesChaine | null; erreur: string; heure: Date | null }

/**
 * Sources des voyages demandes ; relues quand la liste change et a chaque
 * relecture des voyages (`relu` : heure de la derniere lecture reussie).
 */
export const useSourcesChaine = (ids: string[], relu: Date | null = null): EtatSources => {
  const cle = [...ids].sort().join(',');
  const [etat, setEtat] = useState<EtatSources>({ sources: null, erreur: '', heure: null });
  const tic = relu ? relu.getTime() : 0;
  useEffect(() => {
    let actif = true;
    void chargerSourcesChaine(cle ? cle.split(',') : [])
      .then((sources) => { if (actif) setEtat({ sources, erreur: '', heure: new Date() }); })
      .catch((e: unknown) => { if (actif) setEtat({ sources: null, erreur: e instanceof Error ? e.message : String(e), heure: null }); });
    return () => { actif = false; };
  }, [cle, tic]);
  return etat;
};
