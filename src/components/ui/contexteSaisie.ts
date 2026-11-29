import { useEffect, useMemo, useRef, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { useSite } from '../../contexts/SiteContext';
import {
  SANS_VALEUR, completer, jourLocal, shiftParDefaut, siteParDefaut,
  type PosteDuJour, type ShiftHoraire, type ValeurDeduite,
} from '../../lib/contexteSaisie';

// Contexte de saisie des formulaires (lot S3, D-262 proposee) : site par
// defaut (barre du haut, compte, seul site), poste ouvert du jour et shift
// qui en decoule. Lectures sous RLS (sites autorises du compte) ; une lecture
// refusee laisse le champ vide, jamais une valeur supposee. Regles pures :
// src/lib/contexteSaisie.ts.

export interface ContexteSaisie {
  /** Lectures terminees (les valeurs ne bougent plus). */
  pret: boolean;
  site: ValeurDeduite;
  /** Shift du poste ouvert ou en cours du jour (un seul candidat), sinon vide. */
  shift: ValeurDeduite;
  /** Shift du poste ouvert, sinon celui que designent les horaires (ouverture d'un poste). */
  shiftHoraire: ValeurDeduite;
  /** Poste ouvert ou en cours du jour sur le site par defaut (un seul), sinon null. */
  poste: PosteDuJour | null;
}

export const useContexteSaisie = ({ avecPoste = false }: { avecPoste?: boolean } = {}): ContexteSaisie => {
  const { profile } = useAuth();
  const { siteId, sites, chargement } = useSite();
  const [postes, setPostes] = useState<PosteDuJour[] | null>(avecPoste ? null : []);
  const [shifts, setShifts] = useState<ShiftHoraire[] | null>(avecPoste ? null : []);

  useEffect(() => {
    if (!avecPoste) return undefined;
    let actif = true;
    Promise.all([
      supabase.from('postes').select('id, shift_id, site_id, statut').eq('date_poste', jourLocal()).in('statut', ['ouvert', 'en_cours']),
      supabase.from('work_shifts').select('id, start_time, end_time').eq('is_active', true),
    ]).then(([p, s]) => {
      if (!actif) return;
      setPostes(p.error ? [] : ((p.data ?? []) as PosteDuJour[]));
      setShifts(s.error ? [] : ((s.data ?? []) as ShiftHoraire[]));
    }, () => { if (actif) { setPostes([]); setShifts([]); } });
    return () => { actif = false; };
  }, [avecPoste]);

  return useMemo(() => {
    const site = chargement ? SANS_VALEUR : siteParDefaut(siteId, profile?.site_id, sites);
    const pret = !chargement && postes !== null && shifts !== null;
    const shiftHoraire = pret ? shiftParDefaut(postes ?? [], site.valeur, shifts ?? [], new Date()) : SANS_VALEUR;
    const shift = shiftHoraire.origine === 'poste' ? shiftHoraire : SANS_VALEUR;
    const candidats = (postes ?? []).filter((p) => !site.valeur || !p.site_id || p.site_id === site.valeur);
    return { pret, site, shift, shiftHoraire, poste: candidats.length === 1 ? candidats[0] : null };
  }, [chargement, siteId, profile?.site_id, sites, postes, shifts]);
};

/**
 * Preremplit une saisie une seule fois, quand les valeurs deduites sont
 * pretes, sans la marquer modifiee (initialiser de useSaisie) et sans
 * remplacer un champ deja rempli.
 */
export const usePreremplir = <V extends Record<string, unknown>>(
  saisie: { valeurs: V; modifie: boolean; initialiser: (v: V) => void },
  deduites: Partial<Record<keyof V, ValeurDeduite>> | null,
) => {
  const fait = useRef(false);
  const cle = deduites ? JSON.stringify(deduites) : '';
  useEffect(() => {
    if (fait.current || !deduites) return;
    fait.current = true;
    if (saisie.modifie) return;
    const complete = completer(saisie.valeurs, deduites);
    if (JSON.stringify(complete) !== JSON.stringify(saisie.valeurs)) saisie.initialiser(complete);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [cle]);
};
