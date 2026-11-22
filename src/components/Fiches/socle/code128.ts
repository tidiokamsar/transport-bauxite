// Code-barres Code 128 (jeu B) du numero de fiche (D-138), sans dependance :
// lisible par une douchette, qui tape le numero puis Entree dans le champ
// « Saisir une fiche ». Table normalisee ISO/IEC 15417 : largeurs des barres
// et des espaces, en modules, pour les valeurs 0 a 106 (106 = arret).

const MOTIFS = [
  '212222', '222122', '222221', '121223', '121322', '131222', '122213', '122312', '132212', '221213',
  '221312', '231212', '112232', '122132', '122231', '113222', '123122', '123221', '223211', '221132',
  '221231', '213212', '223112', '312131', '311222', '321122', '321221', '312212', '322112', '322211',
  '212123', '212321', '232121', '111323', '131123', '131321', '112313', '132113', '132311', '211313',
  '231113', '231311', '112133', '112331', '132131', '113123', '113321', '133121', '313121', '211331',
  '231131', '213113', '213311', '213131', '311123', '311321', '331121', '312113', '312311', '332111',
  '314111', '221411', '431111', '111224', '111422', '121124', '121421', '141122', '141221', '112214',
  '112412', '122114', '122411', '142112', '142211', '241211', '221114', '413111', '241112', '134111',
  '111242', '121142', '121241', '114212', '124112', '124211', '411212', '421112', '421211', '212141',
  '214121', '412121', '111143', '111341', '131141', '114113', '114311', '411113', '411311', '113141',
  '114131', '311141', '411131', '211412', '211214', '211232', '2331112',
];
const DEPART_B = 104;
const ARRET = 106;

/** Le texte s'encode en jeu B (ASCII imprimable). */
export const encodable = (texte: string) => texte.length > 0 && [...texte].every((c) => c.charCodeAt(0) >= 32 && c.charCodeAt(0) <= 126);

/** Valeurs Code 128 : depart B, caracteres, cle de controle (modulo 103), arret. */
export const valeursCode128 = (texte: string): number[] => {
  if (!encodable(texte)) throw new Error('Texte non encodable en Code 128 (jeu B)');
  const donnees = [...texte].map((c) => c.charCodeAt(0) - 32);
  const cle = donnees.reduce((s, v, i) => s + v * (i + 1), DEPART_B) % 103;
  return [DEPART_B, ...donnees, cle, ARRET];
};

/** Barres a tracer : abscisse et largeur en modules (zones blanches de 10 modules incluses). */
export const barresCode128 = (texte: string): { barres: { x: number; l: number }[]; largeur: number } => {
  const barres: { x: number; l: number }[] = [];
  let x = 10;
  for (const v of valeursCode128(texte)) {
    [...MOTIFS[v]].forEach((w, i) => {
      const l = Number(w);
      if (i % 2 === 0) barres.push({ x, l });
      x += l;
    });
  }
  return { barres, largeur: x + 10 };
};
