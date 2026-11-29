import { describe, expect, it } from 'vitest';
import { completer, jourLocal, maintenantLocal, minutesDe, shiftDeLHeure, shiftParDefaut, siteParDefaut, valeurUnique } from './contexteSaisie';

// Contexte de saisie (lot S3, D-262 proposee) : une valeur preremplie vient
// toujours d'une source nommee ; sans source, le champ reste vide.

const SITES = [{ id: 's1' }, { id: 's2' }];
const SHIFTS = [
  { id: 'jour', start_time: '06:00:00', end_time: '18:00:00' },
  { id: 'nuit', start_time: '18:00', end_time: '06:00' },
];
const a = (h: number, m = 0) => new Date(2026, 10, 29, h, m);

describe('contexte de saisie', () => {
  it('site : barre du haut, puis compte, puis seul site ; jamais un site hors liste', () => {
    expect(siteParDefaut('s2', 's1', SITES)).toEqual({ valeur: 's2', origine: 'barre' });
    expect(siteParDefaut(null, 's1', SITES)).toEqual({ valeur: 's1', origine: 'profil' });
    expect(siteParDefaut(null, null, SITES)).toEqual({ valeur: '', origine: null });
    expect(siteParDefaut(null, null, [{ id: 's9' }])).toEqual({ valeur: 's9', origine: 'unique' });
    expect(siteParDefaut('s7', 's8', SITES)).toEqual({ valeur: '', origine: null });
  });

  it('valeur unique d\'un referentiel', () => {
    expect(valeurUnique([{ id: 'c1' }])).toEqual({ valeur: 'c1', origine: 'unique' });
    expect(valeurUnique([{ id: 'c1' }, { id: 'c2' }]).valeur).toBe('');
    expect(valeurUnique(null).valeur).toBe('');
  });

  it('shift de l\'heure, y compris le shift de nuit qui passe minuit', () => {
    expect(minutesDe('06:30:00')).toBe(390);
    expect(minutesDe('25:00')).toBeNull();
    expect(shiftDeLHeure(SHIFTS, a(10)).valeur).toBe('jour');
    expect(shiftDeLHeure(SHIFTS, a(22)).valeur).toBe('nuit');
    expect(shiftDeLHeure(SHIFTS, a(3)).valeur).toBe('nuit');
    expect(shiftDeLHeure(SHIFTS, a(6)).valeur).toBe('jour');
    // Horaires qui se chevauchent : aucun choix suppose.
    expect(shiftDeLHeure([...SHIFTS, { id: 'renfort', start_time: '08:00', end_time: '12:00' }], a(10)).valeur).toBe('');
    expect(shiftDeLHeure([{ id: 'x', start_time: null, end_time: null }], a(10)).valeur).toBe('');
  });

  it('shift du poste ouvert d\'abord, sinon celui des horaires', () => {
    const postes = [{ id: 'p1', shift_id: 'nuit', site_id: 's1', statut: 'ouvert' }];
    expect(shiftParDefaut(postes, 's1', SHIFTS, a(10))).toEqual({ valeur: 'nuit', origine: 'poste' });
    expect(shiftParDefaut(postes, 's2', SHIFTS, a(10))).toEqual({ valeur: 'jour', origine: 'horaire' });
    expect(shiftParDefaut([...postes, { id: 'p2', shift_id: 'jour', site_id: 's1', statut: 'en_cours' }], 's1', SHIFTS, a(10)).origine).toBe('horaire');
    expect(shiftParDefaut([{ id: 'p3', shift_id: 'nuit', site_id: 's1', statut: 'cloture' }], 's1', SHIFTS, a(10)).valeur).toBe('jour');
  });

  it('completer ne remplace jamais un champ deja rempli', () => {
    const v = { site: '', shift: 'nuit', note: '' };
    expect(completer(v, { site: { valeur: 's1', origine: 'barre' }, shift: { valeur: 'jour', origine: 'horaire' }, note: { valeur: '', origine: null } }))
      .toEqual({ site: 's1', shift: 'nuit', note: '' });
  });

  it('formats locaux', () => {
    expect(maintenantLocal(a(9, 5))).toBe('2026-11-29T09:05');
    expect(jourLocal(a(23, 59))).toBe('2026-11-29');
  });
});
