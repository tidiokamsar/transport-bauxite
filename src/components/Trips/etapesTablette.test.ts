import { describe, expect, it } from 'vitest';
import { delaiReceptionMinutes, ecartsEtape, libelleEtapeDeclaree, motifRejetValide, textePosition, type EtapeDeclaree } from './etapesTablette';

const base: EtapeDeclaree = {
  id: 'e1', trip_id: 't1', trip_reference: 'VYG-1', etat_voyage: 'ASSIGNED', etape: 'AT_LOADING', etat_depuis: 'ASSIGNED',
  confirmable: true, precedentes_en_attente: 0, vehicle_id: 'v1', immatriculation: 'RC-1', driver_id: 'c1', chauffeur_nom: 'Chauffeur',
  chauffeur_voyage_id: 'c1', capture_le: '2026-11-24T08:00:00Z', recu_le: '2026-11-24T08:01:00Z', latitude: 10.5, longitude: -13.5,
  precision_m: 8, position_capture_le: '2026-11-24T08:00:00Z', position_fournie: true, description: null, incoherences: [],
  appareil_identifiant: 'TAB-1', site_nom: 'Mine',
};

describe('etapes declarees par la tablette (D-213)', () => {
  it('declaration conforme : aucun ecart', () => {
    expect(ecartsEtape(base)).toEqual([]);
  });

  it('libelle de l\'etape tel que le cycle le nomme', () => {
    expect(libelleEtapeDeclaree('AT_LOADING')).toBe('Arrivé au chargement');
    expect(libelleEtapeDeclaree('INCONNUE')).toBe('INCONNUE');
  });

  it('etape non confirmable : etapes precedentes ou etat du voyage', () => {
    expect(ecartsEtape({ ...base, confirmable: false, precedentes_en_attente: 2 })[0]).toBe("Confirmer ou rejeter d'abord 2 étape(s) précédente(s)");
    expect(ecartsEtape({ ...base, confirmable: false, etat_voyage: 'LOADING' })[0]).toContain('En chargement');
  });

  it('incoherences, chauffeur different, reception tardive, position', () => {
    const e = ecartsEtape({
      ...base, incoherences: ['chauffeur_different_du_service', 'code_inconnu'], chauffeur_voyage_id: 'c2',
      recu_le: '2026-11-24T09:15:00Z', precision_m: 250,
    });
    expect(e).toContain('Chauffeur annoncé par la tablette différent du service ouvert');
    expect(e).toContain('code_inconnu');
    expect(e).toContain('Chauffeur du service différent de celui du voyage');
    expect(e).toContain('Reçue 75 min après la déclaration (envoi hors ligne)');
    expect(e).toContain('Position imprécise (± 250 m)');
    expect(ecartsEtape({ ...base, position_fournie: false, latitude: null, longitude: null })).toEqual(['Sans position de la tablette']);
  });

  it('delai de reception : minutes entieres, null si date illisible', () => {
    expect(delaiReceptionMinutes('2026-11-24T08:00:00Z', '2026-11-24T08:29:59Z')).toBe(29);
    expect(delaiReceptionMinutes('x', '2026-11-24T08:00:00Z')).toBeNull();
  });

  it('position : coordonnees, masquee (D-151) ou absente, jamais inventee', () => {
    expect(textePosition(base)).toBe('10.50000, -13.50000 ± 8 m');
    expect(textePosition({ ...base, latitude: null, longitude: null })).toBe('Fournie (non visible avec vos droits)');
    expect(textePosition({ ...base, position_fournie: false, latitude: null, longitude: null })).toBe('Aucune');
  });

  it('motif de rejet : 5 a 500 caracteres', () => {
    expect(motifRejetValide('  non  ')).toBe(false);
    expect(motifRejetValide('Pas encore charge')).toBe(true);
    expect(motifRejetValide('x'.repeat(501))).toBe(false);
  });
});
