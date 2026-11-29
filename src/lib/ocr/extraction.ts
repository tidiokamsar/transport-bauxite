// Extraction des champs d'un ticket de pesee a partir du texte reconnu par
// l'OCR (D-243). Fonctions pures, testees par vitest. Le gabarit (expressions
// et zones par champ) vient de la table ocr_gabarits ; rien n'est code en dur
// pour un modele de ticket. Un champ non lu reste vide (null) : jamais de
// valeur par defaut, jamais de valeur devinee. Le serveur refait les
// controles a la confirmation ; ceux d'ici ne servent qu'a l'affichage.

export const CHAMPS_OCR = ['ticket', 'date', 'heure', 'immatriculation', 'brut', 'tare', 'net', 'unite', 'site'] as const;
export type ChampOcr = (typeof CHAMPS_OCR)[number];

export const LIBELLES_CHAMPS: Record<ChampOcr, string> = {
  ticket: 'Numéro du ticket',
  date: 'Date de pesée',
  heure: 'Heure de pesée',
  immatriculation: 'Immatriculation',
  brut: 'Poids brut',
  tare: 'Tare',
  net: 'Poids net',
  unite: 'Unité',
  site: 'Site ou pont-bascule',
};

/** Zone d'un champ, en fraction de l'image (0 a 1). */
export type ZoneOcr = { gauche: number; haut: number; largeur: number; hauteur: number };
export type RegleChamp = { regex?: string; drapeaux?: string; zone?: ZoneOcr };
export type ReglesGabarit = { separateur_decimal?: ',' | '.'; champs: Partial<Record<ChampOcr, RegleChamp>> };
export type MotOcr = { texte: string; confiance: number };
export type ChampPropose = { valeur: string | null; confiance: number | null };
export type Proposition = Record<ChampOcr, ChampPropose>;
export type NiveauControle = 'ok' | 'attention' | 'bloquant';
export type Controle = { code: string; niveau: NiveauControle; detail: string };

const POIDS: ChampOcr[] = ['brut', 'tare', 'net'];

/** Expression du gabarit appliquee au texte ; groupe 1 s'il existe. null si rien ou expression invalide. */
export const appliquerRegle = (texte: string, regle: RegleChamp | undefined): string | null => {
  if (!regle?.regex) return null;
  let re: RegExp;
  try {
    re = new RegExp(regle.regex, (regle.drapeaux ?? '').replace(/[^imsu]/g, ''));
  } catch {
    return null;
  }
  const m = re.exec(texte);
  if (!m) return null;
  const v = (m[1] ?? m[0]).replace(/\s+/g, ' ').trim();
  return v === '' ? null : v;
};

/** Poids en texte canonique (point decimal), ou null si illisible. */
export const normaliserPoids = (s: string | null, separateur: ',' | '.' = ','): string | null => {
  if (s === null) return null;
  let v = s.replace(/\s+/g, '');
  v = separateur === ',' ? v.replace(/\./g, '').replace(',', '.') : v.replace(/,/g, '');
  return /^\d+(\.\d+)?$/.test(v) ? v : null;
};

export const normaliserImmatriculation = (s: string | null): string | null => {
  if (s === null) return null;
  const v = s.toUpperCase().replace(/\s+/g, ' ').trim();
  return v === '' ? null : v;
};

/** Unite lue : « t » ou « kg » ; null si absente ou autre. */
export const normaliserUnite = (s: string | null): 't' | 'kg' | null => {
  if (s === null) return null;
  const v = s.trim().toUpperCase();
  if (v === 'KG') return 'kg';
  if (v === 'T' || v === 'TONNE' || v === 'TONNES') return 't';
  return null;
};

const sansAccents = (s: string) => s.normalize('NFD').replace(/[̀-ͯ]/g, '').toUpperCase();

/**
 * Confiance d'une valeur : moyenne des confiances des mots reconnus qui la
 * composent. null si aucun mot ne correspond (la confiance est alors
 * inconnue, jamais supposee).
 */
export const confianceDe = (valeur: string | null, mots: MotOcr[]): number | null => {
  if (valeur === null || mots.length === 0) return null;
  const morceaux = sansAccents(valeur).split(/\s+/).filter((x) => x.length > 0);
  const trouves: number[] = [];
  for (const m of morceaux) {
    const mot = mots.find((w) => {
      const t = sansAccents(w.texte).replace(/[^A-Z0-9.,/:-]/g, '');
      return t.length > 0 && (t.includes(m) || m.includes(t));
    });
    if (mot) trouves.push(mot.confiance);
  }
  if (trouves.length === 0) return null;
  return Math.round(trouves.reduce((a, b) => a + b, 0) / trouves.length);
};

/**
 * Champs proposes depuis le texte entier, ou depuis le texte d'une zone
 * quand le gabarit en definit une (textesZones). Une zone sans expression
 * donne sa premiere ligne non vide.
 */
export const extraireChamps = (
  texte: string,
  regles: ReglesGabarit,
  mots: MotOcr[] = [],
  textesZones: Partial<Record<ChampOcr, string>> = {},
): Proposition => {
  const sep = regles.separateur_decimal ?? ',';
  const source = texte.replace(/\r/g, '');
  const sortie = {} as Proposition;
  for (const champ of CHAMPS_OCR) {
    const regle = regles.champs?.[champ];
    const zone = textesZones[champ];
    let brut: string | null;
    if (zone !== undefined) {
      brut = regle?.regex ? appliquerRegle(zone, regle) : (zone.split('\n').map((l) => l.trim()).find((l) => l !== '') ?? null);
    } else {
      brut = appliquerRegle(source, regle);
    }
    let valeur: string | null = brut;
    if (POIDS.includes(champ)) valeur = normaliserPoids(brut, sep);
    else if (champ === 'immatriculation') valeur = normaliserImmatriculation(brut);
    else if (champ === 'unite') valeur = normaliserUnite(brut);
    else if (champ === 'ticket') valeur = brut === null ? null : brut.toUpperCase();
    sortie[champ] = { valeur, confiance: valeur === null ? null : confianceDe(brut, mots) };
  }
  return sortie;
};

/** Nombre de champs lus (valeur non vide). */
export const champsLus = (p: Proposition): number => CHAMPS_OCR.filter((c) => p[c].valeur !== null).length;

/**
 * Date et heure lues -> valeur d'un champ datetime-local (AAAA-MM-JJTHH:MM),
 * ou null si l'une manque ou est invalide. Annee sur deux chiffres : 20AA.
 */
export const dateHeureLocale = (date: string | null, heure: string | null): string | null => {
  if (!date || !heure) return null;
  const d = /^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2}|\d{4})$/.exec(date.trim());
  const h = /^(\d{1,2})\s?[:hH]\s?(\d{2})/.exec(heure.trim());
  if (!d || !h) return null;
  const jour = Number(d[1]); const mois = Number(d[2]);
  const annee = d[3].length === 2 ? 2000 + Number(d[3]) : Number(d[3]);
  const hh = Number(h[1]); const mm = Number(h[2]);
  if (mois < 1 || mois > 12 || jour < 1 || hh > 23 || mm > 59) return null;
  const essai = new Date(annee, mois - 1, jour);
  if (essai.getMonth() !== mois - 1 || essai.getDate() !== jour) return null;
  const deux = (n: number) => String(n).padStart(2, '0');
  return `${annee}-${deux(mois)}-${deux(jour)}T${deux(hh)}:${deux(mm)}`;
};

const nombre = (s: string | null | undefined): number | null => {
  if (s === null || s === undefined || s.trim() === '') return null;
  const n = Number(s.replace(/\s+/g, '').replace(',', '.'));
  return Number.isFinite(n) ? n : null;
};

/** Controle immediat de la coherence des poids (le serveur reste seul juge). */
export const controlerPoids = (v: { brut?: string | null; tare?: string | null; net?: string | null }): Controle => {
  const brut = nombre(v.brut); const tare = nombre(v.tare); const net = nombre(v.net);
  if (brut === null || tare === null) return { code: 'net_coherent', niveau: 'attention', detail: 'Brut ou tare manquant' };
  if (brut <= tare) return { code: 'net_coherent', niveau: 'bloquant', detail: 'Brut inférieur ou égal à la tare' };
  const calcule = Math.round((brut - tare) * 1000) / 1000;
  if (net !== null && Math.abs(net - calcule) > 0.01) {
    return { code: 'net_coherent', niveau: 'bloquant', detail: `Net lu ${net} différent de brut - tare = ${calcule}` };
  }
  return { code: 'net_coherent', niveau: 'ok', detail: `Net = ${calcule}` };
};

/** Niveau de confiance affiche : eleve (>= 85), moyen (>= 60), faible, ou inconnu. */
export const niveauConfiance = (c: number | null): 'eleve' | 'moyen' | 'faible' | 'inconnu' =>
  c === null ? 'inconnu' : c >= 85 ? 'eleve' : c >= 60 ? 'moyen' : 'faible';

/** Lecture defensive des regles d'un gabarit venues de la base. */
export const lireRegles = (brut: unknown): ReglesGabarit => {
  if (!brut || typeof brut !== 'object') return { champs: {} };
  const o = brut as { separateur_decimal?: unknown; champs?: unknown };
  const champs: Partial<Record<ChampOcr, RegleChamp>> = {};
  if (o.champs && typeof o.champs === 'object') {
    for (const c of CHAMPS_OCR) {
      const r = (o.champs as Record<string, unknown>)[c];
      if (r && typeof r === 'object') champs[c] = r as RegleChamp;
    }
  }
  return { separateur_decimal: o.separateur_decimal === '.' ? '.' : ',', champs };
};
