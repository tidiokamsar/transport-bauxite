import { describe, expect, it } from 'vitest';
import { lireFiche } from './telechargement';

describe('fiche de l application Android (D-207)', () => {
  it('fiche complete lue', () => {
    expect(lireFiche({ version: '0.1.0', taille_octets: 30058288, sha256: 'ab', publie_le: '2026-11-23T20:09:16Z', android_minimum: '10' }))
      .toMatchObject({ version: '0.1.0', taille_octets: 30058288, android_minimum: '10' });
  });
  it('fiche absente ou incomplete : rien affiche, aucune valeur supposee', () => {
    expect(lireFiche(null)).toBeNull();
    expect(lireFiche({ version: '0.1.0' })).toBeNull();
    expect(lireFiche({ version: 1, taille_octets: 1, sha256: 'x', publie_le: 'y' })).toBeNull();
  });
});
