import { createContext, useContext, useId, useLayoutEffect, type ReactNode } from 'react';

// Barre d'onglets des ecrans fusionnes placee sous le titre (D-286), voir OngletsVue.

interface ValeurOnglets { barre: ReactNode; titulaire: string | null; reclamer: (id: string) => void; liberer: (id: string) => void }
export const ContexteOnglets = createContext<ValeurOnglets | null>(null);

/** Barre d'onglets a afficher sous le titre, ou null si un autre titre l'a deja. */
export const useBarreOnglets = (): ReactNode => {
  const ctx = useContext(ContexteOnglets);
  const id = useId();
  const reclamer = ctx?.reclamer;
  const liberer = ctx?.liberer;
  useLayoutEffect(() => {
    if (!reclamer || !liberer) return undefined;
    reclamer(id);
    return () => liberer(id);
  }, [id, reclamer, liberer]);
  return ctx && ctx.titulaire === id ? ctx.barre : null;
};

