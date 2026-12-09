import { describe, expect, it } from 'vitest';
import { tonnageDepuisVue, type LigneTonnageVue } from './tonnageVue';

describe('tonnage depuis la source unique (D-192)', () => {
  const base = { trip_id: 't', tonnes_retenues: null, tonnes_provisoires: null, source_tonnage: null, statut_ligne: null };
  it('le retenu prime sur le provisoire', () => {
    expect(tonnageDepuisVue({ ...base, tonnes_retenues: 44, tonnes_provisoires: 43, source_tonnage: 'retenu' }))
      .toEqual({ valeur: 44, niveau: 'retenu', source: 'retenu' });
  });
  it('provisoire sinon', () => {
    expect(tonnageDepuisVue({ ...base, tonnes_provisoires: 39, source_tonnage: 'provisoire : ticket CBG saisi' }).niveau).toBe('provisoire');
  });
  it('exclu : aucune valeur', () => {
    expect(tonnageDepuisVue({ ...base, statut_ligne: 'exclue' })).toMatchObject({ valeur: null, niveau: 'exclu' });
  });
  it('sans poids : null, jamais 0', () => {
    expect(tonnageDepuisVue(base)).toMatchObject({ valeur: null, niveau: 'sans_poids' });
  });
});

describe('tonnage lu dans la vue : jamais NaN (cartographie R3)', () => {
  it('colonne absente ou illisible = sans poids, pas NaN', () => {
    const l = { trip_id: 't', tonnes_retenues: null, source_tonnage: null } as unknown as LigneTonnageVue;
    expect(tonnageDepuisVue(l)).toEqual({ valeur: null, niveau: 'sans_poids', source: 'sans poids' });
    const m = { trip_id: 't', tonnes_retenues: 'x', tonnes_provisoires: '12.5', source_tonnage: 'provisoire' } as unknown as LigneTonnageVue;
    expect(tonnageDepuisVue(m)).toEqual({ valeur: 12.5, niveau: 'provisoire', source: 'provisoire' });
  });
});

