import { describe, expect, it } from 'vitest';
import {
  clesEgales,
  lireMessageTraccar,
  lireMessagesTraccar,
  messageBrutSansDonneesPersonnelles,
} from '../../supabase/functions/iot-ingestion/traccar.ts';

// Message synthetique au format PositionData de Traccar (aucune position reelle).
const message = (position: Record<string, unknown> = {}, device: Record<string, unknown> = {}) => ({
  position: {
    id: 42, deviceId: 7, protocol: 'osmand', serverTime: '2026-12-08T10:00:05.000+00:00',
    deviceTime: '2026-12-08T10:00:00.000+00:00', fixTime: '2026-12-08T10:00:00.000+00:00', valid: true,
    latitude: 10.95, longitude: -13.95, altitude: 120.5, speed: 10, course: 90, accuracy: 8,
    attributes: { odometer: 123456.7, ignition: true }, ...position,
  },
  device: { id: 7, name: 'Camion test', uniqueId: 'TRC-TEST-1', phone: '+000', contact: 'Personne', ...device },
});

describe('lireMessageTraccar', () => {
  it('normalise un message complet', () => {
    expect(lireMessageTraccar(message())).toMatchObject({
      identifiant_terminal: 'TRC-TEST-1',
      capture_le: '2026-12-08T10:00:00.000+00:00',
      latitude: 10.95,
      longitude: -13.95,
      precision_m: 8,
      vitesse_kmh: 18.52,
      cap_deg: 90,
      altitude_m: 120.5,
      odometre_km: 123.457,
      fix_valide: true,
    });
  });

  it("garde l'heure du point GPS, jamais celle du serveur", () => {
    const m = lireMessageTraccar(message({ fixTime: undefined }));
    expect(m.capture_le).toBeNull();
  });

  it('precision et altitude a 0 : inconnues, pas zero', () => {
    const m = lireMessageTraccar(message({ accuracy: 0, altitude: 0 }));
    expect(m.precision_m).toBeNull();
    expect(m.altitude_m).toBeNull();
  });

  it('point invalide transmis comme tel', () => {
    expect(lireMessageTraccar(message({ valid: false })).fix_valide).toBe(false);
  });

  it('cap a 360 ramene a 0, cap hors bornes ignore', () => {
    expect(lireMessageTraccar(message({ course: 360 })).cap_deg).toBe(0);
    expect(lireMessageTraccar(message({ course: 400 })).cap_deg).toBeNull();
  });

  it('terminal sans identifiant ou corps illisible : aucun champ invente', () => {
    expect(lireMessageTraccar(message({}, { uniqueId: '  ' })).identifiant_terminal).toBeNull();
    expect(lireMessageTraccar('texte')).toMatchObject({ identifiant_terminal: null, latitude: null, capture_le: null });
  });
});

describe('messageBrutSansDonneesPersonnelles', () => {
  it('retire le telephone et le contact du terminal', () => {
    const brut = messageBrutSansDonneesPersonnelles(message()) as { device: Record<string, unknown> };
    expect(brut.device.phone).toBeUndefined();
    expect(brut.device.contact).toBeUndefined();
    expect(brut.device.uniqueId).toBe('TRC-TEST-1');
  });
});

describe('lireMessagesTraccar', () => {
  it('accepte un message ou un tableau, refuse un lot vide ou trop grand', () => {
    expect(lireMessagesTraccar(message(), 10)).toHaveLength(1);
    expect(lireMessagesTraccar([message(), message()], 10)).toHaveLength(2);
    expect(lireMessagesTraccar([], 10)).toBeNull();
    expect(lireMessagesTraccar([message(), message()], 1)).toBeNull();
  });
});

describe('clesEgales', () => {
  it('compare les cles exactement', () => {
    expect(clesEgales('abc', 'abc')).toBe(true);
    expect(clesEgales('abc', 'abd')).toBe(false);
    expect(clesEgales('abc', 'abcd')).toBe(false);
  });
});
