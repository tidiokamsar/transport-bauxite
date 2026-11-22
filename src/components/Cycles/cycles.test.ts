import { describe, expect, it } from 'vitest';
import { formaterDureeCycle, formaterValeur, lignesExportRotations, serieIndicateur, type IndicateurCycle, type RotationCycle } from './cycles';

describe('cycles (D-162)', () => {
  it('une duree inconnue reste inconnue, jamais 0', () => {
    expect(formaterDureeCycle(null)).toBe('inconnue');
    expect(formaterDureeCycle(900)).toBe('15 min');
    expect(formaterValeur(null, 'min')).toBe('sans données');
  });

  it('export des rotations : phase inconnue vide, nature conservee', () => {
    const r = { reference: 'T1', planned_date: '2001-03-10', etat: 'DELIVERED', immatriculation: 'C1', chauffeur_nom: null, shift_nom: null,
      site_nom: null, destination_nom: null, point_chargement: null, approche_s: 900, approche_nature: 'calculee', transport_s: null,
      transport_nature: 'inconnue', km_vide: null, km_vide_complet: null, calcule_le: 'x' } as unknown as RotationCycle;
    const [l] = lignesExportRotations([r]);
    expect(l.approche_min).toBe(15);
    expect(l.transport_min).toBe('');
    expect(l.transport_nature).toBe('inconnue');
  });

  it('serie du graphique : moyennes connues seulement, triees', () => {
    const base = { indicateur: 'attente_chargement', fiabilite_pct: 50, couvertes: 1, rotations: 2 } as IndicateurCycle;
    const s = serieIndicateur([
      { ...base, cle: 'a', libelle: 'A', moyenne: 5 }, { ...base, cle: 'b', libelle: 'B', moyenne: 12 }, { ...base, cle: 'c', libelle: 'C', moyenne: null },
    ], 'attente_chargement');
    expect(s.map((x) => x.libelle)).toEqual(['B', 'A']);
  });
});
