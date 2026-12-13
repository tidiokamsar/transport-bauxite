import { describe, expect, it } from 'vitest';
import { camionRefuseParServeur, enginRefuseParServeur, moyenneCycleDispatch, raisonReaffectation, recommander, voyagesAPreparer, type Chauffeur, type Engin, type VoyageShift } from './recommandation';

const DATE = '2026-11-10';
const MINE = 'mine';
const camion = (id: string, status = 'active', site: string | null = MINE): Engin => ({ id, registration: id.toUpperCase(), vehicle_type: 'tipper', status, site_id: site });
const engin = (id: string, type = 'loader'): Engin => ({ id, registration: id.toUpperCase(), vehicle_type: type, status: 'active', site_id: MINE });
const chauffeur = (id: string, name: string, expiry = '2027-01-01', status = 'active'): Chauffeur => ({ id, name, status, license_expiry: expiry });
const voyage = (id: string, extra: Partial<VoyageShift> = {}): VoyageShift => ({
  id, reference: `VYG-${id}`, etat: 'PLANNED', departure_site_id: MINE, vehicle_id: null, driver_id: null, loader_vehicle_id: null, ...extra,
});

describe('recommandation du dispatch', () => {
  it('estime le cycle avec les mesures positives et finies du périmètre demandé', () => {
    const ligne = { departure_site_id: MINE, shift_id: 'jour' };
    const invalides = [null, 'inconnu', 0, -8, Infinity].map((cycle_min) => ({ ...ligne, cycle_min }));
    expect(moyenneCycleDispatch(invalides, MINE, 'jour')).toBeNull();
    expect(moyenneCycleDispatch([
      ...invalides, { ...ligne, cycle_min: 40 }, { ...ligne, cycle_min: '50' },
      { ...ligne, shift_id: 'nuit', cycle_min: 100 }, { ...ligne, departure_site_id: 'autre', cycle_min: 100 },
    ], MINE, 'jour')).toBe(45);
  });
  it('repartit les voyages sur les camions les moins charges, avec un chauffeur par camion', () => {
    const voyages = [voyage('1'), voyage('2'), voyage('3')];
    const r = recommander({
      date: DATE,
      voyages,
      cibles: voyages.map((v) => ({ voyage: v })),
      engins: [camion('c1'), camion('c2'), engin('l1'), engin('p1', 'excavator')],
      chauffeurs: [chauffeur('a', 'Alpha'), chauffeur('b', 'Bah')],
      habitudes: new Map([['c2', 'b']]),
    });
    expect(r.map((x) => [x.camion?.id, x.chauffeur?.id, x.engin?.id])).toEqual([
      ['c1', 'a', 'l1'],
      ['c2', 'b', 'p1'],
      ['c1', 'a', 'l1'],
    ]);
    expect(r[1].explications).toContain('Bah est le chauffeur habituel de ce camion (14 jours)');
    expect(r[2].explications).toContain('Alpha est déjà au volant de ce camion sur le shift');
  });

  it('exclut camions indisponibles, autres sites, permis expires et chauffeurs deja pris', () => {
    const voyages = [voyage('1', { vehicle_id: 'c1', driver_id: 'a', etat: 'ASSIGNED' }), voyage('2')];
    const r = recommander({
      date: DATE,
      voyages,
      cibles: [{ voyage: voyages[1] }],
      engins: [camion('c1'), camion('c2', 'immobilized'), camion('c3', 'active', 'autre'), camion('c4')],
      chauffeurs: [chauffeur('a', 'Alpha'), chauffeur('e', 'Expiré', '2026-11-01'), chauffeur('z', 'Zoé')],
      habitudes: new Map([['c4', 'e']]),
    });
    expect([r[0].camion?.id, r[0].chauffeur?.id]).toEqual(['c4', 'z']);
  });

  it('annonce l\'impossibilite au lieu de proposer une affectation invalide', () => {
    const v = voyage('1');
    const sansCamion = recommander({ date: DATE, voyages: [v], cibles: [{ voyage: v }], engins: [camion('c1', 'maintenance')], chauffeurs: [chauffeur('a', 'Alpha')], habitudes: new Map() });
    expect(sansCamion[0]).toMatchObject({ camion: null, impossible: 'Aucun camion disponible sur le site' });
    const sansChauffeur = recommander({ date: DATE, voyages: [v], cibles: [{ voyage: v }], engins: [camion('c1')], chauffeurs: [chauffeur('e', 'Expiré', '2026-01-01')], habitudes: new Map() });
    expect(sansChauffeur[0].impossible).toBe('Aucun chauffeur disponible au permis valide');
  });

  it('voyages a reaffecter : camion ou chauffeur devenu indisponible', () => {
    const camions = new Map([['c1', camion('c1', 'immobilized')], ['c2', camion('c2')]]);
    const chauffeurs = new Map([['a', chauffeur('a', 'Alpha')], ['s', chauffeur('s', 'Sylla', '2027-01-01', 'suspended')]]);
    expect(raisonReaffectation(voyage('1', { etat: 'ASSIGNED', vehicle_id: 'c1', driver_id: 'a' }), camions, chauffeurs, DATE)).toBe('Camion C1 indisponible (immobilisé)');
    expect(raisonReaffectation(voyage('2', { etat: 'ASSIGNED', vehicle_id: 'c2', driver_id: 's' }), camions, chauffeurs, DATE)).toBe('Chauffeur Sylla indisponible');
    expect(raisonReaffectation(voyage('3', { etat: 'ASSIGNED', vehicle_id: 'c2', driver_id: 'a' }), camions, chauffeurs, DATE)).toBeNull();
    expect(raisonReaffectation(voyage('4', { etat: 'IN_TRANSIT', vehicle_id: 'c1', driver_id: 'a' }), camions, chauffeurs, DATE)).toBeNull();
  });

  describe('etat operationnel calcule (D-277)', () => {
    const v = voyage('1');
    const base = { date: DATE, voyages: [v], cibles: [{ voyage: v }], chauffeurs: [chauffeur('a', 'Alpha')], habitudes: new Map<string, string>() };

    it.each(['bloque_hse', 'inconnu', 'immobilise', 'indisponible'])('ne propose jamais un camion %s', (etat) => {
      const [r] = recommander({ ...base, engins: [camion('c1'), camion('c2')], contexte: { etats: new Map([['c1', etat], ['c2', 'disponible']]) } });
      expect(r.camion?.id).toBe('c2');
    });

    it('tous les camions exclus : impossible, aucune proposition', () => {
      const etats = new Map([['c1', 'bloque_hse'], ['c2', 'inconnu'], ['c3', 'immobilise'], ['c4', 'indisponible']]);
      const [r] = recommander({ ...base, engins: [camion('c1'), camion('c2'), camion('c3'), camion('c4'), engin('l1')], contexte: { etats } });
      expect(r).toMatchObject({ camion: null, chauffeur: null, impossible: 'Aucun camion disponible sur le site' });
    });

    it('etats non bloquants (rotation, poste, arret, preaffecte) : camion propose', () => {
      for (const etat of ['en_rotation', 'en_poste', 'en_attente', 'preaffecte', 'disponible']) {
        const [r] = recommander({ ...base, engins: [camion('c1')], contexte: { etats: new Map([['c1', etat]]) } });
        expect(r.camion?.id).toBe('c1');
      }
    });

    it('engin de chargement bloque HSE ou immobilise : ecarte', () => {
      const [r] = recommander({
        ...base, engins: [camion('c1'), engin('l1'), engin('l2'), engin('p1', 'excavator')],
        contexte: { etats: new Map([['l1', 'bloque_hse'], ['l2', 'immobilise']]) },
      });
      expect(r.engin?.id).toBe('p1');
    });

    it('etat absent ou non lu : pas d\'exclusion, controle laisse au serveur et annonce', () => {
      const [lu] = recommander({ ...base, engins: [camion('c1')], contexte: { etats: new Map() } });
      expect(lu.camion?.id).toBe('c1');
      expect(lu.contraintes).toContain('État opérationnel calculé : ni immobilisé, ni bloqué HSE, ni inconnu, ni indisponible');
      const [nonLu] = recommander({ ...base, engins: [camion('c1')] });
      expect(nonLu.camion?.id).toBe('c1');
      expect(nonLu.contraintes).toContain('État opérationnel non lu : contrôlé par le serveur');
    });
  });

  it('nombre de voyages a preparer depuis l\'objectif', () => {
    expect(voyagesAPreparer(null, 40, 0)).toBeNull();
    expect(voyagesAPreparer({ tonnes_cible: 4800, voyages_cible: 118 }, 40, 18)).toMatchObject({ nombre: 100 });
    expect(voyagesAPreparer({ tonnes_cible: 4800, voyages_cible: null }, 40, 0)).toMatchObject({ nombre: 120 });
    expect(voyagesAPreparer({ tonnes_cible: 4800, voyages_cible: null }, null, 0)).toBeNull();
    expect(voyagesAPreparer({ tonnes_cible: 100, voyages_cible: 2 }, 40, 5)).toMatchObject({ nombre: 0 });
  });
});

describe('refus serveur distinct de l’exclusion de la recommandation (D-277 apres revue)', () => {
  const x = (etat: string | null, motif: string | null = null) => ({ etat, depuis: null, motif });
  it('refuses : immobilise, bloque HSE, indisponible (statut ou hors flotte), inconnu sans statut', () => {
    for (const e of [x('immobilise', 'immobilisation'), x('bloque_hse', 'defaut_bloquant'), x('indisponible', 'statut_flotte'),
      x('indisponible', 'hors_flotte'), x('inconnu', 'statut_absent')]) {
      expect(camionRefuseParServeur(e)).toBe(true);
    }
  });
  it('inconnu pour rotations multiples : ecarte de la recommandation, mais pas refuse par le serveur', () => {
    expect(camionRefuseParServeur(x('inconnu', 'rotations_multiples'))).toBe(false);
    for (const e of [x('en_rotation', 'rotation'), x('en_attente', 'arret'), x('disponible'), x(null), undefined]) {
      expect(camionRefuseParServeur(e)).toBe(false);
    }
  });
  it('voyage passe saisi apres coup : blocage HSE et statut absent non refuses, immobilise et indisponible toujours', () => {
    expect(camionRefuseParServeur(x('bloque_hse', 'defaut_bloquant'), true)).toBe(false);
    expect(camionRefuseParServeur(x('inconnu', 'statut_absent'), true)).toBe(false);
    expect(camionRefuseParServeur(x('immobilise', 'immobilisation'), true)).toBe(true);
    expect(camionRefuseParServeur(x('indisponible', 'statut_flotte'), true)).toBe(true);
    expect(enginRefuseParServeur(x('bloque_hse', 'pneu_critique'))).toBe(true);
    expect(enginRefuseParServeur(x('bloque_hse', 'pneu_critique'), true)).toBe(false);
    expect(enginRefuseParServeur(x('immobilise', 'immobilisation'), true)).toBe(true);
    expect(enginRefuseParServeur(x('inconnu', 'rotations_multiples'))).toBe(false);
  });
});
