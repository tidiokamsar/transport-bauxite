import { describe, expect, it } from 'vitest';
import { ETATS_PLAN, compterEtats, type EtatPlan } from './rapportsAProduire';

describe('compterEtats (D-251)', () => {
  it('compte par etat, a generer en premier, etats absents omis', () => {
    const lignes = (['genere', 'a_generer', 'sans_donnees', 'a_generer'] as EtatPlan[]).map((etat) => ({ etat }));
    expect(compterEtats(lignes)).toEqual([
      { etat: 'a_generer', nombre: 2 }, { etat: 'genere', nombre: 1 }, { etat: 'sans_donnees', nombre: 1 },
    ]);
  });
  it('aucune ligne : aucune synthese', () => {
    expect(compterEtats([])).toEqual([]);
  });
  it('chaque etat du serveur a un libelle', () => {
    for (const e of ['genere', 'a_generer', 'en_cours', 'a_venir', 'sans_donnees', 'non_visible', 'reserve'] as EtatPlan[]) {
      expect(ETATS_PLAN[e].texte).not.toBe('');
    }
  });
});
