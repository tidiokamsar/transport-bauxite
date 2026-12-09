import { describe, expect, it } from 'vitest';
import { etatLigne, indicateursPesee, lendemain, libelleEtat, moisDe, type LignePesee } from './peseeEnsemble';

const l = (id: string, p: Partial<LignePesee>): LignePesee => ({
  id, ticket: null, date_cbg: '2026-12-01', immatriculation_cbg: null, releve_id: 'r1', trip_id: null,
  net_cbg: null, net_kogon: null, ecart_t: null, classes: ['concordant'], ...p,
});

describe('vue d\'ensemble de la pesee CBG (R7-1)', () => {
  it('etat : conforme seulement si toutes les classes concordent ; fiche KOGON seule a part', () => {
    expect(etatLigne(l('a', { classes: ['concordant'] }))).toBe('conforme');
    expect(etatLigne(l('b', { classes: ['concordant_avec_reserve'] }))).toBe('a_traiter');
    expect(etatLigne(l('c', { classes: ['ecart_poids', 'concordant'] }))).toBe('a_traiter');
    expect(etatLigne(l('d', { classes: ['fiche_sans_ticket'] }))).toBe('fiche_seule');
    expect(libelleEtat(l('e', { classes: ['concordant', 'ticket_duplique'] }))).toBe('Ticket dupliqué');
  });

  it('tonnage officiel : net CBG seulement, un ticket une fois, releves annules exclus, jamais 0 sans donnees', () => {
    const lignes = [
      l('1', { ticket: 'T-1', net_cbg: 40, net_kogon: 39 }),
      l('2', { ticket: ' t-1 ', net_cbg: 40, classes: ['ticket_duplique'], releve_id: 'r2' }),
      l('3', { ticket: 'T-2', net_cbg: 38.5, classes: ['ecart_poids'] }),
      l('4', { ticket: null, net_kogon: 41, classes: ['fiche_sans_ticket'] }),
      l('5', { ticket: 'T-3', net_cbg: 50, releve_id: 'annule' }),
    ];
    expect(indicateursPesee(lignes, new Set(['annule']))).toEqual({ tickets: 2, tonnage: 78.5, conformes: 1, aTraiter: 2 });
    expect(indicateursPesee([l('x', { classes: ['fiche_sans_ticket'] })]).tonnage).toBeNull();
    expect(indicateursPesee([])).toEqual({ tickets: 0, tonnage: null, conformes: 0, aTraiter: 0 });
  });

  it('periode par defaut : le mois civil du jour', () => {
    expect(moisDe(new Date(2026, 11, 8))).toEqual({ du: '2026-12-01', au: '2026-12-31' });
    expect(moisDe(new Date(2027, 1, 3))).toEqual({ du: '2027-02-01', au: '2027-02-28' });
  });
});

describe('lendemain (R7-1, borne exclusive de la periode)', () => {
  it('passe au jour suivant, y compris en fin de mois et d annee', () => {
    expect(lendemain('2026-10-31')).toBe('2026-11-01');
    expect(lendemain('2026-12-31')).toBe('2027-01-01');
    expect(lendemain('2028-02-28')).toBe('2028-02-29');
  });
});
