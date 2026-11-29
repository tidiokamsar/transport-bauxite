import { describe, expect, it } from 'vitest';
import { definition, FICHES, GLOSSAIRE, libelleFiche, motMetier, nomFiche } from './vocabulaire';

describe('glossaire (lot S2, D-260 proposee)', () => {
  it('donne le mot du metier demande par le proprietaire', () => {
    expect(motMetier('reconciliation')).toBe('Vérification des pesées CBG');
    expect(motMetier('rapprochement')).toBe('Comparaison tickets CBG / relevés KOGON');
    expect(motMetier('cmup')).toBe('Prix moyen du carburant');
    expect(motMetier('perimetre')).toBe('Sites autorisés');
    expect(motMetier('niveauVerite')).toBe('Fiabilité');
  });

  it('chaque entree a un mot du metier et une definition courte, sans nom technique', () => {
    for (const [cle, e] of Object.entries(GLOSSAIRE)) {
      expect(e.metier.length, cle).toBeGreaterThan(1);
      expect(e.definition.length, cle).toBeGreaterThan(10);
      expect(e.definition.length, cle).toBeLessThanOrEqual(200);
      expect(e.definition, cle).not.toMatch(/\b[a-z]+(_[a-z0-9]+)+\b|\bD-\d{2,3}\b/);
    }
    expect(definition('cmup')).toMatch(/cuve/);
  });

  it('garde les termes du client', () => {
    for (const cle of ['cbg', 'neemba', 'rotation', 'tare', 'ticket'] as const) {
      expect(GLOSSAIRE[cle].conserve).toBe(true);
      expect(GLOSSAIRE[cle].metier).toBe(GLOSSAIRE[cle].terme);
    }
  });

  it('nomme une fiche en entier, le code entre parentheses', () => {
    expect(libelleFiche('FR')).toBe('Fiche de rotation du camion (FR)');
    expect(libelleFiche('FCBG')).toBe('Relevé de pesée de l\'agent KOGON (FCBG)');
    expect(nomFiche('FC')).toBe('Fiche de distribution de carburant');
    expect(nomFiche('XYZ')).toBe('XYZ');
    expect(Object.keys(FICHES)).toHaveLength(25);
  });
});
