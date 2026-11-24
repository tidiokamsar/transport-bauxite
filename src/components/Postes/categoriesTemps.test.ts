import { describe, expect, it } from 'vitest';
import { formatHeures, libelleClasse, libelleImputation, parCamion, parClasse, parImputation, type LigneTempsPoste } from './categoriesTemps';

const ligne = (p: Partial<LigneTempsPoste>): LigneTempsPoste => ({
  poste_debut: '2001-03-12T06:00:00Z', poste_fin: '2001-03-12T18:00:00Z', compte_jusqu_a: '2001-03-12T18:00:00Z',
  vehicle_id: 'c1', immatriculation: 'C1', code: null, code_libelle: null, classe: 'non_renseigne', classe_libelle: '',
  imputation: null, heures: 0, part_pct: null, nature: 'non_renseigne', source: '', heures_poste: 12, couverture_pct: 37.5,
  arrets_ouverts: 0, arrets_a_qualifier: 0, fiabilite: 'partielle', periode: '', calcule_le: '', ...p,
});

describe('Temps du poste (D-231)', () => {
  const lignes = [
    ligne({ code: 'PR-RET', classe: 'productif', imputation: 'a_definir', heures: 1 }),
    ligne({ code: 'PR-CHG', classe: 'productif', imputation: 'a_definir', heures: 0.5 }),
    ligne({ code: 'AT-PES', classe: 'attente_productive', imputation: 'cbg', heures: 0.33 }),
    ligne({ code: null, classe: 'non_renseigne', imputation: null, heures: 10.17 }),
    ligne({ vehicle_id: 'c2', immatriculation: 'C2', code: null, heures: 12, couverture_pct: 0 }),
  ];

  it('regroupe par camion dans l\'ordre du serveur', () => {
    const c = parCamion(lignes);
    expect(c.map((x) => x.immatriculation)).toEqual(['C1', 'C2']);
    expect(c[0].lignes).toHaveLength(4);
    expect(c[1].couverture_pct).toBe(0);
  });

  it('somme par classe, non renseigne compris', () => {
    const c = parClasse(parCamion(lignes)[0].lignes);
    expect(c).toEqual([
      { cle: 'productif', libelle: 'Productif', heures: 1.5 },
      { cle: 'attente_productive', libelle: 'Attente dans le cycle', heures: 0.33 },
      { cle: 'non_renseigne', libelle: 'Non renseigné', heures: 10.17 },
    ]);
  });

  it('somme par imputation, sans le temps non renseigne', () => {
    expect(parImputation(lignes)).toEqual([
      { cle: 'a_definir', libelle: 'À définir', heures: 1.5 },
      { cle: 'cbg', libelle: 'CBG', heures: 0.33 },
    ]);
  });

  it('libelles et format', () => {
    expect(libelleClasse('non_classe')).toBe('Code absent du catalogue');
    expect(libelleImputation(null)).toBe('-');
    expect(formatHeures(7.5)).toBe('7 h 30');
    expect(formatHeures(0.17)).toBe('0 h 10');
  });
});
