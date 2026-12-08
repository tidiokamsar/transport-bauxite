import { describe, expect, it } from 'vitest';
import { lignesTarifs, prixMoyenCarburant } from './tarifsCouts';
import type { Contrat, Tarif, Version } from './types';

const c = (x: Partial<Contrat>): Contrat => ({ id: 'c1', reference: 'CBG-1', intitule: 'Transport', nature: 'client', contrepartie: 'CBG', devise: 'GNF',
  date_debut: '2026-01-01', date_fin: null, statut: 'actif', delai_paiement_jours: null, description: null, ...x });
const v = (x: Partial<Version>): Version => ({ id: 'v0', contrat_id: 'c1', numero: 0, intitule: 'Initial', date_effet: '2026-01-01', date_signature: null, resume: null, document_ref: null, ...x });
const t = (x: Partial<Tarif>): Tarif => ({ id: 't0', version_id: 'v0', libelle: 'Tonne admise', unite: 'tonne', prix: 100, categorie_materiel: null, engin: null, conditions: null, ordre: 1, ...x });

describe('tarifs et couts (kit 08)', () => {
  it("le tarif en vigueur est celui de la derniere version effective ; l'ancien reste affiche", () => {
    const lignes = lignesTarifs([c({})], [v({}), v({ id: 'v1', numero: 1, date_effet: '2026-06-01' })],
      [t({}), t({ id: 't1', version_id: 'v1', prix: 120 })], '2026-07-01');
    expect(lignes.map((l) => [l.tarif.prix, l.enVigueur])).toEqual([[120, true], [100, false]]);
    expect(lignesTarifs([c({})], [v({}), v({ id: 'v1', numero: 1, date_effet: '2026-06-01' })],
      [t({}), t({ id: 't1', version_id: 'v1', prix: 120 })], '2026-05-01').find((l) => l.enVigueur)?.tarif.prix).toBe(100);
  });

  it('revenu (client) avant cout (location) ; brouillon exclu', () => {
    const lignes = lignesTarifs([c({ id: 'n', reference: 'NEEMBA', nature: 'location' }), c({}), c({ id: 'b', statut: 'brouillon' })],
      [v({}), v({ id: 'vn', contrat_id: 'n' }), v({ id: 'vb', contrat_id: 'b' })],
      [t({}), t({ id: 'tn', version_id: 'vn', unite: 'km' }), t({ id: 'tb', version_id: 'vb' })], '2026-07-01');
    expect(lignes.map((l) => [l.contrat.reference, l.nature])).toEqual([['CBG-1', 'revenu'], ['NEEMBA', 'cout']]);
  });

  it('prix moyen pondere du litre, par devise, livraisons incompletes ignorees', () => {
    expect(prixMoyenCarburant([
      { date_livraison: '2026-12-01', prix_litre: 10, volume_litres: 100, devise: 'GNF' },
      { date_livraison: '2026-12-02', prix_litre: 20, volume_litres: 300, devise: 'GNF' },
      { date_livraison: '2026-12-03', prix_litre: null, volume_litres: 300, devise: 'GNF' },
    ])).toEqual([{ devise: 'GNF', prix: 17.5, litres: 400, livraisons: 2 }]);
    expect(prixMoyenCarburant([])).toEqual([]);
    // Sans devise (anterieure a D-237) : jamais valorisee.
    expect(prixMoyenCarburant([{ date_livraison: '2026-12-01', prix_litre: 10, volume_litres: 100, devise: null }])).toEqual([]);
  });
});
