import { describe, expect, it } from 'vitest';
import { afficher, afficherIntervalle, lignesDe, normaliserEnveloppe, normaliserOptimise } from './previsions';

const enveloppe = {
  code: 'production', libelle: 'Production prevue (7 jours)', mode: 'reel', etiquette: 'REEL',
  periode: { debut: '2026-11-01', fin: '2026-11-28' }, source: 'trips', calcule_le: '2026-11-29T06:00:00Z',
  seuil: { requis: 14, observe: 3, unite: 'jours', atteint: false },
  message: 'Donnees insuffisantes (3 jours sur 14 requis)',
  lignes: [{ shift: 'Jour', tonnes_par_jour: null }], limites: ['a', 2],
};

describe('previsions D-244', () => {
  it('lit une enveloppe et garde le message de seuil', () => {
    const e = normaliserEnveloppe(enveloppe);
    expect(e?.seuil.atteint).toBe(false);
    expect(e?.message).toBe('Donnees insuffisantes (3 jours sur 14 requis)');
    expect(e?.limites).toEqual(['a']);
    expect(lignesDe(e)).toHaveLength(1);
  });

  it('refuse une forme inattendue sans planter', () => {
    expect(normaliserEnveloppe(null)).toBeNull();
    expect(normaliserEnveloppe({ code: 'x' })).toBeNull();
    expect(normaliserOptimise({ propositions: 'x' })).toBeNull();
  });

  it('lit les sous-listes (cuves, engins)', () => {
    const e = normaliserEnveloppe({ ...enveloppe, lignes: { cuves: [{ cuve: 'C1' }], engins: 'x' } });
    expect(lignesDe(e, 'cuves')).toHaveLength(1);
    expect(lignesDe(e, 'engins')).toHaveLength(0);
  });

  it('une valeur absente n est jamais affichee comme 0', () => {
    expect(afficher(null, 't')).toBe('non publié');
    expect(afficher(0, 't')).toBe('0 t');
    expect(afficherIntervalle([1, null])).toBe('—');
  });

  it('lit une proposition optimisee et son etiquette', () => {
    const r = normaliserOptimise({
      etiquette: 'EXEMPLE', journalise: true, parametres: { poids_attente: 60, poids_equilibre: 40, a_confirmer: true },
      propositions: [{ trip_id: 't1', reference: 'V-1', camion: 'C1', chauffeur: 'A', cout: 0.2, identique_recommandation: false,
        recommandation: { camion: 'C2', chauffeur: 'B' } }, { reference: 'sans id' }],
      sans_proposition: [{ reference: 'V-2', raison: 'aucun camion' }],
      comparaison: { recommandation: { km_approche_connus: 12 }, optimisee: { km_approche_connus: 8 } },
    });
    expect(r?.etiquette).toBe('EXEMPLE');
    expect(r?.propositions).toHaveLength(1);
    expect(r?.propositions[0].recommandation.camion).toBe('C2');
    expect(r?.poidsAConfirmer).toBe(true);
    expect(r?.comparaison.optimisee.km_approche_connus).toBe(8);
  });
});
