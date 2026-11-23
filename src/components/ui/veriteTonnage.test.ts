import { describe, expect, it } from 'vitest';
import { NIVEAUX_VERITE, veriteTonnage } from './niveauxVerite';

// Niveau de verite d'un tonnage (lot T4 restes) : seul le retenu est facturable.

describe('veriteTonnage', () => {
  it('retenu valide, provisoire non facturable, sans poids absent', () => {
    expect(veriteTonnage('retenu')).toEqual({ niveau: 'valide', libelle: 'Retenu' });
    for (const n of ['provisoire', 'accepté', 'reçu']) expect(veriteTonnage(n).niveau).toBe('provisoire');
    expect(veriteTonnage('exclu')).toEqual({ niveau: 'absent', libelle: 'Exclu' });
    expect(veriteTonnage('sans_poids')).toEqual({ niveau: 'absent', libelle: 'Sans poids' });
    expect(veriteTonnage(null).niveau).toBe('absent');
    expect(NIVEAUX_VERITE[veriteTonnage('provisoire').niveau].facturable).toBe(false);
    expect(NIVEAUX_VERITE[veriteTonnage('retenu').niveau].facturable).toBe(true);
  });

  it('« estime » est toujours etiquete non facturable (KD-21)', () => {
    expect(NIVEAUX_VERITE.estime.facturable).toBe(false);
    expect(NIVEAUX_VERITE.estime.libelle).toMatch(/non facturable/);
  });
});
