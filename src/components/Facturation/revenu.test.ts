import { describe, expect, it } from 'vitest';
import { moisCourant, totauxParDevise, type LigneManque, type LigneRevenu } from './revenu';

const r = (x: Partial<LigneRevenu>): LigneRevenu => ({ site_id: 's', jour: '2026-12-01', shift_id: null, devise: 'USD', voyages: 1, voyages_admis: 1, tonnes_admissibles: 40, revenu_admis: 400, voyages_admis_sans_tarif: 0, voyages_admis_tarif_non_lisible: 0, tarif_lisible: true, ...x });
const m = (x: Partial<LigneManque>): LigneManque => ({ trip_id: 't', reference: 'V1', jour: '2026-12-01', site_id: 's', shift_id: null, devise: 'USD', motif: 'ecart_tonnage', motif_decision: null, net_cbg_tonnes: 42, tonnes_admissibles: 40, tonnes_non_admises: 2, prix_tonne: 10, potentiel: 420, revenu_admis: 400, manque_a_gagner: 20, tarif_lisible: true, ...x });

describe('revenu admis et manque a gagner (D-280)', () => {
  it('additionne par devise, jamais entre devises', () => {
    const t = totauxParDevise([r({}), r({ devise: 'GNF', revenu_admis: 5000 }), r({ revenu_admis: 100 })], []);
    expect(t.map((x) => [x.devise, x.revenuAdmis, x.voyages])).toEqual([['GNF', 5000, 1], ['USD', 500, 2]]);
  });

  it('un montant absent reste absent (jamais 0) ; voyages sans tarif comptes a part', () => {
    const t = totauxParDevise([r({ revenu_admis: null, voyages_admis_sans_tarif: 1 })], [m({ motif: 'exclu', prix_tonne: null, manque_a_gagner: null })]);
    expect(t[0].revenuAdmis).toBeNull();
    expect(t[0].sansTarif).toBe(1);
    expect(t[0].manque.exclu).toEqual({ voyages: 1, tonnes: 2, montant: null, sansTarif: 1, tarifNonLisible: 0 });
  });

  it("tarif non lisible (droits sans le module contrats) distinct de « sans tarif »", () => {
    const t = totauxParDevise([r({ devise: null, revenu_admis: null, voyages_admis_tarif_non_lisible: 1, tarif_lisible: false })],
      [m({ devise: null, prix_tonne: null, manque_a_gagner: null, tarif_lisible: false })]);
    expect(t[0].sansTarif).toBe(0);
    expect(t[0].tarifNonLisible).toBe(1);
    expect(t[0].manque.ecart_tonnage).toEqual({ voyages: 1, tonnes: 2, montant: null, sansTarif: 0, tarifNonLisible: 1 });
  });

  it('manque par motif ; devise inconnue isolee', () => {
    const t = totauxParDevise([], [m({}), m({ motif: 'non_rapproche', manque_a_gagner: 30 }), m({ devise: null })]);
    expect(t.map((x) => x.devise)).toEqual(['(devise inconnue)', 'USD']);
    const usd = t[1];
    expect(usd.manque.ecart_tonnage.montant).toBe(20);
    expect(usd.manque.non_rapproche.montant).toBe(30);
  });

  it('mois courant', () => {
    expect(moisCourant(new Date('2026-02-14T10:00:00Z'))).toEqual({ du: '2026-02-01', au: '2026-02-28' });
  });
});
