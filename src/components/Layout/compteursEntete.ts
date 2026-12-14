import { useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';

// Compteurs partages du menu et de la barre du haut (D-286) : elements en
// attente de decision (mes_validations, D-056) et alertes actives (alerts,
// calculees par le serveur a la lecture, D-068). Une seule lecture par minute
// pour tous les composants abonnes ; null = lecture impossible (jamais 0).

export interface CompteursEntete { validations: number | null; alertes: number | null; detailValidations: string }

const VIDE: CompteursEntete = { validations: null, alertes: null, detailValidations: '' };
let etat: CompteursEntete = VIDE;
const abonnes = new Set<(c: CompteursEntete) => void>();
let minuterie: number | null = null;
let droits = { alertes: false, validations: false };

const publier = (c: Partial<CompteursEntete>) => {
  etat = { ...etat, ...c };
  abonnes.forEach((f) => f(etat));
};

const lire = () => {
  if (droits.alertes) {
    void supabase.rpc('actualiser_alertes').then(() => supabase.from('alerts').select('id', { count: 'exact', head: true }).in('status', ['active', 'acknowledged'])
      .then(({ count, error }) => publier({ alertes: error ? null : count ?? 0 })));
  }
  if (droits.validations) {
    void supabase.rpc('mes_validations').then(({ data, error }) => {
      const lignes = error || !Array.isArray(data) ? null : (data as { categorie: string }[]);
      const comptes = new Map<string, number>();
      for (const l of lignes ?? []) comptes.set(l.categorie, (comptes.get(l.categorie) ?? 0) + 1);
      publier({ validations: lignes ? lignes.length : null, detailValidations: [...comptes.entries()].map(([c, n]) => `${c} ${n}`).join(', ') });
    });
  }
};

export const useCompteursEntete = (actif: boolean, voitAlertes: boolean, voitValidations: boolean): CompteursEntete => {
  const [c, setC] = useState<CompteursEntete>(etat);
  useEffect(() => {
    if (!actif) return undefined;
    abonnes.add(setC);
    const changes = droits.alertes !== voitAlertes || droits.validations !== voitValidations;
    droits = { alertes: voitAlertes, validations: voitValidations };
    if (minuterie === null) { lire(); minuterie = window.setInterval(lire, 60_000); } else if (changes) lire();
    return () => {
      abonnes.delete(setC);
      if (abonnes.size === 0) {
        if (minuterie !== null) window.clearInterval(minuterie);
        minuterie = null;
        etat = VIDE;
      }
    };
  }, [actif, voitAlertes, voitValidations]);
  return c;
};
