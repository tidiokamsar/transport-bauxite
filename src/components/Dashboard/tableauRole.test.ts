import { describe, expect, it } from 'vitest';
import { ROUTES } from '../../routes/catalogue';
import {
  alertesActionnables, cartesDuRole, plagePage, dureeJours, ecrireFiltres, heureCalcul, lireFiltres, periodePrecedente, periodeRaccourci,
  roleParDefaut, ROLES_TDB, tendance, texteValeur, type IndicateurTdb,
} from './tableauRole';

const ind = (o: Partial<IndicateurTdb>): IndicateurTdb => ({
  domaine: 'Production', code: 'tonnes_retenues', libelle: 'Tonnes retenues', valeur: 100, unite: 't', source: 'v_tonnage_voyages',
  fiabilite: 'mesure', detail: null, periode_debut: '2026-10-01', periode_fin: '2026-10-31', calcule_le: '2026-11-15T10:00:00Z',
  nature: 'periode', verite: 'valide', ...o,
});
const DEFAUT = { role: 'exploitation' as const, site: '', aujourdhui: '2026-11-24' };
const SITE = '00000000-0000-4000-a000-0000000000b1';

describe('periodes (D-223)', () => {
  it('periode precedente de meme duree, juste avant', () => {
    expect(periodePrecedente('2026-11-01', '2026-11-30')).toEqual({ debut: '2026-10-02', fin: '2026-10-31' });
    expect(periodePrecedente('2026-11-24', '2026-11-24')).toEqual({ debut: '2026-11-23', fin: '2026-11-23' });
    expect(periodePrecedente('2026-03-01', '2026-03-07')).toEqual({ debut: '2026-02-22', fin: '2026-02-28' });
    expect(dureeJours('2026-11-01', '2026-11-30')).toBe(30);
  });

  it('raccourcis', () => {
    expect(periodeRaccourci('jour', '2026-11-24')).toEqual({ debut: '2026-11-24', fin: '2026-11-24' });
    expect(periodeRaccourci('7j', '2026-11-24')).toEqual({ debut: '2026-11-18', fin: '2026-11-24' });
    expect(periodeRaccourci('mois', '2026-11-24')).toEqual({ debut: '2026-11-01', fin: '2026-11-24' });
    expect(periodeRaccourci('mois-precedent', '2026-01-15')).toEqual({ debut: '2025-12-01', fin: '2025-12-31' });
  });
});

describe('filtres dans l\'adresse', () => {
  it('aller-retour : la requete ecrite se relit a l\'identique', () => {
    const f = { role: 'finances' as const, debut: '2026-10-01', fin: '2026-10-31', site: SITE, engin: '', page: 2 };
    expect(lireFiltres(ecrireFiltres(f), DEFAUT)).toEqual(f);
  });

  it('valeurs illisibles ignorees, jamais devinees', () => {
    const f = lireFiltres({ vue: 'pirate', du: '2026-13-01', site: 'x', engin: '1', p: '-3' }, DEFAUT);
    expect(f).toEqual({ role: 'exploitation', debut: '2026-11-24', fin: '2026-11-24', site: '', engin: '', page: 1 });
  });

  it('periode inversee ou de plus d\'un an : jour courant', () => {
    expect(lireFiltres({ du: '2026-11-10', au: '2026-11-01' }, DEFAUT)).toMatchObject({ debut: '2026-11-24', fin: '2026-11-24' });
    expect(lireFiltres({ du: '2024-01-01', au: '2026-11-01' }, DEFAUT)).toMatchObject({ debut: '2026-11-24' });
  });

  it('site absent de l\'adresse : site du contexte ; site vide explicite : tous les sites', () => {
    expect(lireFiltres({}, { ...DEFAUT, site: SITE }).site).toBe(SITE);
    expect(lireFiltres({ site: '' }, { ...DEFAUT, site: SITE }).site).toBe('');
  });
});

describe('roles', () => {
  it('role par defaut selon le compte', () => {
    expect(roleParDefaut('director')).toBe('dg');
    expect(roleParDefaut('fleet_manager')).toBe('parc');
    expect(roleParDefaut('accountant')).toBe('finances');
    expect(roleParDefaut('operations_manager')).toBe('exploitation');
    expect(roleParDefaut(undefined)).toBe('exploitation');
  });

  it('chaque carte mene a un ecran existant et dit quoi saisir', () => {
    const vues = new Set(ROUTES.map((r) => r.vue));
    for (const r of ROLES_TDB) {
      for (const c of r.cartes) {
        expect(vues.has(c.vue), `${r.id}/${c.code} -> ${c.vue}`).toBe(true);
        expect(vues.has(c.vueSaisie), `${r.id}/${c.code} -> ${c.vueSaisie}`).toBe(true);
        expect(c.aSaisir.length).toBeGreaterThan(10);
      }
    }
  });

  it('J1 et J2 couverts : DG voit tonnage retenu, facturation, encaissements, cout par tonne, ecart Neemba', () => {
    const dg = ROLES_TDB.find((r) => r.id === 'dg')!.cartes.map((c) => c.code);
    expect(dg).toEqual(expect.arrayContaining(['tonnes_retenues', 'factures_emises', 'facturation_nette', 'encaissements', 'cout_par_tonne', 'ecart_neemba']));
  });
});

describe('cartes et tendances', () => {
  it('tendance : ecart, pourcentage et sens favorable', () => {
    expect(tendance(ind({ valeur: 120 }), ind({ valeur: 100 }), 'hausse').t).toEqual({ ecart: 20, ecartPct: 20, favorable: true });
    expect(tendance(ind({ valeur: 120 }), ind({ valeur: 100 }), 'baisse').t?.favorable).toBe(false);
    expect(tendance(ind({ valeur: 5 }), ind({ valeur: 0 }), 'hausse').t?.ecartPct).toBeNull();
  });

  it('pas de tendance sans deux mesures, ni pour un instantane', () => {
    expect(tendance(ind({ valeur: null }), ind({}), 'hausse')).toEqual({ t: null, raison: 'Sans données sur la période' });
    expect(tendance(ind({}), ind({ valeur: null }), 'hausse').raison).toBe('Sans données sur la période précédente');
    expect(tendance(ind({ nature: 'instantane' }), ind({}), 'hausse').t).toBeNull();
  });

  it('une carte par devise ; carte vide si l\'indicateur manque ; objectif compare', () => {
    const courants = [
      ind({ code: 'factures_emises_usd', valeur: 1000, unite: 'USD', verite: 'officiel' }),
      ind({ code: 'factures_emises_gnf', valeur: 5e6, unite: 'GNF', verite: 'officiel' }),
      ind({ code: 'tonnes_retenues', valeur: 80 }),
      ind({ code: 'objectif', valeur: 100 }),
    ];
    const cartes = cartesDuRole('dg', courants, [ind({ code: 'tonnes_retenues', valeur: 40 })]);
    expect(cartes.filter((c) => c.def.code === 'factures_emises').map((c) => c.code)).toEqual(['factures_emises_usd', 'factures_emises_gnf']);
    const t = cartes.find((c) => c.code === 'tonnes_retenues')!;
    expect(t.objectifPct).toBe(80);
    expect(t.tendance).toEqual({ ecart: 40, ecartPct: 100, favorable: true });
    const enc = cartes.find((c) => c.def.code === 'encaissements')!;
    expect(enc.indicateur).toBeNull();
    expect(cartesDuRole('dg', courants, null)[0].sansTendance).toBe('Période précédente non chargée');
  });
});

describe('alertes actionnables', () => {
  it('compteurs non nuls -> ecran de traitement, du plus grave au moins grave', () => {
    const a = alertesActionnables([
      ind({ code: 'immobilisations_ouvertes', valeur: 2 }), ind({ code: 'livres_sans_ticket', valeur: 3 }),
      ind({ code: 'factures_neemba_a_controler', valeur: 0 }), ind({ code: 'factures_en_retard', valeur: null }),
    ]);
    expect(a.map((x) => [x.code, x.vue])).toEqual([['livres_sans_ticket', 'tickets-cbg'], ['immobilisations_ouvertes', 'immobilisations']]);
  });

  it('tonnage provisoire non retenu -> reconciliation', () => {
    const a = alertesActionnables([ind({ code: 'tonnes_provisoires', valeur: 38 }), ind({ code: 'part_retenue', valeur: 50 })]);
    expect(a[0]).toMatchObject({ vue: 'reconciliation', gravite: 'attention' });
    expect(alertesActionnables([ind({ code: 'tonnes_provisoires', valeur: null })])).toEqual([]);
    // Part retenue non lisible (role sans droit de facturation) : aucune alerte.
    expect(alertesActionnables([ind({ code: 'tonnes_provisoires', valeur: 38 }), ind({ code: 'part_retenue', valeur: null })])).toEqual([]);
    expect(alertesActionnables([ind({ code: 'tonnes_provisoires', valeur: 38 })])).toEqual([]);
  });

  it('toutes les alertes visent un ecran existant', () => {
    const vues = new Set(ROUTES.map((r) => r.vue));
    const codes = ['livres_sans_ticket', 'ecarts_releve_ouverts', 'factures_en_retard', 'factures_neemba_a_controler', 'interventions_en_retard',
      'immobilisations_ouvertes', 'paiements_a_controler', 'bons_a_approuver', 'actions_en_retard', 'controles_non_conformes'];
    for (const a of alertesActionnables(codes.map((code) => ind({ code, valeur: 1 })))) expect(vues.has(a.vue), a.vue).toBe(true);
  });
});

describe('affichage', () => {
  it('valeur absente : null (l\'ecran affiche « Sans données »), jamais 0', () => {
    expect(texteValeur(ind({ valeur: null }))).toBeNull();
    expect(texteValeur(null)).toBeNull();
    expect(texteValeur(ind({ valeur: 0, unite: 'factures' }))).toBe('0 factures');
    expect(texteValeur(ind({ valeur: 50, unite: '%' }))).toBe('50 %');
  });

  it('heure de calcul la plus recente', () => {
    expect(heureCalcul([ind({ calcule_le: '2026-11-15T10:00:00Z' }), ind({ calcule_le: '2026-11-15T11:00:00Z' })])).toBe('2026-11-15T11:00:00Z');
    expect(heureCalcul([])).toBeNull();
  });
});

describe('pagination serveur', () => {
  it('plage de la page pour range()', () => {
    expect(plagePage(1)).toEqual([0, 9]);
    expect(plagePage(3)).toEqual([20, 29]);
  });
});
