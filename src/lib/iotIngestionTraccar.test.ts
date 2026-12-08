import { describe, expect, it } from 'vitest';
import {
  clesEgales,
  lireMessageTraccar,
  lireMessagesTraccar,
  messageBrutReduit,
  refusAccesPasserelle,
  CLE_PASSERELLE_MIN,
} from '../../supabase/functions/iot-ingestion/traccar.ts';

// Message synthetique au format PositionData de Traccar (aucune position reelle).
const message = (position: Record<string, unknown> = {}, device: Record<string, unknown> = {}) => ({
  position: {
    id: 42, deviceId: 7, protocol: 'osmand', serverTime: '2026-12-08T10:00:05.000+00:00',
    deviceTime: '2026-12-08T10:00:00.000+00:00', fixTime: '2026-12-08T10:00:00.000+00:00', valid: true,
    latitude: 10.95, longitude: -13.95, altitude: 120.5, speed: 10, course: 90, accuracy: 8,
    address: 'Adresse synthetique', network: { cellTowers: [] },
    attributes: { odometer: 123456.7, ignition: true, driverUniqueId: 'CH-0001' }, ...position,
  },
  device: { id: 7, name: 'Camion test', uniqueId: 'TRC-TEST-1', phone: '+000', contact: 'Personne', attributes: { note: 'x' }, ...device },
  extra: { libre: true },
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

  it('cap a 360 ramene a 0, arrondi au centieme avant le test, cap hors bornes ignore', () => {
    expect(lireMessageTraccar(message({ course: 360 })).cap_deg).toBe(0);
    // Revue R5 (M1) : 359.996 arrondi par la colonne a 360.00 violait sa contrainte.
    expect(lireMessageTraccar(message({ course: 359.996 })).cap_deg).toBe(0);
    expect(lireMessageTraccar(message({ course: 359.994 })).cap_deg).toBe(359.99);
    expect(lireMessageTraccar(message({ course: 400 })).cap_deg).toBeNull();
  });

  it('terminal sans identifiant ou corps illisible : aucun champ invente', () => {
    expect(lireMessageTraccar(message({}, { uniqueId: '  ' })).identifiant_terminal).toBeNull();
    expect(lireMessageTraccar('texte')).toMatchObject({ identifiant_terminal: null, latitude: null, capture_le: null });
  });
});

describe('messageBrutReduit', () => {
  it('ne garde que les champs techniques de la liste blanche', () => {
    expect(messageBrutReduit(message())).toEqual({
      position: {
        id: 42, deviceId: 7, protocol: 'osmand', serverTime: '2026-12-08T10:00:05.000+00:00',
        deviceTime: '2026-12-08T10:00:00.000+00:00', fixTime: '2026-12-08T10:00:00.000+00:00', valid: true,
        latitude: 10.95, longitude: -13.95, altitude: 120.5, speed: 10, course: 90, accuracy: 8,
        attributes: { odometer: 123456.7, ignition: true },
      },
      device: { id: 7, uniqueId: 'TRC-TEST-1' },
    });
  });

  it('corps non objet : seulement son type', () => {
    expect(messageBrutReduit('texte')).toEqual({ type: 'string' });
    expect(messageBrutReduit(null)).toEqual({ type: 'nul' });
    expect(messageBrutReduit([1])).toEqual({ type: 'tableau' });
  });
});

describe('refusAccesPasserelle', () => {
  // Cles synthetiques de test (32 caracteres et plus), jamais une cle reelle.
  const CLE = 'cle-synthetique-de-test-0123456789';
  it('503 sans cle reglee, 401 sans en-tete ou cle fausse, rien sinon', () => {
    expect(refusAccesPasserelle(undefined, 'abc')?.status).toBe(503);
    expect(refusAccesPasserelle('  ', 'abc')?.status).toBe(503);
    expect(refusAccesPasserelle(CLE, null)?.status).toBe(401);
    expect(refusAccesPasserelle(CLE, CLE.slice(0, -1) + 'x')?.status).toBe(401);
    expect(refusAccesPasserelle(CLE, ` ${CLE} `)).toBeNull();
  });
  it('503 pour une cle du serveur trop courte ou partagee par les deux passerelles', () => {
    expect(CLE.length).toBeGreaterThanOrEqual(CLE_PASSERELLE_MIN);
    expect(refusAccesPasserelle('abc', 'abc')?.status).toBe(503);
    expect(refusAccesPasserelle(CLE, CLE, ` ${CLE}`)?.status).toBe(503);
    expect(refusAccesPasserelle(CLE, CLE, CLE + '-autre')).toBeNull();
    expect(refusAccesPasserelle(CLE, CLE, '')).toBeNull();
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
