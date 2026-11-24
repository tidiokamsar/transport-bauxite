import { describe, expect, it } from 'vitest';
import { libelleCompteur, libelleIncoherence, libelleNiveau, motifLeveeValide, rattachementValide } from './defauts';

describe('defauts et releves (D-232)', () => {
  it('motif de levee : 5 caracteres utiles au moins', () => {
    expect(motifLeveeValide('  abcd ')).toBe(false);
    expect(motifLeveeValide('Fuite reparee')).toBe(true);
  });
  it('niveau de carburant toujours etiquete declaratif, absent = non declare', () => {
    expect(libelleNiveau('moitie')).toBe('1/2 (estimé par le chauffeur)');
    expect(libelleNiveau(null)).toBe('Non déclaré');
  });
  it('compteur etiquete declare, unite lisible', () => {
    expect(libelleCompteur(1200, 'heure')).toContain('h (déclaré)');
    expect(libelleCompteur(5, 'km')).toBe('5 km (déclaré)');
  });
  it('incoherence lisible avec la valeur precedente', () => {
    expect(libelleIncoherence({ code: 'compteur_inferieur_a_la_releve_precedente', valeur_precedente: 10 }))
      .toBe('Compteur inférieur à la relève précédente (10)');
    expect(libelleIncoherence({ code: 'inconnu' })).toBe('inconnu');
  });
  it('rattachement : une cible et un motif', () => {
    expect(rattachementValide('', '', 'motif')).toBe(false);
    expect(rattachementValide('x', '', ' ')).toBe(false);
    expect(rattachementValide('', 'y', 'Panne liee')).toBe(true);
  });
});
