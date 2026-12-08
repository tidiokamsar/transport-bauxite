import { describe, expect, it } from 'vitest';
import { avertissementCapacite, erreursBareme, lireNombreBareme, lireTableauBareme, trierBareme } from './bareme';

describe('bareme de jauge (D-280)', () => {
  it('lit les nombres a la francaise et a l\'anglaise, refuse le reste', () => {
    expect(lireNombreBareme('12,5')).toBe(12.5);
    expect(lireNombreBareme('12.5')).toBe(12.5);
    expect(lireNombreBareme('30 000')).toBe(30000);
    expect(lireNombreBareme(`30${String.fromCharCode(0xa0)}000`)).toBe(30000);
    expect(lireNombreBareme(`30${String.fromCharCode(0x202f)}000`)).toBe(30000);
    expect(lireNombreBareme('12 cm')).toBeNull();
    expect(lireNombreBareme('')).toBeNull();
  });

  it('lit un collage de tableur avec ligne de titres, tabulations et points-virgules', () => {
    const r = lireTableauBareme('Hauteur (cm)\tVolume (L)\n10\t150\n\n20;320,5\n30 510\n');
    expect(r.erreurs).toEqual([]);
    expect(r.points).toEqual([
      { hauteur_cm: 10, volume_litres: 150 },
      { hauteur_cm: 20, volume_litres: 320.5 },
      { hauteur_cm: 30, volume_litres: 510 },
    ]);
  });

  it('signale une ligne illisible avec son numero, sans inventer de point', () => {
    const r = lireTableauBareme('10;150\n20;abc\n30\n40;600;7');
    expect(r.points).toEqual([{ hauteur_cm: 10, volume_litres: 150 }]);
    expect(r.erreurs).toEqual([
      'Ligne 2 : nombre illisible.',
      'Ligne 3 : deux valeurs attendues (hauteur en cm, volume en litres).',
      'Ligne 4 : deux valeurs attendues (hauteur en cm, volume en litres).',
    ]);
  });

  it('applique les regles du serveur : deux points, hauteurs positives et uniques, volume croissant', () => {
    expect(erreursBareme([{ hauteur_cm: 10, volume_litres: 100 }])).toContain('Au moins deux points hauteur / volume.');
    expect(erreursBareme([{ hauteur_cm: 0, volume_litres: 0 }, { hauteur_cm: 10, volume_litres: 100 }]))
      .toContain('Chaque hauteur doit être strictement positive.');
    expect(erreursBareme([{ hauteur_cm: 5, volume_litres: -1 }, { hauteur_cm: 10, volume_litres: 100 }]))
      .toContain('Chaque volume doit être positif ou nul.');
    expect(erreursBareme([{ hauteur_cm: 10, volume_litres: 100 }, { hauteur_cm: 10, volume_litres: 120 }]))
      .toContain('Hauteur en double : 10 cm.');
    expect(erreursBareme([{ hauteur_cm: 20, volume_litres: 100 }, { hauteur_cm: 10, volume_litres: 150 }])[0])
      .toMatch(/^Le volume doit croître avec la hauteur : 20 cm/);
    expect(erreursBareme([{ hauteur_cm: 20, volume_litres: 300 }, { hauteur_cm: 10, volume_litres: 150 }])).toEqual([]);
  });

  it('trie par hauteur sans modifier l\'entree et avertit d\'un depassement de capacite', () => {
    const entree = [{ hauteur_cm: 20, volume_litres: 300 }, { hauteur_cm: 10, volume_litres: 150 }];
    expect(trierBareme(entree).map((p) => p.hauteur_cm)).toEqual([10, 20]);
    expect(entree[0].hauteur_cm).toBe(20);
    expect(avertissementCapacite(entree, 250)).toMatch(/dépasse la capacité déclarée/);
    expect(avertissementCapacite(entree, 300)).toBeNull();
    expect(avertissementCapacite(entree, null)).toBeNull();
  });
});
