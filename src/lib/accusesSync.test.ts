import { describe, expect, it } from 'vitest';
import { interpreterAccuse } from './accusesSync';

describe('interpreterAccuse (D-154)', () => {
  it('retire une operation acceptee ou deja recue acceptee', () => {
    expect(interpreterAccuse({ accuse: 'accepte' })).toEqual({ action: 'retirer' });
    expect(interpreterAccuse({ accuse: 'deja_recu', statut_origine: 'accepte' })).toEqual({ action: 'retirer' });
  });

  it('garde un refus ou un conflit avec son motif, sans retrait', () => {
    expect(interpreterAccuse({ accuse: 'refuse', code: 'client_id_conflit', motif: 'deja utilise' }))
      .toEqual({ action: 'garder', status: 'refuse', motif: 'deja utilise' });
    expect(interpreterAccuse({ accuse: 'deja_recu', statut_origine: 'a_arbitrer', motif: 'doublon' }))
      .toEqual({ action: 'garder', status: 'a_arbitrer', motif: 'doublon' });
  });

  it('renvoie une operation sans accuse ou en erreur temporaire', () => {
    expect(interpreterAccuse(undefined).action).toBe('renvoyer');
    expect(interpreterAccuse({ accuse: 'refuse', reessayable: true, motif: 'temporaire' }))
      .toEqual({ action: 'renvoyer', motif: 'temporaire' });
  });
});
