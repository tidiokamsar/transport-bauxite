// Bareme de jauge d'une cuve (D-280, R4) : lecture du tableau colle depuis le
// document du fabricant ou un tableur, et memes controles que le serveur
// (definir_bareme_cuve) avant l'envoi. Le serveur reste juge : ce module ne
// fait qu'eviter un aller-retour pour une erreur de recopie evidente.
// Aucune valeur n'est completee ni extrapolee ici.

export interface PointBareme { hauteur_cm: number; volume_litres: number }

export interface LectureBareme { points: PointBareme[]; erreurs: string[] }

// Nombre ecrit a la francaise (virgule decimale, espaces de milliers) ou a
// l'anglaise (point decimal). Le \s de JavaScript couvre les espaces insecables.
// Refuse tout le reste.
export const lireNombreBareme = (brut: string): number | null => {
  const t = brut.replace(/\s/g, '').replace(',', '.');
  if (!/^-?\d+(\.\d+)?$/.test(t)) return null;
  const n = Number(t);
  return Number.isFinite(n) ? n : null;
};

// Une ligne par point : hauteur puis volume, separes par une tabulation (collage
// depuis un tableur), un point-virgule ou des espaces. Une premiere ligne de
// titres (avec des lettres) est ignoree ; toute autre ligne illisible est
// signalee avec son numero.
export const lireTableauBareme = (texte: string): LectureBareme => {
  const points: PointBareme[] = [];
  const erreurs: string[] = [];
  const lignes = texte.split(/\r?\n/);
  let premiere = true;
  lignes.forEach((ligne, i) => {
    const brute = ligne.trim();
    if (!brute) return;
    const estPremiere = premiere;
    premiere = false;
    const morceaux = brute.includes('\t') || brute.includes(';')
      ? brute.split(/[\t;]/).map((x) => x.trim()).filter((x) => x !== '')
      : brute.split(/\s+/);
    if (morceaux.length !== 2) {
      if (estPremiere && /[a-zA-Z]/.test(brute)) return;
      erreurs.push(`Ligne ${i + 1} : deux valeurs attendues (hauteur en cm, volume en litres).`);
      return;
    }
    const h = lireNombreBareme(morceaux[0]);
    const v = lireNombreBareme(morceaux[1]);
    if (h === null || v === null) {
      if (estPremiere && /[a-zA-Z]/.test(brute)) return;
      erreurs.push(`Ligne ${i + 1} : nombre illisible.`);
      return;
    }
    points.push({ hauteur_cm: h, volume_litres: v });
  });
  return { points, erreurs };
};

// Memes regles que definir_bareme_cuve : au moins deux points, hauteur
// strictement positive, volume positif ou nul, hauteurs uniques, volume
// strictement croissant avec la hauteur.
export const erreursBareme = (points: PointBareme[]): string[] => {
  const erreurs: string[] = [];
  if (points.length < 2) erreurs.push('Au moins deux points hauteur / volume.');
  if (points.some((p) => !(p.hauteur_cm > 0))) erreurs.push('Chaque hauteur doit être strictement positive.');
  if (points.some((p) => !(p.volume_litres >= 0))) erreurs.push('Chaque volume doit être positif ou nul.');
  const hauteurs = new Set<number>();
  const doublons = new Set<number>();
  for (const p of points) {
    if (hauteurs.has(p.hauteur_cm)) doublons.add(p.hauteur_cm);
    hauteurs.add(p.hauteur_cm);
  }
  if (doublons.size > 0) erreurs.push(`Hauteur en double : ${[...doublons].join(', ')} cm.`);
  const tries = trierBareme(points);
  for (let i = 1; i < tries.length; i += 1) {
    if (tries[i].hauteur_cm !== tries[i - 1].hauteur_cm && tries[i].volume_litres <= tries[i - 1].volume_litres) {
      erreurs.push(`Le volume doit croître avec la hauteur : ${tries[i].hauteur_cm} cm donne ${tries[i].volume_litres} L, pas plus que ${tries[i - 1].hauteur_cm} cm.`);
      break;
    }
  }
  return erreurs;
};

export const trierBareme = (points: PointBareme[]): PointBareme[] =>
  [...points].sort((a, b) => a.hauteur_cm - b.hauteur_cm);

// Avertissement seulement (le serveur ne l'exige pas) : un bareme dont le
// volume maximal depasse la capacite declaree trahit souvent une erreur
// d'unite ou de cuve.
export const avertissementCapacite = (points: PointBareme[], capacite: number | null): string | null => {
  if (!capacite || points.length === 0) return null;
  const max = Math.max(...points.map((p) => p.volume_litres));
  return max > capacite
    ? `Le volume maximal du barème (${max} L) dépasse la capacité déclarée de la cuve (${capacite} L) : vérifier l'unité et la cuve.`
    : null;
};
