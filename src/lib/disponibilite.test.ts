import { describe, expect, it } from 'vitest';
import { bornesJours, parCategorie, syntheseDisponibilite, texteCout, type LigneCout, type LigneDisponibilite } from './disponibilite';

const ligne = (p: Partial<LigneDisponibilite>): LigneDisponibilite => ({
  vehicle_id: 'v', registration: 'E', categorie: 'loader', postes: 1, heures_requises: 12,
  heures_arret_technique: 0, heures_arret_non_technique: 0, heures_arret_non_classees: 0, arrets_non_classes: 0,
  heures_arret_total: 0, heures_arret_loueur: 0, dm_pct: 100, do_pct: 100, indisponibilite_loueur_pct: 0,
  pointages: 0, heures_marche: null, utilisation_pct: null, pannes: 0, mtbf_heures: null, arrets_techniques_clos: 0,
  mttr_heures: null, causes_non_classees: [], fiabilite: 'mesure', raison: null, periode: '', source: '', calcule_le: '',
  heures_arret_cbg: 0, heures_arret_partagee: 0, ...p,
});

describe('syntheseDisponibilite', () => {
  it('recalcule les taux sur les sommes d\'heures, pas en moyenne de taux', () => {
    const s = syntheseDisponibilite([
      ligne({ heures_requises: 12, heures_arret_technique: 2, heures_arret_total: 3, heures_arret_loueur: 2 }),
      ligne({ heures_requises: 36, heures_arret_technique: 0, heures_arret_total: 0 }),
    ]);
    expect(s.dm).toBe(95.8);
    expect(s.do).toBe(93.8);
    expect(s.loueur).toBe(4.2);
  });
  it('sans heures requises : NULL, jamais 100 %', () => {
    const s = syntheseDisponibilite([ligne({ heures_requises: null, heures_arret_technique: null, heures_arret_total: null })]);
    expect(s.dm).toBeNull();
    expect(s.do).toBeNull();
    expect(s.enginsAvecPostes).toBe(0);
  });
  it('arrets non lisibles : engin exclu des taux, jamais 100 %', () => {
    const s = syntheseDisponibilite([ligne({ heures_requises: 12, heures_arret_technique: null, heures_arret_total: null, heures_arret_loueur: null, dm_pct: null, do_pct: null })]);
    expect(s.dm).toBeNull();
    expect(s.enginsAvecPostes).toBe(0);
  });
  it('D-278 : heures CBG et partagees a part, ni dans la part loueur ni ajoutees a la DO', () => {
    const s = syntheseDisponibilite([
      ligne({ heures_requises: 12, heures_arret_technique: 2, heures_arret_total: 6, heures_arret_loueur: 2, heures_arret_cbg: 1, heures_arret_partagee: 3 }),
      ligne({ heures_requises: 12, heures_arret_total: 0, heures_arret_cbg: 0, heures_arret_partagee: 0.5 }),
    ]);
    expect(s.loueur).toBe(8.3);
    expect(s.do).toBe(75);
    expect(s.cbg).toBe(1);
    expect(s.partagee).toBe(3.5);
  });
  it('D-278 : colonnes absentes (serveur anterieur) ou non lisibles : null, jamais 0', () => {
    const absente = { ...ligne({}), heures_arret_cbg: undefined, heures_arret_partagee: undefined } as unknown as LigneDisponibilite;
    expect(syntheseDisponibilite([absente])).toMatchObject({ cbg: null, partagee: null });
    expect(syntheseDisponibilite([ligne({ heures_arret_total: null, heures_arret_cbg: null, heures_arret_partagee: null })])).toMatchObject({ cbg: null, partagee: null });
  });
  it('MTBF sur les engins pointes seulement ; MTTR pondere par arret clos', () => {
    const s = syntheseDisponibilite([
      ligne({ heures_marche: 8, pannes: 2, arrets_techniques_clos: 2, mttr_heures: 1.5 }),
      ligne({ heures_marche: null, pannes: 3, arrets_techniques_clos: 1, mttr_heures: 6 }),
    ]);
    expect(s.mtbf).toBe(4);
    expect(s.mttr).toBe(3);
    expect(s.pannes).toBe(5);
  });
  it('sans pointage : heures de marche et MTBF NULL', () => {
    const s = syntheseDisponibilite([ligne({ pannes: 1 })]);
    expect(s.heuresMarche).toBeNull();
    expect(s.mtbf).toBeNull();
  });
});

describe('parCategorie', () => {
  it('regroupe par categorie, libelle par defaut', () => {
    const g = parCategorie([ligne({ categorie: 'tipper' }), ligne({ categorie: null }), ligne({ categorie: 'tipper' })]);
    expect(g.map((x) => [x.categorie, x.engins])).toEqual([['Sans catégorie', 1], ['tipper', 2]]);
  });
});

const cout = (p: Partial<LigneCout>): LigneCout => ({
  vehicle_id: 'v', registration: 'E', poste: 'location', nature: 'reel', statut: 'mesure', montant: 1000,
  devise: 'USD', base: 'HT', quantite: null, unite: null, raison: null, source: '', ...p,
});

describe('texteCout', () => {
  const f = (n: number) => String(n);
  it('montant par devise, jamais additionne entre devises', () => {
    expect(texteCout([cout({}), cout({ montant: 5, devise: 'GNF' })], f).texte).toBe('1000 USD HT · 5 GNF HT');
  });
  it('un statut non calculable l\'emporte, avec sa raison', () => {
    const t = texteCout([cout({}), cout({ statut: 'non_calculable', montant: null, raison: 'facture a cheval' })], f);
    expect(t).toMatchObject({ texte: 'Non calculable', detail: 'facture a cheval' });
  });
  it('sans objet', () => {
    expect(texteCout([cout({ statut: 'sans_objet', montant: 0, devise: null, base: null, raison: 'engin de KOGON' })], f).texte).toBe('Sans objet');
  });
});

describe('bornesJours', () => {
  it('periode glissante, aujourd\'hui compris', () => {
    expect(bornesJours(30, new Date('2026-11-23T10:00:00Z'))).toEqual({ debut: '2026-10-25', fin: '2026-11-23' });
  });
});
