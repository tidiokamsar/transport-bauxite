import { describe, expect, it } from 'vitest';
import {
  calculerCalage, coinsPlan, depuisMercator, distanceM, formaterErreur, lireAffine, longueurM, matriceCss, pixelVersLatLng, versMercator,
  type PointCalage,
} from './calage';
import { dessinVide, reduireDessin, sansFermeture, sommetsVersTexte, texteVersSommets } from './dessin';
import { lireCsvZones } from '../PlansSite/importZones';

// Points synthetiques (aucun lieu reel) : affine connue de 2 m par pixel,
// y vers le bas, origine Web Mercator arbitraire ; meme jeu que le test
// pgTAP 160.
const pt = (x: number, y: number, dx = 0): PointCalage => {
  const [lat, lng] = depuisMercator(-1335000 + 2 * x + dx, 1120000 - 2 * y);
  return { x, y, lat, lng };
};

describe('calage affine d’un plan (D-206)', () => {
  it('Mercator : aller-retour exact', () => {
    const [X, Y] = versMercator(10.5, -12.25);
    const [lat, lng] = depuisMercator(X, Y);
    expect(lat).toBeCloseTo(10.5, 10);
    expect(lng).toBeCloseTo(-12.25, 10);
  });

  it('retrouve l’affine par moindres carrés, résidus nuls', () => {
    const r = calculerCalage([pt(0, 0), pt(1000, 0), pt(0, 800), pt(900, 700)]);
    if ('erreur' in r) throw new Error(r.erreur);
    expect(r.transformation.a).toBeCloseTo(2, 6);
    expect(r.transformation.e).toBeCloseTo(-2, 6);
    expect(r.transformation.b).toBeCloseTo(0, 6);
    expect(r.transformation.d).toBeCloseTo(0, 6);
    expect(r.transformation.c).toBeCloseTo(-1335000, 2);
    expect(r.transformation.f).toBeCloseTo(1120000, 2);
    expect(r.erreurMax).toBeLessThan(0.01);
    expect(r.controle).toBe(true);
  });

  it('erreur résiduelle en mètres par point quand un point est décalé', () => {
    const r = calculerCalage([pt(0, 0), pt(1000, 0), pt(0, 800), pt(900, 700, 30)]);
    if ('erreur' in r) throw new Error(r.erreur);
    expect(r.residus).toHaveLength(4);
    expect(r.erreurMax).toBeGreaterThan(1);
    expect(r.erreurMax).toBeLessThan(30);
    expect(r.erreurRms).toBeLessThanOrEqual(r.erreurMax);
    // Le point decale porte le plus grand residu.
    expect(r.residus.indexOf(r.erreurMax)).toBe(3);
  });

  it('3 points : exact par construction, signalé sans contrôle', () => {
    const r = calculerCalage([pt(0, 0), pt(1000, 0), pt(0, 800, 50)]);
    if ('erreur' in r) throw new Error(r.erreur);
    expect(r.controle).toBe(false);
    expect(r.erreurMax).toBeLessThan(0.01);
  });

  it('refuse moins de 3 points, points alignés et coordonnées hors domaine', () => {
    expect(calculerCalage([pt(0, 0), pt(10, 0)])).toHaveProperty('erreur');
    expect(calculerCalage([pt(0, 0), pt(100, 100), pt(200, 200)])).toHaveProperty('erreur');
    expect(calculerCalage([{ x: 1, y: 1, lat: 95, lng: 0 }, pt(5, 1), pt(1, 9)])).toHaveProperty('erreur');
    expect(calculerCalage([{ x: -1, y: 1, lat: 1, lng: 0 }, pt(5, 1), pt(1, 9)])).toHaveProperty('erreur');
    expect(calculerCalage([pt(0, 0), pt(50000, 0), pt(0, 9)])).toHaveProperty('erreur');
  });

  it('matrice CSS : trois coins projetés, image posée exactement', () => {
    const r = calculerCalage([pt(0, 0), pt(1000, 0), pt(0, 800), pt(900, 700)]);
    if ('erreur' in r) throw new Error(r.erreur);
    // Projection de calque simulee : lineaire en Mercator (comme Leaflet a zoom fixe).
    const projeter = (lat: number, lng: number) => {
      const [X, Y] = versMercator(lat, lng);
      return { x: X / 4 + 100, y: -Y / 4 + 50 };
    };
    const [a, b, c, d, e, f] = matriceCss(r.transformation, 1000, 800, projeter);
    const reel = projeter(...pixelVersLatLng(r.transformation, 900, 700));
    expect(a * 900 + c * 700 + e).toBeCloseTo(reel.x, 4);
    expect(b * 900 + d * 700 + f).toBeCloseTo(reel.y, 4);
    expect(a).toBeCloseTo(0.5, 6);
    expect(d).toBeCloseTo(0.5, 6);
    expect(coinsPlan(r.transformation, 1000, 800)).toHaveLength(4);
  });

  it('distance et longueur : ordre de grandeur géodésique', () => {
    expect(distanceM(10, -12, 10.01, -12)).toBeGreaterThan(1100);
    expect(distanceM(10, -12, 10.01, -12)).toBeLessThan(1115);
    expect(longueurM([[10, -12], [10.01, -12], [10.02, -12]])).toBeCloseTo(2 * distanceM(10, -12, 10.01, -12), 3);
    expect(longueurM([[10, -12]])).toBe(0);
  });

  it('lecture de l’affine serveur et formats', () => {
    expect(lireAffine({ a: 1, b: 0, c: 2, d: 0, e: -1, f: 3 })).toEqual({ a: 1, b: 0, c: 2, d: 0, e: -1, f: 3 });
    expect(lireAffine({ a: 1 })).toBeNull();
    expect(lireAffine(null)).toBeNull();
    expect(formaterErreur(null)).toBe('non mesurée');
    expect(formaterErreur(12.4)).toBe('12 m');
  });
});

describe('outil de dessin (D-206)', () => {
  it('ajout, déplacement, retrait, annulation et rétablissement', () => {
    let e = dessinVide();
    e = reduireDessin(e, { type: 'ajouter', sommet: [1, 2] });
    e = reduireDessin(e, { type: 'ajouter', sommet: [3, 4] });
    e = reduireDessin(e, { type: 'deplacer', index: 1, sommet: [5, 6] });
    expect(e.sommets).toEqual([[1, 2], [5, 6]]);
    e = reduireDessin(e, { type: 'annuler' });
    expect(e.sommets).toEqual([[1, 2], [3, 4]]);
    e = reduireDessin(e, { type: 'retablir' });
    expect(e.sommets).toEqual([[1, 2], [5, 6]]);
    e = reduireDessin(e, { type: 'retirer', index: 0 });
    expect(e.sommets).toEqual([[5, 6]]);
    e = reduireDessin(e, { type: 'inserer', index: 0, sommet: [0, 0] });
    expect(e.sommets).toEqual([[0, 0], [5, 6]]);
    e = reduireDessin(e, { type: 'effacer' });
    expect(e.sommets).toEqual([]);
    e = reduireDessin(e, { type: 'annuler' });
    expect(e.sommets).toEqual([[0, 0], [5, 6]]);
    // Un nouveau geste vide le retablissement.
    e = reduireDessin(e, { type: 'ajouter', sommet: [7, 8] });
    expect(reduireDessin(e, { type: 'retablir' })).toBe(e);
    expect(reduireDessin(dessinVide(), { type: 'annuler' }).sommets).toEqual([]);
    expect(reduireDessin(e, { type: 'retirer', index: 9 })).toBe(e);
  });

  it('texte de saisie : aller-retour, lignes illisibles ignorées, fermeture retirée', () => {
    const t = sommetsVersTexte([[10.123456789, -12.5], [10.2, -12.6]]);
    expect(t).toBe('10.1234568, -12.5\n10.2, -12.6');
    expect(texteVersSommets(`${t}\nabc\n95, 0`)).toEqual([[10.1234568, -12.5], [10.2, -12.6]]);
    expect(sansFermeture([[1, 2], [3, 4], [5, 6], [1, 2]])).toEqual([[1, 2], [3, 4], [5, 6]]);
  });
});

describe('import CSV des noms de zones (D-206)', () => {
  it('lignes valides retenues, autres refusées avec motif, rien n’est complété', () => {
    const r = lireCsvZones('﻿code;type;libelle\nCH-01;point_chargement;Chargement nord\nST-01;Dépôt de réception (déchargement);Stock "A"\n'
      + 'XX;inconnu;Faux\nCH-01;atelier;Doublon\n;atelier;Sans code\nAT-01;atelier;\n"PB-01";pont_bascule;"Pont; bascule"\n');
    expect(r.lignes).toEqual([
      { rang: 2, code: 'CH-01', type: 'point_chargement', libelle: 'Chargement nord' },
      { rang: 3, code: 'ST-01', type: 'depot_reception', libelle: 'Stock A' },
      { rang: 8, code: 'PB-01', type: 'pont_bascule', libelle: 'Pont; bascule' },
    ]);
    expect(r.refusees.map((x) => [x.rang, x.motif.split(' ')[0]])).toEqual([[4, 'type'], [5, 'code'], [6, 'code'], [7, 'libellé']]);
  });

  it('virgule comme séparateur, sans en-tête', () => {
    expect(lireCsvZones('ZA-1,zone_attente,Attente camions').lignes).toEqual([{ rang: 1, code: 'ZA-1', type: 'zone_attente', libelle: 'Attente camions' }]);
    expect(lireCsvZones('').lignes).toEqual([]);
  });
});
