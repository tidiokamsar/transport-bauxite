// Import d'une liste de noms de zones (D-206 proposee) : CSV simple
// « code ; type ; libelle » (separateur point-virgule, virgule ou tabulation,
// en-tete facultatif, guillemets admis). Lecture seule : le serveur
// (importer_zones_a_valider) controle de nouveau et n'enregistre que des
// lignes « a valider ». Aucune ligne n'est completee ni corrigee.

import { LIBELLES_TYPES_ZONE } from '../Carte/carte';

export interface LigneZone { rang: number; code: string; type: string; libelle: string }
export interface LigneRefusee { rang: number; texte: string; motif: string }

export const TYPES_ZONE = Object.keys(LIBELLES_TYPES_ZONE);
const CODE = /^[A-Za-z0-9][A-Za-z0-9._-]{0,39}$/;

/** Libelle francais du type (« Zone d'attente ») accepte a la place du code technique. */
const typeDepuis = (brut: string): string | null => {
  const t = brut.trim();
  if (TYPES_ZONE.includes(t)) return t;
  const bas = t.toLowerCase().replace(/[’']/g, '\'');
  const trouve = Object.entries(LIBELLES_TYPES_ZONE).find(([, l]) => l.toLowerCase().replace(/[’']/g, '\'') === bas);
  return trouve ? trouve[0] : null;
};

const decouper = (ligne: string, sep: string): string[] => {
  const champs: string[] = [];
  let courant = '';
  let guillemets = false;
  for (let i = 0; i < ligne.length; i++) {
    const c = ligne[i];
    if (c === '"') {
      if (guillemets && ligne[i + 1] === '"') { courant += '"'; i++; } else guillemets = !guillemets;
    } else if (c === sep && !guillemets) { champs.push(courant); courant = ''; } else courant += c;
  }
  champs.push(courant);
  return champs.map((x) => x.trim());
};

const separateur = (premiere: string): string =>
  premiere.includes(';') ? ';' : premiere.includes('\t') ? '\t' : ',';

export const lireCsvZones = (texte: string): { lignes: LigneZone[]; refusees: LigneRefusee[] } => {
  const brutes = texte.replace(/^\uFEFF/, '').split(/\r?\n/);
  const nonVides = brutes.map((t, i) => ({ t, rang: i + 1 })).filter((l) => l.t.trim() !== '');
  const lignes: LigneZone[] = [];
  const refusees: LigneRefusee[] = [];
  if (!nonVides.length) return { lignes, refusees };
  const sep = separateur(nonVides[0].t);
  const vus = new Set<string>();
  nonVides.forEach(({ t, rang }, i) => {
    const [code = '', type = '', ...reste] = decouper(t, sep);
    const libelle = reste.join(sep === '\t' ? ' ' : `${sep} `).trim();
    if (i === 0 && code.toLowerCase() === 'code' && type.toLowerCase() === 'type') return;
    const typeRetenu = typeDepuis(type);
    const motif = !CODE.test(code) ? 'code invalide (lettres, chiffres, point, tiret ; 40 au plus)'
      : !typeRetenu ? `type inconnu « ${type} »`
        : !libelle || libelle.length > 200 ? 'libellé vide ou trop long'
          : vus.has(code.toLowerCase()) ? 'code en double dans la liste' : null;
    if (motif) { refusees.push({ rang, texte: t, motif }); return; }
    vus.add(code.toLowerCase());
    lignes.push({ rang, code, type: typeRetenu as string, libelle });
  });
  return { lignes, refusees };
};
