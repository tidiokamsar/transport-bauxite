import { describe, expect, it } from 'vitest';
import { estTerminalGps, libelleQualitePosition } from './boitiers';
import { identifiantTerminalValide } from '../Appareils/appareils';

describe('positions des boitiers (R5, D-282)', () => {
  it('une position simulee est toujours dite simulee, quelle que soit sa qualite', () => {
    expect(libelleQualitePosition({ qualite: 'aberrante', motifs_qualite: ['position_simulee'] })).toBe('Simulée (fichier de test), jamais réelle');
    expect(libelleQualitePosition({ qualite: 'ancienne', motifs_qualite: ['transmise_en_differe'] })).toBe('Transmise en différé');
    expect(libelleQualitePosition({ qualite: 'imprecise', motifs_qualite: null })).toBe('Imprécise');
  });

  it('terminal GPS : boitier, traceur ou boitier herite ; jamais une tablette ou un capteur', () => {
    expect(estTerminalGps({ type_appareil: 'traceur', device_type: null })).toBe(true);
    expect(estTerminalGps({ type_appareil: 'boitier_gps', device_type: null })).toBe(true);
    expect(estTerminalGps({ type_appareil: 'capteur', device_type: 'gps_tracker' })).toBe(true);
    expect(estTerminalGps({ type_appareil: 'tablette', device_type: null })).toBe(false);
    expect(estTerminalGps({ type_appareil: 'capteur', device_type: 'fuel_sensor' })).toBe(false);
  });

  it('identifiant Traccar : 3 a 128 caracteres', () => {
    expect(identifiantTerminalValide('ab')).toBe(false);
    expect(identifiantTerminalValide(' 123 ')).toBe(true);
    expect(identifiantTerminalValide('x'.repeat(129))).toBe(false);
  });
});
