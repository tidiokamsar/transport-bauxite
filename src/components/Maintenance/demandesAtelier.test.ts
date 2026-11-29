import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { CATEGORIES_DEMANDE, GRAVITES_DEMANDE, argsDemande, erreursDemande, type SaisieDemande } from './demandesAtelier';

// Demandes d'intervention interne (D-240) : controles de saisie, arguments et
// alignement des listes fermees sur la migration.

const migration = readFileSync(new URL('../../../supabase/migrations/20270113090000_mon_poste_atelier.sql', import.meta.url), 'utf8');
const liste = (colonne: string) => {
  const m = migration.match(new RegExp(`${colonne} text NOT NULL CHECK \\(${colonne} IN \\(([^)]*)\\)\\)`));
  return (m?.[1] ?? '').split(',').map((x) => x.trim().replace(/'/g, '')).filter(Boolean);
};

const ok: SaisieDemande = { vehicle_id: 'v1', categorie: 'freinage', gravite: 'elevee', description: 'Pedale molle', constate_le: '2026-11-29T05:00', immobilisant: true };

describe('demandes d\'atelier', () => {
  it('reprend les listes fermees de la migration', () => {
    expect(CATEGORIES_DEMANDE.map(([c]) => c)).toEqual(liste('categorie'));
    expect(GRAVITES_DEMANDE.map(([c]) => c)).toEqual(liste('gravite'));
  });
  it('controle la saisie', () => {
    const maintenant = Date.parse('2026-11-29T06:00');
    expect(erreursDemande(ok, maintenant)).toEqual({});
    const e = erreursDemande({ ...ok, vehicle_id: '', categorie: 'x', gravite: '', description: 'abc', constate_le: '2026-11-29T07:00' }, maintenant);
    expect(Object.keys(e).sort()).toEqual(['categorie', 'constate_le', 'description', 'gravite', 'vehicle_id']);
  });
  it('construit les arguments, position facultative jamais inventee', () => {
    const sans = argsDemande(ok, 'cli', null, null);
    expect(sans.p_latitude).toBeNull();
    expect(sans.p_client_id).toBe('cli');
    const avec = argsDemande(ok, 'cli', { latitude: 10.5, longitude: -13.7, precision_m: 8, capture_le: '2026-11-29T05:00:00.000Z' }, 'ev1');
    expect(avec).toMatchObject({ p_latitude: 10.5, p_longitude: -13.7, p_precision_m: 8, p_evenement_id: 'ev1', p_immobilisant: true });
  });
});
