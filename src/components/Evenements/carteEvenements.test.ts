import { describe, expect, it } from 'vitest';
import {
  CATEGORIES, CATEGORIE_DU_TYPE, ageSecondes, aPosition, assemblerPoints, defautsParCamion, filtrerPoints, libelleOrigine,
  pointDEvenement, statutEvenement, type EvenementCarte, type ImmobilisationCarte,
} from './carteEvenements';

// Carte des evenements (D-242) : aucune position inventee, position marquee
// « a l'heure de la declaration », sans position = liste a part.

const ev = (x: Partial<EvenementCarte> = {}): EvenementCarte => ({
  id: 'e1', type: 'panne', type_libelle: 'Panne mecanique', statut: 'a_qualifier', vehicle_id: 'v1', immatriculation: 'C1',
  site_id: 's1', site_nom: 'Mine', description: null, latitude: 10.9, longitude: -13.8, precision_m: 8,
  position_capture_le: '2026-11-29T05:00:00Z', position_fournie: true, capture_le: '2026-11-29T05:00:00Z', recu_le: '2026-11-29T05:01:00Z',
  objet_type: null, objet_id: null, ...x,
});
const immo = (x: Partial<ImmobilisationCarte> = {}): ImmobilisationCarte => ({
  id: 'i1', vehicle_id: 'v2', immatriculation: 'C2', site_id: 's1', site_nom: 'Mine', cause: 'panne', description: 'Panne', statut: 'ouverte',
  debut: '2026-11-29T04:00:00Z', declare_le: '2026-11-29T04:10:00Z', evenement_id: null, evenement_statut: null,
  position_source: 'gps', latitude: 10.8, longitude: -13.7, precision_m: 5, position_capture_le: '2026-11-29T04:05:00Z',
  position_qualite: 'bonne', position_masquee: false, ...x,
});

describe('carte des evenements (D-242)', () => {
  it('chaque type porte une categorie de la legende', () => {
    for (const c of Object.values(CATEGORIE_DU_TYPE)) expect(CATEGORIES[c]).toBeDefined();
    expect(CATEGORIE_DU_TYPE.probleme_pneumatique).toBe('pneu');
    expect(CATEGORIE_DU_TYPE.arret_debut).toBe('arret');
    expect(CATEGORIE_DU_TYPE.demande_assistance).toBe('aide');
    expect(CATEGORIE_DU_TYPE.arret_fin).toBeUndefined();
  });

  it('type hors carte ignore', () => {
    expect(pointDEvenement(ev({ type: 'message_chauffeur' }))).toBeNull();
  });

  it('statut rattache quand l\'evenement qualifie porte un objet metier', () => {
    expect(statutEvenement({ statut: 'qualifie', objet_type: 'incident' })).toBe('rattache');
    expect(statutEvenement({ statut: 'qualifie', objet_type: null })).toBe('qualifie');
    expect(statutEvenement({ statut: 'a_qualifier', objet_type: null })).toBe('a_qualifier');
  });

  it('position masquee distinguee d\'une position absente, jamais estimee', () => {
    const masquee = pointDEvenement(ev({ latitude: null, longitude: null, position_capture_le: null, position_fournie: true }))!;
    expect(aPosition(masquee)).toBe(false);
    expect(masquee.position_masquee).toBe(true);
    expect(libelleOrigine(masquee)).toContain('non visible');
    const absente = pointDEvenement(ev({ latitude: null, longitude: null, position_capture_le: null, position_fournie: false }))!;
    expect(absente.position_masquee).toBe(false);
    expect(libelleOrigine(absente)).toContain('aucune position n\'est estimée');
  });

  it('libelle de position : toujours a l\'heure de la declaration, jamais en direct', () => {
    const points = assemblerPoints([ev()], [immo()]);
    for (const p of points) {
      expect(libelleOrigine(p)).toContain('à l\'heure de la déclaration');
      expect(libelleOrigine(p).toLowerCase()).not.toContain('direct');
    }
    expect(points.find((p) => p.nature === 'immobilisation')!.origine_position).toBe('gps');
  });

  it('declaration rattachee a une immobilisation affichee : un seul point', () => {
    const points = assemblerPoints([ev({ objet_type: 'immobilisation', objet_id: 'i1', statut: 'qualifie' }), ev({ id: 'e2' })], [immo()]);
    expect(points.map((p) => p.cle)).toEqual(['e:e2', 'i:i1']);
  });

  it('immobilisation sans position : point sans coordonnees (liste a part)', () => {
    const [p] = assemblerPoints([], [immo({ position_source: null, latitude: null, longitude: null, position_capture_le: null })]);
    expect(aPosition(p)).toBe(false);
    expect(p.position_capture_le).toBeNull();
  });

  it('filtres type, statut, site et camion', () => {
    const points = assemblerPoints([ev(), ev({ id: 'e2', type: 'accident', vehicle_id: 'v3', site_id: 's2' })], [immo()]);
    expect(filtrerPoints(points, { categorie: 'accident', statut: '', site: '', camion: '' }).map((p) => p.id)).toEqual(['e2']);
    expect(filtrerPoints(points, { categorie: '', statut: 'ouverte', site: '', camion: '' }).map((p) => p.id)).toEqual(['i1']);
    expect(filtrerPoints(points, { categorie: '', statut: '', site: 's1', camion: 'v1' }).map((p) => p.id)).toEqual(['e1']);
  });

  it('age : null si heure inconnue, jamais zero par defaut', () => {
    const maintenant = new Date('2026-11-29T06:00:00Z');
    expect(ageSecondes(null, maintenant)).toBeNull();
    expect(ageSecondes('2026-11-29T05:00:00Z', maintenant)).toBe(3600);
  });

  it('defauts regroupes par camion', () => {
    const m = defautsParCamion([
      { id: 'd1', vehicle_id: 'v1', libelle: 'Feux', bloquant: false, dernier_constat_le: '2026-11-29T05:00:00Z', nb_constats: 1, immobilisation_id: null },
      { id: 'd2', vehicle_id: 'v1', libelle: 'Freins', bloquant: true, dernier_constat_le: '2026-11-29T05:00:00Z', nb_constats: 2, immobilisation_id: null },
    ]);
    expect(m.get('v1')?.map((d) => d.id)).toEqual(['d1', 'd2']);
  });
});
