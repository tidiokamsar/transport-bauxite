import { describe, expect, it } from 'vitest';
import type { LigneTonnage } from '../Pilotage/tonnage';
import { serieJournaliere } from './tendance';

const l = (o: Partial<LigneTonnage>): LigneTonnage => ({
  jour: '2026-11-02', departure_site_id: null, dimension: 'total', cle: 'total', libelle: 'Total', retenu_lisible: true,
  voyages: 1, tonnes_provisoires: null, voyages_provisoires: 0, tonnes_retenues: null, voyages_retenus: 0,
  voyages_exclus: 0, voyages_sans_poids: 0, maj_le: null, ...o,
});

describe('serieJournaliere (D-223)', () => {
  it('un point par jour, jours sans ligne sans donnees (null, jamais 0)', () => {
    const s = serieJournaliere([l({ tonnes_retenues: 40 })], '2026-11-01', '2026-11-03');
    expect(s).toEqual([
      { jour: '2026-11-01', retenu: null, provisoire: null },
      { jour: '2026-11-02', retenu: 40, provisoire: null },
      { jour: '2026-11-03', retenu: null, provisoire: null },
    ]);
  });

  it('retenu et provisoire separes ; plusieurs sites du meme jour cumules par nature', () => {
    const s = serieJournaliere([l({ tonnes_retenues: 40, tonnes_provisoires: 10 }), l({ tonnes_provisoires: 5 })], '2026-11-02', '2026-11-02');
    expect(s[0]).toEqual({ jour: '2026-11-02', retenu: 40, provisoire: 15 });
  });

  it('retenu non lisible avec les droits : jamais presente comme retenu', () => {
    expect(serieJournaliere([l({ tonnes_retenues: 40, retenu_lisible: false })], '2026-11-02', '2026-11-02')[0].retenu).toBeNull();
  });
});
