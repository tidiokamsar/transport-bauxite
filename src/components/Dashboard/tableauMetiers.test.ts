import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { ROUTES } from '../../routes/catalogue';
import {
  alertesActionnables, cartesDuRole, roleParDefaut, roleUtiliseMetiers, ROLES_METIERS, ROLES_TDB, type IndicateurTdb, type RoleTdb,
} from './tableauRole';

// Tableaux de bord par metier (D-251 proposee) : catalogue, vue par defaut,
// alertes limitees a la vue, formules documentees pour chaque indicateur.

const ind = (o: Partial<IndicateurTdb>): IndicateurTdb => ({
  domaine: 'Stocks', code: 'stock_articles_en_rupture', libelle: 'Articles en rupture', valeur: 1, unite: 'articles', source: 'v_stock_disponibilite',
  fiabilite: 'mesure', detail: null, periode_debut: '2026-11-01', periode_fin: '2026-11-24', calcule_le: '2026-11-24T08:00:00Z',
  nature: 'instantane', verite: 'calcule', ...o,
});

const METIERS: RoleTdb[] = ['dispatch', 'production', 'maintenance', 'carburant', 'pneus', 'stocks', 'achats', 'hse', 'supervision'];

describe('vues par metier (D-251)', () => {
  it('neuf vues metier, de 6 a 10 indicateurs chacune, toutes lues sur le serveur metier', () => {
    expect([...ROLES_METIERS].sort()).toEqual([...METIERS].sort());
    for (const r of METIERS) {
      const def = ROLES_TDB.find((x) => x.id === r)!;
      expect(def.cartes.length, r).toBeGreaterThanOrEqual(6);
      expect(def.cartes.length, r).toBeLessThanOrEqual(10);
      expect(roleUtiliseMetiers(r), r).toBe(true);
      expect(new Set(def.cartes.map((c) => c.code)).size, `${r} : carte en double`).toBe(def.cartes.length);
    }
    // Les vues D-223 ne chargent pas la fonction metier.
    for (const r of ['dg', 'exploitation', 'parc', 'finances'] as RoleTdb[]) expect(roleUtiliseMetiers(r), r).toBe(false);
  });

  it('chaque carte metier mene a un ecran existant et dit quoi saisir', () => {
    const vues = new Set(ROUTES.map((r) => r.vue));
    for (const r of METIERS) {
      for (const c of ROLES_TDB.find((x) => x.id === r)!.cartes) {
        expect(vues.has(c.vue), `${r}/${c.code} -> ${c.vue}`).toBe(true);
        expect(vues.has(c.vueSaisie), `${r}/${c.code} -> ${c.vueSaisie}`).toBe(true);
        expect(c.aSaisir.length, c.code).toBeGreaterThan(10);
      }
    }
  });

  it('vue par defaut selon le role du compte', () => {
    expect(roleParDefaut('maintenance_chief')).toBe('maintenance');
    expect(roleParDefaut('logistician')).toBe('stocks');
    expect(roleParDefaut('fleet_manager')).toBe('parc');
    expect(roleParDefaut('director')).toBe('dg');
  });

  it('une vue metier ne montre que les alertes de ses indicateurs', () => {
    const mesures = [ind({}), ind({ code: 'factures_en_retard', valeur: 2 }), ind({ code: 'pneus_a_surveiller', valeur: 3 })];
    expect(alertesActionnables(mesures, 'stocks').map((a) => a.code)).toEqual(['stock_articles_en_rupture']);
    expect(alertesActionnables(mesures, 'pneus').map((a) => a.code)).toEqual(['pneus_a_surveiller']);
    // Vue D-223 : toutes les alertes, comme avant.
    expect(alertesActionnables(mesures, 'dg').map((a) => a.code)).toContain('factures_en_retard');
  });

  it('toutes les alertes metier visent un ecran existant ; un compteur nul ou absent n\'alerte pas', () => {
    const vues = new Set(ROUTES.map((r) => r.vue));
    for (const r of METIERS) {
      const codes = ROLES_TDB.find((x) => x.id === r)!.cartes.map((c) => c.code);
      for (const a of alertesActionnables(codes.map((code) => ind({ code, valeur: 1 })), r)) expect(vues.has(a.vue), `${r} -> ${a.vue}`).toBe(true);
      expect(alertesActionnables(codes.map((code) => ind({ code, valeur: 0 })), r)).toEqual([]);
      expect(alertesActionnables(codes.map((code) => ind({ code, valeur: null })), r)).toEqual([]);
    }
  });

  it('dettes par devise : une carte par devise, jamais additionnees', () => {
    const cartes = cartesDuRole('achats', [ind({ code: 'achat_dettes_30j_usd', valeur: 10, unite: 'USD' }), ind({ code: 'achat_dettes_30j_gnf', valeur: 5, unite: 'GNF' })], []);
    expect(cartes.filter((c) => c.def.code === 'achat_dettes_30j').map((c) => c.code)).toEqual(['achat_dettes_30j_usd', 'achat_dettes_30j_gnf']);
  });

  it('chaque indicateur affiche est documente dans docs/SIGTB_KPI_FORMULES.md, ainsi que chaque code serveur', () => {
    const doc = readFileSync('docs/SIGTB_KPI_FORMULES.md', 'utf8');
    for (const r of ROLES_TDB) for (const c of r.cartes) expect(doc, `${r.id}/${c.code}`).toContain(`\`${c.code}\``);
    const migration = readFileSync('supabase/migrations/20261226100000_tableau_de_bord_metiers.sql', 'utf8');
    const codes = [...migration.matchAll(/code := '([a-z0-9_]+)'/g)].map((x) => x[1]);
    expect(codes.length).toBeGreaterThan(40);
    for (const code of codes) expect(doc, code).toContain(`\`${code}\``);
  });
});
