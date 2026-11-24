import { describe, expect, it } from 'vitest';
import { etatReseau } from './etatReseau';
import { versionAffichee } from './versionAffichee';
import { VERSION_PWA } from './versionApplication';

describe('etat du reseau dans l\'en-tete', () => {
  it('hors connexion prime sur tout', () => {
    expect(etatReseau({ enLigne: false, fileActive: true, typeEffectif: '2g' }).niveau).toBe('hors_ligne');
  });
  it('file active : envoi en attente, meme en ligne', () => {
    expect(etatReseau({ enLigne: true, fileActive: true }).libelle).toBe('Envoi en attente');
  });
  it('lent seulement si le navigateur le signale', () => {
    expect(etatReseau({ enLigne: true, fileActive: false, typeEffectif: '2g' }).niveau).toBe('lent');
    expect(etatReseau({ enLigne: true, fileActive: false, economieDonnees: true }).niveau).toBe('lent');
    expect(etatReseau({ enLigne: true, fileActive: false, typeEffectif: '4g' }).niveau).toBe('en_ligne');
    expect(etatReseau({ enLigne: true, fileActive: false }).niveau).toBe('en_ligne');
  });
});

describe('version affichee', () => {
  it('numero et commit de la construction', () => {
    const v = versionAffichee({ commit: 'abc1234', date: '2026-11-24' });
    expect(v.court).toBe(`${VERSION_PWA} · abc1234`);
    expect(v.detail).toBe(`Version ${VERSION_PWA}, construction abc1234 du 24/11/2026`);
  });
  it('construction inconnue : numero seul, rien de suppose', () => {
    const v = versionAffichee({ commit: 'inconnu', date: 'n/a' });
    expect(v.court).toBe(VERSION_PWA);
    expect(v.commit).toBeNull();
    expect(v.date).toBeNull();
    expect(versionAffichee(null).court).toBe(VERSION_PWA);
  });
});
