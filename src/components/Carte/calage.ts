// Calage d'un plan de site (D-206 proposee) : transformation affine des
// pixels de l'image vers les metres Web Mercator (EPSG:3857, repere de la
// carte Leaflet), par moindres carres sur des donnees centrees. Meme calcul
// que la fonction serveur plan_calculer_calage, seule juge : ce module sert
// a l'apercu immediat et a la couche d'affichage. Aucune valeur par defaut :
// sans points, pas de calage.

export interface PointCalage {
  /** Pixel de l'image : x vers la droite, y vers le bas, origine en haut a gauche. */
  x: number;
  y: number;
  lat: number;
  lng: number;
  libelle?: string | null;
}

/** X = a x + b y + c ; Y = d x + e y + f (metres EPSG:3857). */
export interface Affine { a: number; b: number; c: number; d: number; e: number; f: number }

export interface ResultatCalage {
  transformation: Affine;
  /** Ecart en metres au sol entre le point de carte saisi et le pixel transforme, par point. */
  residus: number[];
  erreurMax: number;
  erreurRms: number;
  /** false avec 3 points : le calage est exact par construction, l'erreur ne controle rien. */
  controle: boolean;
}

export const RAYON_MERCATOR = 6378137;
const RAYON_MOYEN = 6371008.8;

export const versMercator = (lat: number, lng: number): [number, number] => [
  RAYON_MERCATOR * (lng * Math.PI / 180),
  RAYON_MERCATOR * Math.log(Math.tan(Math.PI / 4 + (lat * Math.PI / 180) / 2)),
];

export const depuisMercator = (X: number, Y: number): [number, number] => [
  (2 * Math.atan(Math.exp(Y / RAYON_MERCATOR)) - Math.PI / 2) * 180 / Math.PI,
  (X / RAYON_MERCATOR) * 180 / Math.PI,
];

/** Distance au sol (haversine, sphere moyenne) : apercu ; le serveur mesure sur l'ellipsoide. */
export const distanceM = (lat1: number, lng1: number, lat2: number, lng2: number): number => {
  const r = Math.PI / 180;
  const dLat = (lat2 - lat1) * r;
  const dLng = (lng2 - lng1) * r;
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(lat1 * r) * Math.cos(lat2 * r) * Math.sin(dLng / 2) ** 2;
  return 2 * RAYON_MOYEN * Math.asin(Math.min(1, Math.sqrt(h)));
};

/** Longueur d'une ligne [lat, lng][] en metres (apercu du dessin). */
export const longueurM = (points: [number, number][]): number =>
  points.slice(1).reduce((s, p, i) => s + distanceM(points[i][0], points[i][1], p[0], p[1]), 0);

export const pixelVersLatLng = (t: Affine, x: number, y: number): [number, number] =>
  depuisMercator(t.a * x + t.b * y + t.c, t.d * x + t.e * y + t.f);

/** Controle d'un point saisi ; message, ou null. */
export const controlerPoint = (p: PointCalage): string | null => {
  if (![p.x, p.y, p.lat, p.lng].every(Number.isFinite)) return 'Coordonnées incomplètes.';
  if (p.x < 0 || p.y < 0 || p.x > 40000 || p.y > 40000) return 'Point hors de l’image (pixels de 0 à 40000).';
  if (Math.abs(p.lat) > 85 || Math.abs(p.lng) > 180) return 'Latitude ou longitude hors domaine.';
  return null;
};

export const calculerCalage = (points: PointCalage[]): ResultatCalage | { erreur: string } => {
  const n = points.length;
  if (n < 3) return { erreur: 'Au moins 3 paires de points sont nécessaires (4 ou plus pour mesurer l’erreur).' };
  for (const p of points) {
    const refus = controlerPoint(p);
    if (refus) return { erreur: refus };
  }
  const g = points.map((p) => versMercator(p.lat, p.lng));
  const mx = points.reduce((s, p) => s + p.x, 0) / n;
  const my = points.reduce((s, p) => s + p.y, 0) / n;
  const mX = g.reduce((s, q) => s + q[0], 0) / n;
  const mY = g.reduce((s, q) => s + q[1], 0) / n;
  let suu = 0, suv = 0, svv = 0, sux = 0, svx = 0, suy = 0, svy = 0;
  points.forEach((p, i) => {
    const u = p.x - mx; const v = p.y - my;
    const X = g[i][0] - mX; const Y = g[i][1] - mY;
    suu += u * u; suv += u * v; svv += v * v;
    sux += u * X; svx += v * X; suy += u * Y; svy += v * Y;
  });
  const det = suu * svv - suv * suv;
  if (suu <= 0 || svv <= 0 || det <= 1e-9 * suu * svv) {
    return { erreur: 'Points de l’image alignés ou confondus : choisissez au moins 3 points écartés et non alignés.' };
  }
  const a = (sux * svv - svx * suv) / det;
  const b = (suu * svx - suv * sux) / det;
  const d = (suy * svv - svy * suv) / det;
  const e = (suu * svy - suv * suy) / det;
  if (Math.abs(a * e - b * d) <= 1e-9 * (a * a + b * b + d * d + e * e)) {
    return { erreur: 'Points de la carte alignés ou confondus : la transformation serait dégénérée.' };
  }
  const t: Affine = { a, b, c: mX - a * mx - b * my, d, e, f: mY - d * mx - e * my };
  const residus = points.map((p) => {
    const [lat, lng] = pixelVersLatLng(t, p.x, p.y);
    return distanceM(lat, lng, p.lat, p.lng);
  });
  const erreurMax = Math.max(...residus);
  const erreurRms = Math.sqrt(residus.reduce((s, r) => s + r * r, 0) / n);
  return { transformation: t, residus, erreurMax, erreurRms, controle: n > 3 };
};

/**
 * Matrice CSS (transform: matrix(a, b, c, d, e, f), origine 0 0) qui pose
 * une image de largeur x hauteur pixels sur la carte. `projeter` rend le
 * point de calque Leaflet d'une latitude et longitude (map.latLngToLayerPoint) :
 * a zoom fixe il est affine en Mercator, trois coins suffisent donc.
 */
export const matriceCss = (
  t: Affine, largeur: number, hauteur: number,
  projeter: (lat: number, lng: number) => { x: number; y: number },
): [number, number, number, number, number, number] => {
  const o = projeter(...pixelVersLatLng(t, 0, 0));
  const ex = projeter(...pixelVersLatLng(t, largeur, 0));
  const ey = projeter(...pixelVersLatLng(t, 0, hauteur));
  return [(ex.x - o.x) / largeur, (ex.y - o.y) / largeur, (ey.x - o.x) / hauteur, (ey.y - o.y) / hauteur, o.x, o.y];
};

/** Coins de l'image en [lat, lng] (cadrage de la carte sur le plan). */
export const coinsPlan = (t: Affine, largeur: number, hauteur: number): [number, number][] =>
  [[0, 0], [largeur, 0], [largeur, hauteur], [0, hauteur]].map(([x, y]) => pixelVersLatLng(t, x, y));

/** Affine lue du serveur (jsonb) ; null si incomplete. */
export const lireAffine = (j: unknown): Affine | null => {
  const o = j as Record<string, unknown> | null;
  if (!o) return null;
  const v = ['a', 'b', 'c', 'd', 'e', 'f'].map((k) => Number(o[k]));
  if (!v.every(Number.isFinite)) return null;
  const [a, b, c, d, e, f] = v;
  return { a, b, c, d, e, f };
};

/** Erreur lisible en metres ; null = non mesuree. */
export const formaterErreur = (m: number | null | undefined): string => {
  if (m === null || m === undefined || !Number.isFinite(m)) return 'non mesurée';
  if (m < 10) return `${m.toLocaleString('fr-FR', { maximumFractionDigits: 2 })} m`;
  return `${Math.round(m).toLocaleString('fr-FR')} m`;
};
