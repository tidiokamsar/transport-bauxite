import { describe, expect, it } from 'vitest';
import { chaineTonnages, estLivre, netDeclare, type SourcesChaine } from './chaineTonnages';
import { grouperParCamion, ongletDepuisRequete } from './centreVoyages';
import type { Voyage } from './types';

const vide = (): SourcesChaine => ({ declares: [], rapprochements: [], relevesAnnules: new Set(), tickets: [], retenus: [] });

describe('chaine des tonnages (R7-2)', () => {
  it('aucun voyage livre : mesures vides, jamais 0 t affiche comme une valeur', () => {
    const c = chaineTonnages([], vide());
    expect(c.livres).toBe(0);
    expect(c.declare).toEqual({ tonnes: null, voyages: 0 });
    expect(c.netCbg.tonnes).toBeNull();
    expect(c.admissible).toEqual({ tonnes: null, voyages: 0 });
  });

  it('quatre mesures distinctes, chacune avec sa couverture', () => {
    const s = vide();
    s.declares = [
      { id: 'k1', trip_id: 't1', net: 40, brut: null, tare: null, saisi_le: '2026-12-08T08:00:00Z' },
      // releve plus recent du meme voyage : seul retenu
      { id: 'k2', trip_id: 't1', net: 41, brut: null, tare: null, saisi_le: '2026-12-08T09:00:00Z' },
      { id: 'k3', trip_id: 't2', net: null, brut: 60, tare: 21.5, saisi_le: '2026-12-08T08:00:00Z' },
    ];
    s.rapprochements = [
      { id: 'r1', trip_id: 't1', releve_id: 'R1', ticket: 'T-1', net_cbg: 40.5, classes: ['concordant'], passe_le: '2026-12-08T10:00:00Z' },
      { id: 'r2', trip_id: 't2', releve_id: 'R1', ticket: 'T-2', net_cbg: 38, classes: ['ecart_poids'], passe_le: '2026-12-08T10:00:00Z' },
    ];
    s.retenus = [
      { trip_id: 't1', tonnes_retenues: 40.5, retenu_lisible: true },
      { trip_id: 't2', tonnes_retenues: null, retenu_lisible: true },
    ];
    const c = chaineTonnages(['t1', 't2', 't3'], s);
    expect(c.livres).toBe(3);
    expect(c.declare).toEqual({ tonnes: 41 + 38.5, voyages: 2 });
    expect(c.netCbg).toEqual({ tonnes: 78.5, voyages: 2 });
    expect(c.rapproche).toEqual({ tonnes: 40.5, voyages: 1 });
    expect(c.admissible).toEqual({ tonnes: 40.5, voyages: 1 });
    expect(c.nonRapproches).toBe(2);
  });

  it('releve CBG annule ignore : repli sur le ticket CBG effectif, non rapproche', () => {
    const s = vide();
    s.rapprochements = [{ id: 'r1', trip_id: 't1', releve_id: 'ANNULE', ticket: 'T-1', net_cbg: 40, classes: ['concordant'], passe_le: null }];
    s.relevesAnnules = new Set(['ANNULE']);
    s.tickets = [{ trip_id: 't1', ticket: 'T-1', net: 39.8, cree_le: '2026-12-08T07:00:00Z' }];
    const c = chaineTonnages(['t1'], s);
    expect(c.netCbg).toEqual({ tonnes: 39.8, voyages: 1 });
    expect(c.rapproche).toEqual({ tonnes: null, voyages: 0 });
    expect(c.nonRapproches).toBe(1);
  });

  it('un ticket CBG rattache a deux voyages ne compte qu une fois', () => {
    const s = vide();
    s.tickets = [
      { trip_id: 't1', ticket: 'T-9', net: 40, cree_le: '2026-12-08T07:00:00Z' },
      { trip_id: 't2', ticket: ' t-9 ', net: 40, cree_le: '2026-12-08T07:05:00Z' },
    ];
    const c = chaineTonnages(['t1', 't2'], s);
    expect(c.netCbg).toEqual({ tonnes: 40, voyages: 1 });
    expect(c.ticketsEnDouble).toBe(1);
  });

  it('reconciliation non lisible avec les droits du lecteur : admissible non affiche', () => {
    const s = vide();
    s.retenus = [{ trip_id: 't1', tonnes_retenues: null, retenu_lisible: false }];
    expect(chaineTonnages(['t1'], s).admissible).toBeNull();
  });

  it('concordant avec reserve : non compte comme rapproche (meme regle que la pesee R7-1)', () => {
    const s = vide();
    s.rapprochements = [{ id: 'r1', trip_id: 't1', releve_id: 'R1', ticket: 'T-1', net_cbg: 40, classes: ['concordant_avec_reserve'], passe_le: null }];
    const c = chaineTonnages(['t1'], s);
    expect(c.rapproche.voyages).toBe(0);
    expect(c.netCbg.voyages).toBe(1);
  });

  it('net declare : net saisi, sinon brut moins tare, sinon incalculable', () => {
    expect(netDeclare({ id: 'k', trip_id: 't', net: 12, brut: 50, tare: 20, saisi_le: '' })).toBe(12);
    expect(netDeclare({ id: 'k', trip_id: 't', net: null, brut: 50, tare: 20, saisi_le: '' })).toBe(30);
    expect(netDeclare({ id: 'k', trip_id: 't', net: null, brut: 50, tare: null, saisi_le: '' })).toBeNull();
  });

  it('etats livres : livre, accepte, cloture, en litige', () => {
    expect(['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED'].every(estLivre)).toBe(true);
    expect(estLivre('IN_TRANSIT')).toBe(false);
    expect(estLivre(null)).toBe(false);
  });
});

describe('onglet du centre de suivi (R7-2)', () => {
  it('onglet de l adresse, sinon liste quand un filtre est porte, sinon vue d ensemble', () => {
    expect(ongletDepuisRequete({ onglet: 'rapports' })).toBe('rapports');
    expect(ongletDepuisRequete({ statut: 'validee' })).toBe('voyages');
    expect(ongletDepuisRequete({ camion: 'v1', date: '2026-12-08' })).toBe('voyages');
    expect(ongletDepuisRequete({ date: '2026-12-08', site: 's1' })).toBe('ensemble');
    expect(ongletDepuisRequete({ onglet: 'inconnu' })).toBe('ensemble');
  });
});

describe('rotations par camion (R7-2)', () => {
  const v = (id: string, camion: string | null, poste: string, rang: number | null): Voyage => ({
    id, reference: id, planned_date: '2026-12-08', vehicle_id: camion, driver_id: null, loader_vehicle_id: null,
    departure_site_id: null, arrival_site_id: null, shift_id: poste, shift_sequence: rang, etat: 'DELIVERED', etat_modifie_le: null,
    net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null, actual_departure_time: null, actual_arrival_time: null, notes: null,
  });
  it('regroupe par camion, ordonne par poste puis rang ; rang absent en fin', () => {
    const postes = new Map([['A', 'Poste A'], ['B', 'Poste B']]);
    const g = grouperParCamion([v('x3', 'c1', 'B', 1), v('x2', 'c1', 'A', 2), v('x1', 'c1', 'A', 1), v('x4', 'c1', 'A', null), v('y1', null, 'A', 1)],
      (id) => (id ? postes.get(id) ?? '—' : '—'));
    expect(g.map((x) => x.camion)).toEqual(['c1', null]);
    expect(g[0].rotations.map((r) => r.id)).toEqual(['x1', 'x2', 'x4', 'x3']);
  });
});
