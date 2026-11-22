import { describe, expect, it } from 'vitest';
import { normaliserResultat } from './recommandations';

describe('normaliserResultat', () => {
  it('refuse une reponse vide ou non objet', () => {
    expect(normaliserResultat(null)).toBeNull();
    expect(normaliserResultat('texte')).toBeNull();
  });
  it('remplace les listes absentes par des listes vides et ne fabrique pas d heure', () => {
    const r = normaliserResultat({ journalise: true });
    expect(r?.recommandations).toEqual([]);
    expect(r?.sans_recommandation).toEqual([]);
    expect(r?.camions_ecartes).toEqual([]);
    expect(r?.calcule_le).toBe('');
  });
  it('accepte un tableau a une ligne et ecarte les recommandations sans voyage', () => {
    const r = normaliserResultat([{ calcule_le: '2026-11-22T19:00:00Z', recommandations: [{ trip_id: 'a' }, { x: 1 }] }]);
    expect(r?.recommandations).toHaveLength(1);
    expect(r?.calcule_le).toBe('2026-11-22T19:00:00Z');
  });
});
