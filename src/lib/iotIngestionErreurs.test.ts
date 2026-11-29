import { describe, expect, it } from 'vitest';
import { codeErreurIotJournal, longueurCleAppareilValide } from '../../supabase/functions/iot-ingestion/erreurs.ts';

describe('codeErreurIotJournal', () => {
  it('retient un code PostgreSQL borné sans exposer le message', () => {
    expect(codeErreurIotJournal({ code: '42501', message: 'secret interne de table' })).toBe('42501');
  });

  it('retient un statut HTTP valide', () => {
    expect(codeErreurIotJournal({ statusCode: 503, message: 'upstream token=secret' })).toBe('503');
  });

  it('remplace les détails non fiables par unknown', () => {
    expect(codeErreurIotJournal({ code: 'connection failed: password=secret', message: 'secret' })).toBe('unknown');
    expect(codeErreurIotJournal(new Error('secret'))).toBe('unknown');
    expect(codeErreurIotJournal(null)).toBe('unknown');
  });
});

describe('longueurCleAppareilValide', () => {
  it('accepte uniquement la plage attendue par appareil_par_jeton', () => {
    expect(longueurCleAppareilValide('x'.repeat(16))).toBe(true);
    expect(longueurCleAppareilValide('x'.repeat(256))).toBe(true);
    expect(longueurCleAppareilValide('x'.repeat(15))).toBe(false);
    expect(longueurCleAppareilValide('x'.repeat(257))).toBe(false);
  });
});
