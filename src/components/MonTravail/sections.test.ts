import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import { describe, expect, it } from 'vitest';
import { lireRoute } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';
import { ESPACES, type DefCompteur, type Filtre } from './espaces';
import { INDICATEURS, SECTIONS, indicateursVisibles } from './sections';

// Compteurs de Mon travail (lot S1, D-258 proposee) : chaque compteur lit une
// table ou une vue creee par une migration, sur des colonnes qui y figurent ;
// aucun nombre n'est calcule cote client.

const MIGRATIONS = readdirSync('supabase/migrations').filter((f) => f.endsWith('.sql'))
  .map((f) => readFileSync(join('supabase/migrations', f), 'utf-8')).join('\n');
const RELATIONS = new Set([...MIGRATIONS.matchAll(/create\s+(?:or\s+replace\s+)?(?:materialized\s+)?(?:table|view)\s+(?:if\s+not\s+exists\s+)?(?:public\.)?"?([a-z0-9_]+)/gi)]
  .map((m) => m[1].toLowerCase()));

const colonnes = (c: DefCompteur) => [...c.filtres.map((f: Filtre) => f.col), ...(c.colonneSite ? [c.colonneSite] : [])];

describe('compteurs de Mon travail', () => {
  const compteurs: { ou: string; c: DefCompteur }[] = [
    ...INDICATEURS.map((i) => ({ ou: `section ${i.id}`, c: i.compteur })),
    ...ESPACES.flatMap((e) => e.tuiles.filter((t) => t.compteur && t.compteur !== 'validations').map((t) => ({ ou: `${e.id}/${t.id}`, c: t.compteur as DefCompteur }))),
  ];

  it('chaque compteur lit une relation creee par une migration, sur des colonnes qui y figurent', () => {
    for (const { ou, c } of compteurs) {
      expect(RELATIONS.has(c.table), `${ou} : ${c.table}`).toBe(true);
      for (const col of colonnes(c)) expect(new RegExp(`\\b${col}\\b`).test(MIGRATIONS), `${ou} : colonne ${col}`).toBe(true);
    }
  });

  it('chaque indicateur ouvre l\'ecran dont il depend, dans une section declaree', () => {
    for (const i of INDICATEURS) {
      expect(routeDeVue(i.vue), i.id).toBeDefined();
      expect(lireRoute(i.vers).vue, i.id).toBe(i.vue);
      expect(SECTIONS.some((s) => s.id === i.section), i.id).toBe(true);
    }
    expect(new Set(INDICATEURS.map((i) => i.id)).size).toBe(INDICATEURS.length);
  });

  it('un indicateur n\'est propose que si le compte lit son ecran', () => {
    const vues = indicateursVisibles((v) => v === 'trips').map((i) => i.vue);
    expect(new Set(vues)).toEqual(new Set(['trips']));
    expect(indicateursVisibles(() => false)).toEqual([]);
  });
});
