import { describe, expect, it } from 'vitest';
import { etatCompteur, messageCompteurManquant, placerEngin, rangsSansCompteur, uniteCompteur } from './compteurCarburant';

// D-233 : camion scanne place sur la fiche FC, compteur exige, recul signale.

describe('unite du compteur', () => {
  it('heures pour une chargeuse ou une pelle, km sinon', () => {
    expect(uniteCompteur('loader')).toBe('heures');
    expect(uniteCompteur('excavator')).toBe('heures');
    expect(uniteCompteur('tipper')).toBe('km');
    expect(uniteCompteur(null)).toBe('km');
  });
});

describe('placement du camion scanne', () => {
  const e = { id: 'v1', registration: 'RC-1' };
  it('premiere ligne sans engin ni litres', () => {
    const r = placerEngin([{ rang: '1', engin: 'X', litres: '' }, { rang: '2', engin: '', litres: '' }], e);
    expect(r.index).toBe(1);
    expect(r.lignes[1]).toMatchObject({ rang: '2', engin: 'RC-1', vehicle_id: 'v1' });
    expect(r.lignes[0].engin).toBe('X');
  });
  it('ajoute une ligne quand toutes sont remplies', () => {
    const r = placerEngin([{ rang: '1', engin: '', litres: '200' }], e);
    expect(r.index).toBe(1);
    expect(r.lignes[1]).toMatchObject({ rang: '2', engin: 'RC-1', vehicle_id: 'v1' });
  });
});

describe('compteur exige et recul signale', () => {
  it('etat du compteur', () => {
    expect(etatCompteur('', 100)).toBe('absent');
    expect(etatCompteur('12a', null)).toBe('illisible');
    expect(etatCompteur('99', 100)).toBe('recul');
    expect(etatCompteur('100,5', 100)).toBe('ok');
    expect(etatCompteur('5', null)).toBe('ok');
  });
  it('nouvelles lignes remplies sans compteur, jamais les lignes deja saisies', () => {
    const lignes = [
      { rang: '1', engin: 'RC-1', litres: '100', compteur: '' },
      { rang: '2', engin: 'RC-2', litres: '100', compteur: '84000' },
      { rang: '3', engin: '', litres: '', compteur: '' },
      { rang: '4', engin: 'RC-4', litres: '50', compteur: '' },
    ];
    expect(rangsSansCompteur(lignes, [])).toEqual([1, 4]);
    expect(rangsSansCompteur(lignes, [1])).toEqual([4]);
    expect(messageCompteurManquant([1, 4])).toContain('lignes 1, 4');
  });
});
