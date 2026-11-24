import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { argsDeclaration, erreursDeclaration, heureLocale, TYPES_DECLARABLES } from './declarations';

describe('Declaration terrain par un compte (D-216)', () => {
  it('les types proposes egalent les types declaration_libre de la migration', () => {
    const sql = readFileSync(new URL('../../../supabase/migrations/20261228150000_declarations_techniques.sql', import.meta.url), 'utf8');
    const bloc = /INSERT INTO public\.evenements_types[^;]*?VALUES([\s\S]*?)ON CONFLICT/.exec(sql);
    expect(bloc).not.toBeNull();
    const libres = [...(bloc?.[1] ?? '').matchAll(/^\s*\('([a-z_]+)'.*, (true|false)\),?$/gm)].filter((m) => m[2] === 'true').map((m) => m[1]);
    expect(libres.length).toBe(13);
    expect(TYPES_DECLARABLES.map((t) => t.code).sort()).toEqual(libres.sort());
  });

  it('controle la saisie sans inventer de valeur', () => {
    const maintenant = Date.parse('2026-11-24T10:00:00Z');
    const vide = erreursDeclaration({ type: '', vehicle_id: '', survenu_le: '', description: '' }, maintenant);
    expect(Object.keys(vide).sort()).toEqual(['survenu_le', 'type', 'vehicle_id']);
    const anomalie = erreursDeclaration({ type: 'anomalie', vehicle_id: 'v1', survenu_le: '2026-11-24T09:00:00Z', description: ' ' }, maintenant);
    expect(anomalie.description).toMatch(/obligatoire/);
    const futur = erreursDeclaration({ type: 'fuite', vehicle_id: 'v1', survenu_le: '2026-11-24T11:00:00Z', description: '' }, maintenant);
    expect(futur.survenu_le).toMatch(/futur/);
    expect(erreursDeclaration({ type: 'fuite', vehicle_id: 'v1', survenu_le: '2026-11-24T09:59:00Z', description: '' }, maintenant)).toEqual({});
  });

  it('construit les arguments du serveur', () => {
    expect(argsDeclaration({ type: 'fuite', vehicle_id: 'v1', survenu_le: '2026-11-24T09:00:00Z', description: '  Fuite huile ' }, 'c1')).toEqual({
      p_client_id: 'c1', p_type: 'fuite', p_vehicle_id: 'v1', p_capture_le: '2026-11-24T09:00:00.000Z', p_description: 'Fuite huile',
    });
    expect(argsDeclaration({ type: 'panne', vehicle_id: 'v1', survenu_le: '2026-11-24T09:00:00Z', description: '' }, 'c1').p_description).toBeNull();
    expect(heureLocale(new Date(2026, 10, 24, 7, 5).getTime())).toBe('2026-11-24T07:05');
  });
});
