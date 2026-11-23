import { describe, expect, it } from 'vitest';
import {
  chargerPreferences, choixDuPlan, cleStockagePlans, dateCourte, enregistrerPreferences, lirePreferences, modifierChoix,
  selectionnerPlans, selectionnerZones, type PlanCarte,
} from './plansCarte';

// Selection des plans posables et memorisation des choix (D-209 proposee).
// Donnees synthetiques de test.

const T = { a: 1e-5, b: 0, c: 10, d: 0, e: -1e-5, f: -12 };
const plan = (id: string, extra: Partial<PlanCarte> = {}): PlanCarte => ({
  id, site_id: 's1', nom: `Plan ${id}`, site_nom: 'Site test', statut: 'valide', chemin: `plan_site/${id}/img.png`,
  largeur_px: 200, hauteur_px: 100, transformation: T, opacite_defaut: 0.6, erreur_max_m: 1.2,
  date_document: '2026-01-15', source_document: 'Document de test', cale_le: '2026-02-01T10:00:00Z', retire_le: null, ...extra,
});

describe('selectionnerPlans', () => {
  it('ne garde que les plans valides, non retires, avec image et calage, du site courant', () => {
    const lignes = [
      plan('b'),
      plan('a'),
      plan('brouillon', { statut: 'brouillon' }),
      plan('retire', { statut: 'retire', retire_le: '2026-03-01T00:00:00Z' }),
      plan('retire-incoherent', { retire_le: '2026-03-01T00:00:00Z' }),
      plan('sans-image', { chemin: null }),
      plan('sans-calage', { transformation: null }),
      plan('calage-incomplet', { transformation: { a: 1, b: 2 } }),
      plan('sans-dimensions', { largeur_px: null }),
      plan('autre-site', { site_id: 's2' }),
    ];
    const r = selectionnerPlans(lignes, 's1');
    expect(r.map((p) => p.id)).toEqual(['a', 'b']);
    expect(r[0].affine).toEqual(T);
    expect(r[0].largeur).toBe(200);
  });

  it('sans site courant : tous les sites lisibles', () => {
    expect(selectionnerPlans([plan('a'), plan('x', { site_id: 's2' })], null).map((p) => p.id)).toEqual(['a', 'x']);
  });

  it('aucun plan : liste vide, sans erreur', () => {
    expect(selectionnerPlans([], 's1')).toEqual([]);
  });
});

describe('selectionnerZones', () => {
  it('zones en service, en vigueur, dessinees, du site', () => {
    const g = { type: 'Point', coordinates: [0, 0] };
    const zones = [
      { id: '1', site_id: 's1', statut: 'en_service', en_vigueur: true, geometrie: g },
      { id: '2', site_id: 's1', statut: 'suspendue', en_vigueur: false, geometrie: g },
      { id: '3', site_id: 's1', statut: 'en_service', en_vigueur: false, geometrie: g },
      { id: '4', site_id: 's1', statut: 'en_service', en_vigueur: true, geometrie: null },
      { id: '5', site_id: 's2', statut: 'en_service', en_vigueur: true, geometrie: g },
    ];
    expect(selectionnerZones(zones, 's1').map((z) => z.id)).toEqual(['1']);
    expect(selectionnerZones(zones, null).map((z) => z.id)).toEqual(['1', '5']);
  });
});

describe('preferences des plans', () => {
  const memoire = () => {
    const m = new Map<string, string>();
    return { m, s: { getItem: (k: string) => m.get(k) ?? null, setItem: (k: string, v: string) => { m.set(k, v); } } };
  };

  it('aucun plan affiche par defaut, opacite par defaut du plan', () => {
    expect(choixDuPlan({ plans: {}, zones: false }, plan('a', { opacite_defaut: 0.4 }))).toEqual({ visible: false, opacite: 0.4 });
  });

  it('memorise par utilisateur et relit le choix', () => {
    const { m, s } = memoire();
    const p = modifierChoix({ plans: {}, zones: false }, plan('a'), { visible: true });
    const p2 = modifierChoix(p, plan('a'), { opacite: 0.35 });
    expect(enregistrerPreferences(s, 'u1', { ...p2, zones: true })).toBe(true);
    expect(m.has(cleStockagePlans('u1'))).toBe(true);
    expect(chargerPreferences(s, 'u1')).toEqual({ plans: { a: { visible: true, opacite: 0.35 } }, zones: true });
    // Un autre utilisateur du meme navigateur ne voit pas ce choix.
    expect(chargerPreferences(s, 'u2')).toEqual({ plans: {}, zones: false });
  });

  it('borne l opacite entre 0,1 et 1', () => {
    const p = modifierChoix({ plans: {}, zones: false }, plan('a'), { opacite: 5 });
    expect(p.plans.a.opacite).toBe(1);
    expect(lirePreferences(JSON.stringify({ plans: { a: { visible: true, opacite: 0 } } })).plans.a.opacite).toBe(0.1);
  });

  it('ignore un contenu illisible ou mal forme', () => {
    expect(lirePreferences('pas du json')).toEqual({ plans: {}, zones: false });
    expect(lirePreferences(JSON.stringify({ plans: { a: { visible: 'oui', opacite: 0.5 }, b: null }, zones: 'oui' })))
      .toEqual({ plans: {}, zones: false });
  });

  it('stockage indisponible ou utilisateur inconnu : aucune erreur, rien memorise', () => {
    const casse = {
      getItem: () => { throw new Error('bloque'); },
      setItem: () => { throw new Error('plein'); },
    };
    expect(chargerPreferences(casse, 'u1')).toEqual({ plans: {}, zones: false });
    expect(enregistrerPreferences(casse, 'u1', { plans: {}, zones: true })).toBe(false);
    expect(enregistrerPreferences(null, 'u1', { plans: {}, zones: true })).toBe(false);
    expect(chargerPreferences(memoire().s, null)).toEqual({ plans: {}, zones: false });
  });
});

describe('dateCourte', () => {
  it('date absente ou invalide : non renseignee', () => {
    expect(dateCourte(null)).toBe('non renseignée');
    expect(dateCourte('n importe quoi')).toBe('non renseignée');
    expect(dateCourte('2026-01-15')).toMatch(/2026/);
  });
});
