import { describe, expect, it } from 'vitest';
import { ROUTES } from '../../routes/catalogue';
import { filtrerEcrans, sansAccent } from './catalogueEcrans';

// Filtre des ecrans (lot S1) : page « Tous les modules » et recherche globale.

describe('filtre des ecrans par leur nom', () => {
  it('sans accent ni casse, chaque mot doit se retrouver', () => {
    expect(sansAccent('Réconciliation Mensuelle')).toBe('reconciliation mensuelle');
    const vues = (s: string) => filtrerEcrans(ROUTES, s).map((r) => r.vue);
    expect(vues('reconciliation')).toContain('reconciliation');
    expect(vues('LIVRAISONS cbg')).toEqual(['livraisons-cbg']);
    // Le nom de la section compte aussi : « carburant » trouve les ecrans du pilier.
    expect(vues('carburant')).toEqual(expect.arrayContaining(['fuel', 'fuel-stocks', 'livraisons-cbg']));
    expect(vues('xyz-inconnu')).toEqual([]);
    expect(filtrerEcrans(ROUTES, '   ')).toHaveLength(ROUTES.length);
  });
});
