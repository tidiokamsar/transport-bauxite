import type { LigneTonnage } from '../Pilotage/tonnage';

// Serie jour par jour du tonnage retenu et provisoire (D-223 proposee).
// Fonction pure, testee dans tendance.test.ts. Un jour sans ligne reste
// « sans donnees » (null), jamais 0 ; retenu et provisoire restent separes.

export interface PointTonnage { jour: string; retenu: number | null; provisoire: number | null }

const JOUR = 86_400_000;

export const serieJournaliere = (lignes: LigneTonnage[], debut: string, fin: string): PointTonnage[] => {
  const parJour = new Map<string, PointTonnage>();
  for (const l of lignes) {
    const p = parJour.get(l.jour) ?? { jour: l.jour, retenu: null, provisoire: null };
    if (l.retenu_lisible && l.tonnes_retenues !== null && l.tonnes_retenues !== undefined) p.retenu = (p.retenu ?? 0) + Number(l.tonnes_retenues);
    if (l.tonnes_provisoires !== null && l.tonnes_provisoires !== undefined) p.provisoire = (p.provisoire ?? 0) + Number(l.tonnes_provisoires);
    parJour.set(l.jour, p);
  }
  const serie: PointTonnage[] = [];
  const fin0 = Date.parse(`${fin}T00:00:00Z`);
  for (let t = Date.parse(`${debut}T00:00:00Z`); t <= fin0 && serie.length < 400; t += JOUR) {
    const jour = new Date(t).toISOString().slice(0, 10);
    serie.push(parJour.get(jour) ?? { jour, retenu: null, provisoire: null });
  }
  return serie;
};
