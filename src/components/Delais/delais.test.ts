import { describe, expect, it } from 'vitest';
import { groupeParFamille, lireHeures, type DelaiFiche } from './delais';
import { actionDePiece } from '../Trips/statutAdministratif';

const ligne = (code: string, etape: string, rang: number, delai: number | null): DelaiFiche =>
  ({ code, nom: `Fiche ${code}`, module: 'trips', etape, rang, cle: `delai_fiche_${code}_${etape}_h`, delai_heures: delai, modifie_le: null });

describe('delais des fiches', () => {
  it('regroupe par famille, ordre du code', () => {
    const g = groupeParFamille([ligne('fr', 'retour', 1, 12), ligne('fc', 'saisie', 2, null), ligne('fr', 'validation', 3, null)]);
    expect(g.map((f) => f.code)).toEqual(['fc', 'fr']);
    expect(g[1].etapes.retour.delai_heures).toBe(12);
    expect(g[1].etapes.validation.delai_heures).toBeNull();
  });

  it('champ vide = aucun delai, jamais de valeur par defaut', () => {
    expect(lireHeures('')).toBeNull();
    expect(lireHeures('   ')).toBeNull();
  });

  it('entier de 1 a 8760 seulement', () => {
    expect(lireHeures('24')).toBe(24);
    expect(lireHeures('8760')).toBe(8760);
    expect(lireHeures('0')).toBe('invalide');
    expect(lireHeures('8761')).toBe('invalide');
    expect(lireHeures('1,5')).toBe('invalide');
    expect(lireHeures('-3')).toBe('invalide');
  });
});

describe('action de chaque piece manquante (en-tete du voyage)', () => {
  const c = { tripId: 't1', vehiculeId: 'v1', ficheId: 'f1' };
  it('lien vers la page qui leve la piece', () => {
    expect(actionDePiece('FR non validée', c)?.lien).toBe('#/fiches/f1');
    expect(actionDePiece('Ticket CBG absent', c)?.lien).toBe('#/tickets-cbg');
    expect(actionDePiece('Distance non validée', c)?.lien).toBe('#/kilometrage');
    expect(actionDePiece('Tare non figée', c)?.lien).toBe('#/vehicles/v1?onglet=tare');
    expect(actionDePiece('Anomalie de pesée ouverte', c)?.lien).toBe('#/tickets-cbg/anomalies');
  });
  it('sans FR connue : file des validations ; sans engin : pas de lien de tare', () => {
    expect(actionDePiece('FR non validée', { tripId: 't1' })?.lien).toBe('#/mes-validations');
    expect(actionDePiece('Tare non figée', { tripId: 't1' })).toBeNull();
    expect(actionDePiece('Texte inconnu', c)).toBeNull();
  });
});
