import { describe, expect, it } from 'vitest';
import { libelleAge, lienAction, regrouperParCategorie, teinteAge, type ElementValidation } from './validations';

const el = (categorie: string, depuis: string | null, lien: string | null = null): ElementValidation => ({
  categorie, objet: 'Objet', reference: null, detail: null, depuis, ecran: 'trips', lien,
});

describe('file de validations (lot T3)', () => {
  it('libelle l\'anciennete en heures puis en jours', () => {
    expect(libelleAge(null)).toBe('ancienneté inconnue');
    expect(libelleAge(0)).toBe("moins d'une heure");
    expect(libelleAge(5)).toBe('5 h');
    expect(libelleAge(47)).toBe('47 h');
    expect(libelleAge(49)).toBe('2 j');
  });

  it('teinte l\'anciennete sans delai invente', () => {
    expect(teinteAge(undefined)).toBe('gris');
    expect(teinteAge(10)).toBe('gris');
    expect(teinteAge(30)).toBe('orange');
    expect(teinteAge(100)).toBe('rouge');
  });

  it('regroupe par categorie, les plus anciens d\'abord', () => {
    const g = regrouperParCategorie([
      el('Fiches', '2026-11-20T10:00:00Z'),
      el('Achats', '2026-11-19T10:00:00Z'),
      el('Fiches', '2026-11-18T10:00:00Z'),
    ]);
    expect(g.map((x) => x.categorie)).toEqual(['Fiches', 'Achats']);
    expect(g[0].elements.map((x) => x.depuis)).toEqual(['2026-11-18T10:00:00Z', '2026-11-20T10:00:00Z']);
  });

  it('n\'ouvre que des adresses de l\'application', () => {
    expect(lienAction(el('Fiches', null, '#/fiches/f1'))).toBe('/operations/fiches/f1');
    expect(lienAction(el('Fiches', null, '/operations/fiches/f2'))).toBe('/operations/fiches/f2');
    expect(lienAction(el('Fiches', null, '//ailleurs.invalid/x'))).toBeNull();
    expect(lienAction(el('Fiches', null, 'https://ailleurs.invalid'))).toBeNull();
    expect(lienAction(el('Fiches', null, null))).toBeNull();
  });
});
