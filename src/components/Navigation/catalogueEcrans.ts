// Filtre des ecrans par leur nom (lot S1) : page « Tous les modules » et
// recherche globale (Ctrl K). Sans accent ni casse ; chaque mot saisi doit se
// retrouver dans le libelle, le sous-titre ou la section de l'ecran. Pur,
// teste par vitest.

import { PILIERS, type DefRoute } from '../../routes/catalogue';

export const sansAccent = (s: string) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');

const texteDe = (r: DefRoute) =>
  sansAccent([r.libelle, r.sousTitre ?? '', PILIERS.find((p) => p.id === r.pilier)?.libelle ?? ''].join(' '));

export const filtrerEcrans = (ecrans: DefRoute[], saisie: string): DefRoute[] => {
  const mots = sansAccent(saisie).split(/\s+/).filter(Boolean);
  if (mots.length === 0) return ecrans;
  return ecrans.filter((r) => {
    const t = texteDe(r);
    return mots.every((m) => t.includes(m));
  });
};
