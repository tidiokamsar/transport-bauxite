import { describe, expect, it } from 'vitest';
import { fusionnerImmatriculations } from './immatriculationsFusion';

describe('immatriculations lisibles (D-281)', () => {
  it("l'annuaire complete la flotte ; la flotte prime ; tri par immatriculation", () => {
    expect(fusionnerImmatriculations([{ id: 'a', registration: 'T-02' }], [{ id: 'a', registration: 'ancien' }, { id: 'b', registration: 'T-01' }]))
      .toEqual([{ id: 'b', registration: 'T-01' }, { id: 'a', registration: 'T-02' }]);
  });
  it('sans droit Flotte : annuaire seul', () => {
    expect(fusionnerImmatriculations([], [{ id: 'b', registration: 'T-01' }])).toEqual([{ id: 'b', registration: 'T-01' }]);
  });
});
