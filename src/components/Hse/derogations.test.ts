import { describe, expect, it } from 'vitest';
import { etatDerogation, refusDerogation } from './derogations';

const maintenant = new Date('2026-12-07T12:00:00Z');

describe('derogations HSE de distribution (D-280)', () => {
  it('etat : a venir, active, terminee, annulee', () => {
    const d = { debut: '2026-12-07T13:00:00Z', fin: '2026-12-07T15:00:00Z', annulee_le: null };
    expect(etatDerogation(d, maintenant)).toBe('a_venir');
    expect(etatDerogation({ ...d, debut: '2026-12-07T11:00:00Z' }, maintenant)).toBe('active');
    expect(etatDerogation({ ...d, debut: '2026-12-07T09:00:00Z', fin: '2026-12-07T12:00:00Z' }, maintenant)).toBe('terminee');
    expect(etatDerogation({ ...d, annulee_le: '2026-12-07T11:30:00Z' }, maintenant)).toBe('annulee');
  });

  it('pre-controle aux bornes du serveur', () => {
    const ok = { vehicle_id: 'v', motif: 'Plein avant remorquage', debut: '2026-12-07T12:00:00Z', fin: '2026-12-07T14:00:00Z' };
    expect(refusDerogation(ok, maintenant)).toBeNull();
    expect(refusDerogation({ ...ok, vehicle_id: '' }, maintenant)).toMatch(/camion/);
    expect(refusDerogation({ ...ok, motif: ' ' }, maintenant)).toMatch(/Motif/);
    expect(refusDerogation({ ...ok, fin: ok.debut }, maintenant)).toMatch(/suivre/);
    expect(refusDerogation({ ...ok, fin: '2026-12-08T00:00:01Z' }, maintenant)).toMatch(/12 heures/);
    expect(refusDerogation({ ...ok, debut: '2026-12-06T11:00:00Z', fin: '2026-12-06T12:00:00Z' }, maintenant)).toMatch(/24 heures/);
  });
});
