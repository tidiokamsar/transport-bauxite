import { describe, expect, it } from 'vitest';
import {
  IMPUTATIONS, IMPUTATIONS_INTERVENTION_LOUEUR, IMPUTATIONS_ORDRE, OPTIONS_IMPUTATION, actionImmobilisationInterdite, bornesMois, disponibilite, erreursDeclaration,
  estImputation, formatDuree, heuresArret, heuresDansPeriode, heuresParEngin, libelleImputation, loueurPeutIntervenir, motifSansInterventionLoueur, teinteImputation,
  totalParImputation, type Immobilisation,
} from './immobilisations';

const h = (jour: number, heure: number) => new Date(2026, 10, jour, heure);
const immo = (debut: Date, fin: Date | null, imputation: Immobilisation['imputation'], statut: Immobilisation['statut'] = fin ? 'cloturee' : 'ouverte'): Immobilisation => ({
  id: `${debut.getTime()}`, vehicle_id: 'v', debut: debut.toISOString(), fin: fin?.toISOString() ?? null,
  cause: 'panne', imputation, description: 'x', reference_loueur: null, statut,
});

describe('immobilisations', () => {
  const { du, au } = bornesMois('2026-11');

  it('bornes du mois', () => {
    expect(du).toEqual(new Date(2026, 10, 1));
    expect(au).toEqual(new Date(2026, 11, 1));
  });

  it('heures bornees a la periode ; ouverte jusqu\'a maintenant', () => {
    expect(heuresDansPeriode(immo(new Date(2026, 9, 31, 20), h(1, 4), 'loueur'), du, au, h(10, 12))).toBe(4);
    expect(heuresDansPeriode(immo(h(10, 2), null, 'loueur'), du, au, h(10, 12))).toBe(10);
    expect(heuresDansPeriode(immo(h(10, 2), null, 'loueur'), du, au, h(9, 12))).toBe(0);
  });

  it('totaux par imputation, annulees exclues', () => {
    const liste = [
      immo(h(2, 6), h(2, 18), 'loueur'),
      immo(h(3, 6), h(3, 9), 'exploitant'),
      immo(h(4, 6), h(4, 9), 'loueur', 'annulee'),
      immo(h(10, 10), null, 'a_determiner'),
    ];
    expect(totalParImputation(liste, du, au, h(10, 12))).toEqual({ loueur: 12, exploitant: 3, cbg: 0, partagee: 0, a_determiner: 2 });
  });

  it('D-278 : totaux sur les cinq imputations, sans NaN, valeur inconnue ecartee', () => {
    const liste = [
      immo(h(2, 6), h(2, 18), 'loueur'),
      immo(h(3, 6), h(3, 9), 'exploitant'),
      immo(h(5, 0), h(5, 4), 'cbg'),
      immo(h(6, 0), h(6, 5), 'partagee'),
      immo(h(10, 10), null, 'a_determiner'),
      { ...immo(h(7, 0), h(7, 1), 'loueur'), imputation: 'inconnue' as Immobilisation['imputation'] },
    ];
    const t = totalParImputation(liste, du, au, h(10, 12));
    expect(t).toEqual({ loueur: 12, exploitant: 3, cbg: 4, partagee: 5, a_determiner: 2 });
    expect(Object.values(t).every(Number.isFinite)).toBe(true);
    // Disponibilite : toutes les heures d'arret comptent, CBG, partagees et valeur inconnue comprises (jamais surestimee).
    expect(heuresArret(liste, du, au, h(10, 12))).toBe(27);
    expect(heuresArret([immo(h(4, 6), h(4, 9), 'cbg', 'annulee')], du, au, h(10, 12))).toBe(0);
  });

  it('D-278 : heures par engin et par imputation', () => {
    const liste = [
      { ...immo(h(5, 0), h(5, 4), 'cbg'), vehicle_id: 'a' },
      { ...immo(h(6, 0), h(6, 5), 'partagee'), vehicle_id: 'a' },
      { ...immo(h(6, 0), h(6, 2), 'loueur'), vehicle_id: 'b' },
      { ...immo(h(7, 0), h(7, 2), 'loueur', 'annulee'), vehicle_id: 'b' },
    ];
    const p = heuresParEngin(liste, du, au, h(10, 12));
    expect(p.get('a')).toEqual({ loueur: 0, exploitant: 0, cbg: 4, partagee: 5, a_determiner: 0 });
    expect(p.get('b')).toEqual({ loueur: 2, exploitant: 0, cbg: 0, partagee: 0, a_determiner: 0 });
  });

  it('compte une seule fois deux arrêts simultanés du même engin', () => {
    const liste = [
      immo(h(3, 6), h(3, 12), 'loueur'),
      immo(h(3, 9), h(3, 15), 'exploitant'),
      { ...immo(h(3, 9), h(3, 11), 'loueur'), vehicle_id: 'autre' },
    ];
    expect(heuresArret(liste, du, au, h(4, 0))).toBe(11);
  });

  it('disponibilite de la flotte sur les heures ecoulees', () => {
    // 2 engins, 24 h ecoulees, 12 h d'immobilisation : 75 %
    expect(disponibilite(12, 2, h(1, 0), h(30, 0), h(2, 0))).toBe(75);
    expect(disponibilite(12, 0, h(1, 0), h(30, 0), h(2, 0))).toBeNull();
    expect(disponibilite(0, 2, h(5, 0), h(30, 0), h(2, 0))).toBeNull();
  });

  it('format des durees', () => {
    expect(formatDuree(0.75)).toBe('45 min');
    expect(formatDuree(5 + 1 / 3)).toBe('5 h 20');
    expect(formatDuree(6)).toBe('6 h');
    expect(formatDuree(76)).toBe('3 j 4 h');
    expect(formatDuree(48)).toBe('2 j');
  });
});

describe('imputations (D-278)', () => {
  it('cinq valeurs, libelles du gabarit FIMM v4 et formes courtes', () => {
    expect(IMPUTATIONS_ORDRE).toEqual(['loueur', 'exploitant', 'cbg', 'partagee', 'a_determiner']);
    expect(IMPUTATIONS.cbg).toMatchObject({ libelle: 'CBG (client)', court: 'CBG' });
    expect(IMPUTATIONS.partagee).toMatchObject({ libelle: 'Partagée (part à arbitrer au rapprochement)', court: 'Partagée' });
    expect(IMPUTATIONS.loueur.libelle).toBe('Neemba (loueur)');
    expect(IMPUTATIONS.exploitant.libelle).toBe('KOGON (exploitant)');
    expect(OPTIONS_IMPUTATION.map(([k]) => k)).toEqual(IMPUTATIONS_ORDRE);
    expect(libelleImputation('cbg')).toBe('CBG (client)');
    expect(libelleImputation('partagee', 'court')).toBe('Partagée');
    expect(libelleImputation('autre_code')).toBe('autre_code');
    expect(teinteImputation('autre_code')).toBe('gris');
    expect(estImputation('cbg')).toBe(true);
    expect(estImputation('toString')).toBe(false);
  });

  it('le loueur peut intervenir : loueur, partagee, a determiner ; jamais exploitant ni CBG', () => {
    expect([...IMPUTATIONS_INTERVENTION_LOUEUR]).toEqual(['loueur', 'partagee', 'a_determiner']);
    expect(IMPUTATIONS_ORDRE.filter(loueurPeutIntervenir)).toEqual(['loueur', 'partagee', 'a_determiner']);
    expect(loueurPeutIntervenir('exploitant')).toBe(false);
    expect(loueurPeutIntervenir('cbg')).toBe(false);
    expect(loueurPeutIntervenir('inconnue')).toBe(false);
    expect(motifSansInterventionLoueur('partagee')).toBeNull();
    expect(motifSansInterventionLoueur('cbg')).toBe('Immobilisation imputée à CBG : pas d\'intervention Neemba.');
    expect(motifSansInterventionLoueur('exploitant')).toBe('Immobilisation imputée à l\'exploitant : pas d\'intervention Neemba.');
  });
});

describe('immobilisations : pages (D-090)', () => {
  it('cloture refusee si une intervention du loueur est en cours', () => {
    expect(actionImmobilisationInterdite('cloturer', 'ouverte', true, false)).toBeNull();
    expect(actionImmobilisationInterdite('cloturer', 'ouverte', true, true)).toMatch(/remise en service/);
    expect(actionImmobilisationInterdite('cloturer', 'cloturee', true, false)).toMatch(/déjà clôturée/);
    expect(actionImmobilisationInterdite('corriger', 'cloturee', true, false)).toBeNull();
    expect(actionImmobilisationInterdite('annuler', 'annulee', true, false)).toMatch(/annulée/);
    expect(actionImmobilisationInterdite('annuler', 'ouverte', false, false)).toMatch(/Droit/);
  });

  it('declaration : imputation sans valeur par defaut, debut non futur', () => {
    const base = { engin: 'v1', debut: '2026-11-10T08:00', cause: 'panne', imputation: 'loueur', description: 'Fuite', reference: '' };
    expect(erreursDeclaration(base, new Date(2026, 10, 10, 12))).toEqual([]);
    expect(erreursDeclaration({ ...base, imputation: '' }, new Date(2026, 10, 10, 12))).toContain('Imputation requise (aucune valeur par défaut).');
    expect(erreursDeclaration(base, new Date(2026, 10, 10, 7)).join()).toMatch(/futur/);
  });
});
