import { describe, expect, it } from 'vitest';
import { estRefusDeDroit, lireAvecDroit } from './lecture';

describe('lecture avec droit (lot R1)', () => {
  it('refus de droit : code 42501 ou message de refus', () => {
    expect(estRefusDeDroit({ code: '42501', message: 'x' })).toBe(true);
    expect(estRefusDeDroit({ message: 'permission denied for table tires' })).toBe(true);
    expect(estRefusDeDroit({ code: 'PGRST301', message: 'JWT expired' })).toBe(false);
    expect(estRefusDeDroit(null)).toBe(false);
  });

  it('un refus devient « Pas de droit de lecture », jamais une liste vide', async () => {
    const refus = await lireAvecDroit(Promise.resolve({ data: null, error: { code: '42501', message: 'permission denied' } }), 'pneus montés');
    expect(refus).toEqual({ lignes: null, erreur: 'Pas de droit de lecture (pneus montés).' });
    const autre = await lireAvecDroit(Promise.resolve({ data: null, error: { message: 'Failed to fetch' } }), 'pneus');
    expect(autre.lignes).toBeNull();
    expect(autre.erreur).toBe('Lecture impossible (pneus) : Failed to fetch');
    const ok = await lireAvecDroit<{ id: string }>(Promise.resolve({ data: [{ id: 'a' }], error: null }), 'pneus');
    expect(ok).toEqual({ lignes: [{ id: 'a' }], erreur: '' });
  });
});
