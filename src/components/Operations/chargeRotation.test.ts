import { describe, expect, it } from 'vitest';
import { formatEcart, formatTaux, lireChargeSaisie, motifValide, sensEcart } from './chargeRotation';
import { libelleMessage, messageCodeValide } from '../Trips/messagesChauffeur';

describe('charge par rotation (D-234)', () => {
  it('ecart signe, absent = null', () => {
    expect(formatEcart(-2)).toMatch(/^-2,00\s?t$/);
    expect(formatEcart(1.5)).toMatch(/^\+1,50\s?t$/);
    expect(formatEcart(null)).toBeNull();
    expect(formatEcart(undefined)).toBeNull();
  });
  it('taux en pourcentage, absent = null', () => {
    expect(formatTaux(95)).toMatch(/^95,0\s?%$/);
    expect(formatTaux(null)).toBeNull();
  });
  it('sens sans seuil invente', () => {
    expect(sensEcart(-0.01)).toBe('sous');
    expect(sensEcart(0)).toBe('egal');
    expect(sensEcart(3)).toBe('sur');
    expect(sensEcart(null)).toBeNull();
  });
  it('saisie de la charge cible : positive, inferieure a 1000, aucune valeur par defaut', () => {
    expect(lireChargeSaisie('40')).toBe(40);
    expect(lireChargeSaisie('38,5')).toBe(38.5);
    expect(lireChargeSaisie('')).toBeNull();
    expect(lireChargeSaisie('0')).toBeNull();
    expect(lireChargeSaisie('1000')).toBeNull();
    expect(lireChargeSaisie('abc')).toBeNull();
  });
  it('motif de 5 a 500 caracteres', () => {
    expect(motifValide('abc')).toBe(false);
    expect(motifValide('Fiche constructeur')).toBe(true);
  });
});

describe('messages courts du chauffeur (D-234)', () => {
  it('code du catalogue', () => {
    expect(messageCodeValide('file_pesee')).toBe(true);
    expect(messageCodeValide('Mauvais Code')).toBe(false);
    expect(messageCodeValide('a')).toBe(false);
  });
  it('libelle fige dans l\'evenement, sinon le code', () => {
    expect(libelleMessage({ code: 'j_arrive', libelle: "J'arrive" })).toBe("J'arrive");
    expect(libelleMessage({ code: 'j_arrive' })).toBe('j_arrive');
    expect(libelleMessage(null)).toBe('Message sans libellé');
  });
});
