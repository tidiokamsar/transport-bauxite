import { describe, expect, it } from 'vitest';
import {
  ATTRIBUTION_OSM, COULEURS_DEFAUT, TUILES_OSM, attributionTuiles, coordonneesVersGeoJSON, formaterAge, formaterCap, formaterDuree, fusionnerCouleurs, geoJSONVersTexte,
  lireGeoJSON, pointsDe, urlTuiles,
} from './carte';

describe('carte commune (D-156)', () => {
  it('fond de carte : build, puis reglage serveur, puis OSM', () => {
    expect(urlTuiles(null, undefined)).toBe(TUILES_OSM);
    expect(urlTuiles('https://tuiles.exemple/{z}/{x}/{y}.png', undefined)).toBe('https://tuiles.exemple/{z}/{x}/{y}.png');
    expect(urlTuiles('https://a/{z}/{x}/{y}.png', 'https://b/{z}/{x}/{y}.png')).toBe('https://b/{z}/{x}/{y}.png');
    expect(urlTuiles('http://non-chiffre/{z}/{x}/{y}.png', '')).toBe(TUILES_OSM);
  });

  it('attribution OSM conservee pour des tuiles auto-hebergees (ODbL, T6-14)', () => {
    expect(attributionTuiles(TUILES_OSM)).toBe(ATTRIBUTION_OSM);
    expect(attributionTuiles('https://sigtb.exemple/tuiles/{z}/{x}/{y}.png')).toContain(ATTRIBUTION_OSM);
  });

  it('couleurs : reglage valide applique, valeur invalide ignoree', () => {
    const c = fusionnerCouleurs({ mouvement: '#00ff00', arret: 'rouge' });
    expect(c.mouvement).toBe('#00ff00');
    expect(c.arret).toBe(COULEURS_DEFAUT.arret);
  });

  it('age et cap : absence affichee, jamais une valeur inventee', () => {
    expect(formaterAge(null)).toBe('heure de capture inconnue');
    expect(formaterAge(42)).toBe('il y a 42 s');
    expect(formaterAge(3720)).toBe('il y a 1 h 2 min');
    expect(formaterCap(null)).toBe('non fourni');
    expect(formaterCap(90)).toBe('90° E');
  });
});

describe('formes du referentiel geographique (D-158)', () => {
  it('liste de coordonnees : polygone ferme, longitude puis latitude', () => {
    const r = coordonneesVersGeoJSON('7.60, -8.40\n7.60; -8.39\n7.61 -8.39', 'polygone');
    expect(r.geometrie).toEqual({ type: 'Polygon', coordinates: [[[-8.4, 7.6], [-8.39, 7.6], [-8.39, 7.61], [-8.4, 7.6]]] });
    expect(coordonneesVersGeoJSON('7.6, -8.4\n7.6, -8.4\n7.61, -8.39', 'polygone').erreur).toMatch(/3 sommets/);
    expect(coordonneesVersGeoJSON('7.6, -8.4\nabc', 'ligne').erreur).toMatch(/Ligne 2/);
    expect(coordonneesVersGeoJSON('95, -8.4\n7.6, -8.4', 'ligne').erreur).toMatch(/WGS 84/);
  });

  it('GeoJSON importe : Feature ou collection a une entite ; aller-retour texte', () => {
    const poly = { type: 'Polygon', coordinates: [[[-8.4, 7.6], [-8.39, 7.6], [-8.39, 7.61], [-8.4, 7.6]]] };
    expect(lireGeoJSON(JSON.stringify({ type: 'FeatureCollection', features: [{ type: 'Feature', geometry: poly }] })).geometrie).toEqual(poly);
    expect(lireGeoJSON('{"type":"FeatureCollection","features":[{},{}]}').erreur).toMatch(/2 entités/);
    expect(lireGeoJSON('pas du json').erreur).toMatch(/illisible/);
    expect(geoJSONVersTexte(poly)).toBe('7.6, -8.4\n7.6, -8.39\n7.61, -8.39');
    expect(pointsDe(poly)).toHaveLength(4);
  });

  it('duree : inconnue affichee, jamais 0 par defaut', () => {
    expect(formaterDuree(null)).toBe('inconnue');
    expect(formaterDuree(600)).toBe('10 min');
    expect(formaterDuree(3900)).toBe('1 h 05');
  });
});
