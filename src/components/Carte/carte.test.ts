import { describe, expect, it } from 'vitest';
import { COULEURS_DEFAUT, TUILES_OSM, formaterAge, formaterCap, fusionnerCouleurs, urlTuiles } from './carte';

describe('carte commune (D-156)', () => {
  it('fond de carte : build, puis reglage serveur, puis OSM', () => {
    expect(urlTuiles(null, undefined)).toBe(TUILES_OSM);
    expect(urlTuiles('https://tuiles.exemple/{z}/{x}/{y}.png', undefined)).toBe('https://tuiles.exemple/{z}/{x}/{y}.png');
    expect(urlTuiles('https://a/{z}/{x}/{y}.png', 'https://b/{z}/{x}/{y}.png')).toBe('https://b/{z}/{x}/{y}.png');
    expect(urlTuiles('http://non-chiffre/{z}/{x}/{y}.png', '')).toBe(TUILES_OSM);
  });

  it('couleurs : reglage valide applique, valeur invalide ignoree', () => {
    const c = fusionnerCouleurs({ mouvement: '#00ff00', arret: 'rouge' });
    expect(c.mouvement).toBe('#00ff00');
    expect(c.arret).toBe(COULEURS_DEFAUT.arret);
  });

  it('age et cap : absence affichee, jamais une valeur inventee', () => {
    expect(formaterAge(null)).toBe('heure de capture inconnue');
    expect(formaterAge(42)).toBe('il y a 42 s');
    expect(formaterAge(3720)).toBe('il y a 1 h 2 min');
    expect(formaterCap(null)).toBe('non fourni');
    expect(formaterCap(90)).toBe('90° E');
  });
});
