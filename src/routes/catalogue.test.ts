import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  ALIAS_CHEMINS, ANCIENNES_VUES, PILIERS, PREFIXES_RESERVES, ROUTES, droitDeVue, estPrefixeReserve, routeDeVue,
} from './catalogue';

// Table des routes du lot T4 (T4-01, T4-02, T4-06) : chaque route a un droit,
// aucune n'empiete sur les prefixes servis par le serveur, chaque ecran
// nomme dans le code est declare.

const fichiers = (dossier: string): string[] => readdirSync(dossier).flatMap((n) => {
  const p = join(dossier, n);
  return statSync(p).isDirectory() ? fichiers(p) : /\.(ts|tsx)$/.test(n) && !n.endsWith('.test.ts') ? [p] : [];
});

describe('table des routes (lot T4)', () => {
  it('chaque route a un droit declare, un chemin et un libelle uniques', () => {
    const chemins = new Set<string>();
    const vues = new Set<string>();
    for (const r of ROUTES) {
      expect(r.droit === 'connecte' || (Array.isArray(r.droit) && r.droit.length > 0), r.vue).toBe(true);
      expect(r.chemin.startsWith('/'), r.vue).toBe(true);
      expect(chemins.has(r.chemin), r.chemin).toBe(false);
      expect(vues.has(r.vue), r.vue).toBe(false);
      chemins.add(r.chemin);
      vues.add(r.vue);
    }
  });

  it('aucune route ni alias n\'utilise un prefixe reserve au serveur', () => {
    expect(PREFIXES_RESERVES).toContain('/rest');
    for (const c of [...ROUTES.map((r) => r.chemin), ...ALIAS_CHEMINS.map((a) => a.chemin)]) {
      expect(estPrefixeReserve(c), c).toBe(false);
    }
    expect(estPrefixeReserve('/rest/v1/trips')).toBe(true);
    expect(estPrefixeReserve('/restitution')).toBe(false);
  });

  it('les segments reserves ne sont jamais un segment de module', () => {
    const reserves = ['nouveau', 'modifier'];
    for (const r of ROUTES) for (const s of r.chemin.split('/')) expect(reserves.includes(s), r.chemin).toBe(false);
  });

  it('dix sections de menu, chacune avec au moins une entree ; Sites, Shifts, Infrastructures en Administration (KD-10)', () => {
    expect(PILIERS).toHaveLength(10);
    for (const p of PILIERS) expect(ROUTES.some((r) => r.pilier === p.id && !r.horsMenu), p.id).toBe(true);
    for (const v of ['sites', 'shifts', 'infrastructures']) expect(routeDeVue(v)?.pilier).toBe('admin');
    expect(routeDeVue('tires')?.pilier).toBe('flotte');
  });

  it('alias et anciennes vues pointent vers une route declaree', () => {
    for (const a of ALIAS_CHEMINS) expect(routeDeVue(a.vue), a.chemin).toBeDefined();
    for (const [ancienne, c] of Object.entries(ANCIENNES_VUES)) expect(routeDeVue(c.vue), ancienne).toBeDefined();
  });

  it('droits repris sans changement de l\'ancienne table (echantillon)', () => {
    expect(droitDeVue('budgets')).toEqual(['costs', 'invoices', 'reports', 'contracts']);
    expect(droitDeVue('shifts')).toEqual(['settings', 'planning', 'trips']);
    expect(droitDeVue('evenements-terrain')).toEqual(['trips', 'maintenance', 'gps_tracking']);
    expect(droitDeVue('mon-poste')).toEqual(['contracts']);
    expect(droitDeVue('inconnue')).toBeNull();
  });

  it('chaque route de la table a un ecran dans l\'aiguillage (RouteurApp)', () => {
    const source = readFileSync(join(__dirname, 'RouteurApp.tsx'), 'utf-8');
    const corps = source.slice(source.indexOf('const ECRANS'), source.indexOf('const ArianeErreur'));
    for (const r of ROUTES) {
      if (r.vue === 'introuvable') continue;
      const cle = /^[a-z]+$/.test(r.vue) ? `  ${r.vue}:` : `  '${r.vue}':`;
      expect(corps.includes(cle), r.vue).toBe(true);
    }
  });

  it('chaque ecran nomme dans le code (constantes VUE_*) est declare dans la table', () => {
    const racine = join(__dirname, '..');
    const vues = new Set<string>();
    for (const f of fichiers(racine)) {
      const s = readFileSync(f, 'utf-8');
      for (const m of s.matchAll(/\bVUE[A-Z_]* = '([a-z0-9-]+)'/g)) vues.add(m[1]);
    }
    expect(vues.size).toBeGreaterThan(20);
    for (const v of vues) expect(routeDeVue(v) ?? ANCIENNES_VUES[v], v).toBeDefined();
    // Lecture de tout src/ : delai elargi (disque lent, observe 6 a 8 s).
  }, 30_000);
});
