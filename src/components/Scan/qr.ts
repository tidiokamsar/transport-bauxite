import qrcode from 'qrcode-generator';

// Matrice d'un QR code (D-219) : bibliotheque qrcode-generator (MIT, sans
// dependance, version figee), seule dependance ajoutee par le lot. Le rendu
// est un trace SVG vectoriel, net a l'impression quelle que soit la taille.

export interface MatriceQr {
  /** Nombre de modules par cote (hors marge). */
  taille: number;
  /** Modules sombres, ligne par ligne. */
  sombre: (ligne: number, colonne: number) => boolean;
}

/**
 * Matrice du QR d'un texte ASCII (adresse de fiche). Niveau de correction
 * M (15 %) : resiste a une etiquette un peu salie sans trop grossir le code.
 */
export const matriceQr = (texte: string): MatriceQr => {
  if (!texte) throw new Error('Contenu de QR vide.');
  if (/[^\x20-\x7e]/.test(texte)) throw new Error('Contenu de QR non ASCII : adresse attendue.');
  const qr = qrcode(0, 'M');
  qr.addData(texte, 'Byte');
  qr.make();
  return { taille: qr.getModuleCount(), sombre: (l, c) => qr.isDark(l, c) };
};

/** Marge blanche reglementaire (zone de silence) en modules. */
export const MARGE_QR = 4;

/** Chemin SVG des modules sombres (coordonnees en modules, marge comprise). */
export const cheminSvgQr = (m: MatriceQr): string => {
  const segments: string[] = [];
  for (let l = 0; l < m.taille; l += 1) {
    for (let c = 0; c < m.taille; c += 1) {
      if (m.sombre(l, c)) segments.push(`M${c + MARGE_QR} ${l + MARGE_QR}h1v1h-1z`);
    }
  }
  return segments.join('');
};
