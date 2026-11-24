import { describe, expect, it } from 'vitest';
import {
  appliquerListe, basculerValeur, clePreferencesListe, ecrirePreferencesListe, lirePreferencesListe, masqueesInitiales, valeursFiltre,
  type ColonneListe, type FiltreListe,
} from './liste';
import { appliquerEtatServeur, type RequetePaginable } from './listeServeur';
import { lireChoixTheme, themeEffectif, themeSuivant, ecrireChoixTheme } from '../../lib/theme';

// Table de donnees avancee (D-252) : filtres a plusieurs valeurs, preferences
// d'affichage par utilisateur, theme.

interface L { id: string; statut: string; site: string }
const lignes: L[] = [
  { id: '1', statut: 'actif', site: 'A' },
  { id: '2', statut: 'suspendu', site: 'A' },
  { id: '3', statut: 'retire', site: 'B' },
  { id: '4', statut: 'actif', site: 'B' },
];
const colonnes: ColonneListe<L>[] = [
  { id: 'id', libelle: 'N°', valeur: (l) => l.id },
  { id: 'statut', libelle: 'Statut', valeur: (l) => l.statut },
  { id: 'site', libelle: 'Site', valeur: (l) => l.site, masquee: true },
];
const filtres: FiltreListe<L>[] = [
  { id: 'statut', libelle: 'Statut', options: [], correspond: (l, v) => l.statut === v },
  { id: 'site', libelle: 'Site', options: [], correspond: (l, v) => l.site === v },
];

const memoire = () => {
  const m = new Map<string, string>();
  return { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => { m.set(k, v); } };
};

describe('filtres multicriteres (D-252)', () => {
  it('valeurs jointes par |, ajout et retrait', () => {
    expect(valeursFiltre(undefined)).toEqual([]);
    expect(valeursFiltre('actif|suspendu')).toEqual(['actif', 'suspendu']);
    expect(basculerValeur('', 'actif')).toBe('actif');
    expect(basculerValeur('actif', 'suspendu')).toBe('actif|suspendu');
    expect(basculerValeur('actif|suspendu', 'actif')).toBe('suspendu');
    expect(basculerValeur('actif', 'actif')).toBe('');
  });

  it('« ou » dans un filtre, « et » entre filtres', () => {
    const ou = appliquerListe(lignes, { recherche: '', filtres: { statut: 'actif|suspendu' }, tri: null, sens: 'asc' }, { colonnes, filtres });
    expect(ou.map((l) => l.id)).toEqual(['1', '2', '4']);
    const et = appliquerListe(lignes, { recherche: '', filtres: { statut: 'actif|suspendu', site: 'B' }, tri: null, sens: 'asc' }, { colonnes, filtres });
    expect(et.map((l) => l.id)).toEqual(['4']);
  });

  it('cote serveur : in.() entre guillemets pour plusieurs valeurs, eq pour une seule', () => {
    const appels: string[] = [];
    const q: RequetePaginable<L> = {
      or: (f) => { appels.push(`or:${f}`); return q; },
      eq: (c, v) => { appels.push(`eq:${c}=${v}`); return q; },
      order: () => q,
      range: () => q,
      then: (r) => Promise.resolve({ data: [], error: null }).then(r),
    };
    appliquerEtatServeur(q, { recherche: '', filtres: { statut: 'actif|sus"pendu', site: 'A' }, tri: null, sens: 'asc', page: 1, taille: 25 },
      { filtres: [{ id: 'statut', champ: 'status' }, { id: 'site', champ: 'site_id' }] });
    expect(appels).toEqual(['or:status.in.("actif","sus\\"pendu")', 'eq:site_id=A']);
  });
});

describe('preferences de liste par utilisateur (D-252)', () => {
  it('cle propre a l\'utilisateur et a l\'ecran', () => {
    expect(clePreferencesListe('u1', 'vehicles')).toBe('sigtb.liste.u1.vehicles');
    expect(clePreferencesListe(null, 'vehicles')).toBe('sigtb.liste.anonyme.vehicles');
  });

  it('aller-retour, et valeurs par defaut si le stockage est vide, illisible ou refuse', () => {
    const s = memoire();
    ecrirePreferencesListe('k', { masquees: ['site'], densite: 'compacte' }, s);
    expect(lirePreferencesListe('k', s)).toEqual({ masquees: ['site'], densite: 'compacte' });
    expect(lirePreferencesListe('absent', s)).toEqual({});
    s.setItem('mauvais', '{pas du json');
    expect(lirePreferencesListe('mauvais', s)).toEqual({});
    s.setItem('etrange', JSON.stringify({ masquees: [1, 'x'], densite: 'enorme' }));
    expect(lirePreferencesListe('etrange', s)).toEqual({ masquees: ['x'] });
    const refuse = { getItem: () => { throw new Error('SecurityError'); }, setItem: () => { throw new Error('QuotaExceeded'); } };
    expect(lirePreferencesListe('k', refuse)).toEqual({});
    expect(() => ecrirePreferencesListe('k', {}, refuse)).not.toThrow();
  });

  it('colonnes masquees : defaut du module, sinon preference sans la premiere colonne ni colonne disparue', () => {
    expect([...masqueesInitiales(colonnes, {})]).toEqual(['site']);
    expect([...masqueesInitiales(colonnes, { masquees: ['id', 'statut', 'ancienne'] })]).toEqual(['statut']);
    expect([...masqueesInitiales(colonnes, { masquees: [] })]).toEqual([]);
  });
});

describe('theme (D-252)', () => {
  it('Systeme suit l\'appareil ; Clair et Sombre l\'emportent', () => {
    expect(themeEffectif('systeme', true)).toBe('sombre');
    expect(themeEffectif('systeme', false)).toBe('clair');
    expect(themeEffectif('clair', true)).toBe('clair');
    expect(themeEffectif('sombre', false)).toBe('sombre');
  });
  it('bascule Systeme, Clair, Sombre, puis Systeme', () => {
    expect(themeSuivant('systeme')).toBe('clair');
    expect(themeSuivant('clair')).toBe('sombre');
    expect(themeSuivant('sombre')).toBe('systeme');
  });
  it('choix garde ; stockage indisponible ou valeur inconnue = Systeme', () => {
    const s = memoire();
    expect(lireChoixTheme(s)).toBe('systeme');
    ecrireChoixTheme('sombre', s);
    expect(lireChoixTheme(s)).toBe('sombre');
    s.setItem('sigtb.theme', 'violet');
    expect(lireChoixTheme(s)).toBe('systeme');
    expect(lireChoixTheme({ getItem: () => { throw new Error('bloque'); } })).toBe('systeme');
  });
});
