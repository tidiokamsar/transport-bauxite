import { describe, expect, it } from 'vitest';
import { criticite, etatEcheanceEpi, libelleTypesPoint, pointApplicable, refusPrisePoste, resultatControle, type PointControle, type SaisiePrisePoste } from './hse';

describe('HSE complementaire (D-068)', () => {
  it('echeance EPI : atteinte le jour meme, aucune echeance sans saisie', () => {
    expect(etatEcheanceEpi('2026-11-15', '2026-11-15')).toBe('echue');
    expect(etatEcheanceEpi('2026-12-01', '2026-11-15')).toBe('a_venir');
    expect(etatEcheanceEpi(null, '2026-11-15')).toBeNull();
  });
  it('criticite : produit des cotations saisies, absente si une cotation manque', () => {
    expect(criticite(4, 2)).toBe(8);
    expect(criticite(null, 2)).toBeNull();
  });
});

const points: PointControle[] = [
  { id: 'f', libelle: 'Freins', categorie: 'freinage', bloquant: true, ordre: 1, actif: true },
  { id: 'r', libelle: 'Retroviseurs', categorie: 'securite', bloquant: false, ordre: 2, actif: true },
  { id: 'x', libelle: 'Ancien point', categorie: 'autre', bloquant: true, ordre: 3, actif: false },
];

describe('controle avant depart (D-054)', () => {
  it('attend tous les points actifs', () => {
    expect(resultatControle(points, { f: { resultat: 'conforme', observation: '' } })).toBeNull();
    expect(resultatControle([], {})).toBeNull();
  });

  it('calcule le resultat comme le serveur', () => {
    expect(resultatControle(points, { f: { resultat: 'conforme', observation: '' }, r: { resultat: 'sans_objet', observation: '' } })).toBe('conforme');
    expect(resultatControle(points, { f: { resultat: 'conforme', observation: '' }, r: { resultat: 'non_conforme', observation: 'Fele' } })).toBe('reserves');
    expect(resultatControle(points, { f: { resultat: 'non_conforme', observation: 'Molle' }, r: { resultat: 'conforme', observation: '' } })).toBe('non_conforme');
  });

  it('exige une observation pour une non-conformite', () => {
    expect(resultatControle(points, { f: { resultat: 'non_conforme', observation: ' ' }, r: { resultat: 'conforme', observation: '' } })).toBeNull();
  });
});

describe("Points par type d'engin (D-217)", () => {
  it('point sans type : applicable a tous ; sinon aux seuls types cites', () => {
    expect(pointApplicable({ types_vehicule: null }, 'loader')).toBe(true);
    expect(pointApplicable({ types_vehicule: [] }, null)).toBe(true);
    expect(pointApplicable({ types_vehicule: ['tipper'] }, 'tipper')).toBe(true);
    expect(pointApplicable({ types_vehicule: ['tipper'] }, 'loader')).toBe(false);
    expect(pointApplicable({ types_vehicule: ['tipper'] }, null)).toBe(false);
  });
  it('libelle des types', () => {
    expect(libelleTypesPoint(null, { tipper: 'Benne' })).toBe('Tous les engins');
    expect(libelleTypesPoint(['tipper', 'bus'], { tipper: 'Benne' })).toBe('Benne, bus');
  });
});

describe('prise de poste HSEC 1 (D-279)', () => {
  const base: SaisiePrisePoste = { driver_id: 'd1', alcoolemie: 'realise_negatif', stupefiants: 'non_requis', decision: 'apte', motif_inaptitude: '', chauffeur_remplacant: '' };
  it('accepte une prise de poste apte complete', () => {
    expect(refusPrisePoste(base)).toBeNull();
  });
  it('alcoolemie non realisee ou positive : apte refuse', () => {
    expect(refusPrisePoste({ ...base, alcoolemie: 'non_realise' })).toMatch(/inapte/);
    expect(refusPrisePoste({ ...base, alcoolemie: 'realise_positif' })).toMatch(/inapte/);
  });
  it('stupefiants positifs : apte refuse ; non realise ou non requis ne decide pas seul', () => {
    expect(refusPrisePoste({ ...base, stupefiants: 'realise_positif' })).toMatch(/stupéfiants/);
    expect(refusPrisePoste({ ...base, stupefiants: 'non_realise' })).toBeNull();
  });
  it('inapte : motif exige, remplacant different du chauffeur', () => {
    expect(refusPrisePoste({ ...base, decision: 'inapte' })).toMatch(/Motif/);
    expect(refusPrisePoste({ ...base, decision: 'inapte', motif_inaptitude: 'Refus du test', chauffeur_remplacant: 'd1' })).toMatch(/Remplaçant/);
    expect(refusPrisePoste({ ...base, decision: 'inapte', motif_inaptitude: 'Refus du test', chauffeur_remplacant: 'd2' })).toBeNull();
    expect(refusPrisePoste({ ...base, chauffeur_remplacant: 'd2' })).toMatch(/Remplaçant/);
  });
});
