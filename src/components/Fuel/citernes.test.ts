import { describe, expect, it } from 'vitest';
import { positionOuverte, refusSortieAire, refusStationnement, type PositionCiterne } from './citernes';

const maintenant = new Date('2026-12-07T12:00:00Z');
const p = (x: Partial<PositionCiterne>): PositionCiterne => ({ id: 'p1', stockage_id: 'c1', aire_id: 'a1', depuis: '2026-12-07T08:00:00Z', jusqu_a: null, note: null, ...x });

describe('citernes et aires (D-280)', () => {
  it('position ouverte', () => {
    expect(positionOuverte([p({ jusqu_a: '2026-12-07T09:00:00Z' })], 'c1')).toBeNull();
    expect(positionOuverte([p({})], 'c1')?.aire_id).toBe('a1');
  });

  it('stationnement : citerne, aire, heure non future, pas de re-scan, pas avant un mouvement', () => {
    const ok = { stockage_id: 'c1', aire_id: 'a2', depuis: '2026-12-07T10:00:00Z' };
    expect(refusStationnement(ok, [p({})], maintenant)).toBeNull();
    expect(refusStationnement({ ...ok, stockage_id: '' }, [], maintenant)).toMatch(/citerne/);
    expect(refusStationnement({ ...ok, aire_id: '' }, [], maintenant)).toMatch(/aire/);
    expect(refusStationnement({ ...ok, depuis: '2026-12-07T13:00:00Z' }, [], maintenant)).toMatch(/futur/);
    expect(refusStationnement({ ...ok, aire_id: 'a1' }, [p({})], maintenant)).toMatch(/déjà stationnée/);
    expect(refusStationnement({ ...ok, depuis: '2026-12-07T07:00:00Z' }, [p({})], maintenant)).toMatch(/antérieure/);
  });

  it("sortie d'aire : position ouverte, heure apres l'arrivee, non future", () => {
    const ok = { stockage_id: 'c1', jusqu_a: '2026-12-07T11:00:00Z' };
    expect(refusSortieAire(ok, [p({})], maintenant)).toBeNull();
    expect(refusSortieAire(ok, [], maintenant)).toMatch(/aucune aire/);
    expect(refusSortieAire({ ...ok, jusqu_a: '2026-12-07T08:00:00Z' }, [p({})], maintenant)).toMatch(/suivre/);
    expect(refusSortieAire({ ...ok, jusqu_a: '2026-12-07T12:30:00Z' }, [p({})], maintenant)).toMatch(/futur/);
  });
});
