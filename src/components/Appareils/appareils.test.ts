import { describe, expect, it } from 'vitest';
import { REQUETE_REVOQUES, libelleReenregistrement, refusReenregistrement } from './appareils';
import { etatDepuisRequete } from '../ui/liste';

// Reenregistrement d'un appareil (D-220) : miroir des refus
// d'appareil_creer_invitation avec p_appareil (suspendu, remplace).

describe('refusReenregistrement', () => {
  it.each(['revoque', 'en_attente', 'actif'])('permis pour %s', (s) => {
    expect(refusReenregistrement(s)).toBeNull();
  });
  it('suspendu : refuse, renvoie vers la reactivation', () => {
    expect(refusReenregistrement('suspendu')).toMatch(/Réactivez-le d'abord/);
  });
  it('remplace : refuse, definitif', () => {
    expect(refusReenregistrement('remplace')).toMatch(/définitif/);
  });
  it('statut inconnu : non propose', () => {
    expect(refusReenregistrement('autre')).toMatch(/inconnu/);
  });
});

describe('libelleReenregistrement', () => {
  const ap = { identifiant_materiel: 'abc123' };
  it('reprend le libelle de la derniere invitation', () => {
    expect(libelleReenregistrement(ap, ' Tidiane portable ')).toBe('Tidiane portable');
  });
  it('a defaut, l\'identifiant materiel', () => {
    expect(libelleReenregistrement(ap, null)).toBe('abc123');
    expect(libelleReenregistrement(ap, '  ')).toBe('abc123');
  });
});

describe('REQUETE_REVOQUES', () => {
  it('filtre la liste des appareils sur le statut revoque', () => {
    expect(etatDepuisRequete(REQUETE_REVOQUES).filtres).toEqual({ statut: 'revoque' });
  });
});
