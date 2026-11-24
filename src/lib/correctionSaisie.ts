/**
 * Correction d'une saisie refusee par le serveur (D-210, doc 22 section 11),
 * fonctions pures testees par vitest.
 *
 * Les saisies de fiche FP et FC sont corrigees dans leur formulaire d'origine
 * (`ChampsPointage`, `ChampsCarburant`). Les autres fonctions de la liste
 * blanche n'ont pas de formulaire dans la PWA (saisies par l'application
 * Android ou par une version anterieure) : elles sont corrigees dans un
 * formulaire construit depuis leurs arguments, avec les memes noms de
 * parametres. Regles communes :
 * - aucun argument ajoute ni retire (le serveur refuse un parametre inconnu) ;
 * - un identifiant (fiche, voyage, engin...) n'est pas modifiable : corriger
 *   l'objet vise serait une autre saisie ;
 * - un champ vide devient null, jamais une valeur supposee ;
 * - un nombre reste un nombre (virgule acceptee), un booleen une case.
 */

export type TypeChamp = 'texte' | 'nombre' | 'booleen' | 'fige';

export interface ChampCorrection {
  /** Chemin dans les arguments : ['p_rang'] ou ['p_ligne', 'litres']. */
  chemin: string[];
  cle: string;
  libelle: string;
  type: TypeChamp;
  /** Valeur de l'originale affichee dans le champ. */
  initiale: string | boolean;
}

const LIBELLES: Record<string, string> = {
  p_fiche_id: 'Fiche', p_id: 'Fiche', p_trip_id: 'Voyage', trip_id: 'Voyage', p_vehicle_id: 'Engin', vehicle_id: 'Engin',
  p_driver_id: 'Chauffeur', p_rang: 'Numéro de ligne', p_motif_correction: 'Motif de correction', p_version: 'Version de la fiche',
  p_observations: 'Observations', observations: 'Observations', p_type: 'Type', p_description: 'Description', p_gravite: 'Gravité',
  p_capture_le: 'Heure de capture', p_latitude: 'Latitude', p_longitude: 'Longitude', p_precision_m: 'Précision (m)',
  p_phase: 'Phase', p_ticket: 'Ticket', ticket_cbg: 'Ticket CBG', km_depart: 'Compteur départ (km)', km_arrivee: 'Compteur arrivée (km)',
  depart_le: 'Départ', arrivee_le: 'Arrivée', incidents: 'Incidents', litres: 'Litres', distribue_le: 'Date et heure',
};

/** Libelle d'un parametre : dictionnaire, sinon nom du parametre lisible. */
export const libelleParametre = (cle: string): string =>
  LIBELLES[cle] ?? (cle.replace(/^p_/, '').replace(/_/g, ' ').replace(/^./, (c) => c.toUpperCase()));

/** Identifiant non modifiable : `id`, `*_id`. */
const estIdentifiant = (cle: string) => cle === 'id' || cle === 'p_id' || /_id$/.test(cle);

const typeDe = (cle: string, v: unknown): TypeChamp => {
  if (estIdentifiant(cle)) return 'fige';
  if (typeof v === 'boolean') return 'booleen';
  if (typeof v === 'number') return 'nombre';
  if (v === null || typeof v === 'string') return 'texte';
  return 'fige';
};

const affichage = (v: unknown): string | boolean => {
  if (typeof v === 'boolean') return v;
  if (v === null || v === undefined) return '';
  if (typeof v === 'string' || typeof v === 'number') return String(v);
  return JSON.stringify(v);
};

/** Champs du formulaire construit depuis les arguments (un niveau d'objet imbrique). */
export function champsDepuisArgs(args: Record<string, unknown>): ChampCorrection[] {
  const champs: ChampCorrection[] = [];
  for (const [cle, v] of Object.entries(args)) {
    if (v && typeof v === 'object' && !Array.isArray(v)) {
      for (const [sous, w] of Object.entries(v as Record<string, unknown>)) {
        champs.push({ chemin: [cle, sous], cle: `${cle}.${sous}`, libelle: `${libelleParametre(cle)} : ${libelleParametre(sous)}`, type: typeDe(sous, w), initiale: affichage(w) });
      }
    } else {
      champs.push({ chemin: [cle], cle, libelle: libelleParametre(cle), type: typeDe(cle, v), initiale: affichage(v) });
    }
  }
  return champs;
}

export type ValeursCorrection = Record<string, string | boolean>;

export const valeursInitiales = (champs: ChampCorrection[]): ValeursCorrection =>
  Object.fromEntries(champs.map((c) => [c.cle, c.initiale]));

const NOMBRE = /^-?\d+(?:[.,]\d+)?$/;

/**
 * Arguments corriges : copie de l'originale ou seules les valeurs des champs
 * modifiables sont remplacees. Renvoie les erreurs de saisie (nombre illisible).
 */
export function argsCorriges(
  args: Record<string, unknown>, champs: ChampCorrection[], valeurs: ValeursCorrection,
): { args: Record<string, unknown>; erreurs: Record<string, string> } {
  const sortie = JSON.parse(JSON.stringify(args)) as Record<string, unknown>;
  const erreurs: Record<string, string> = {};
  for (const c of champs) {
    if (c.type === 'fige') continue;
    const brut = valeurs[c.cle];
    let v: unknown;
    if (c.type === 'booleen') v = brut === true;
    else {
      const t = typeof brut === 'string' ? brut.trim() : '';
      if (t === '') v = null;
      else if (c.type === 'nombre') {
        if (!NOMBRE.test(t)) { erreurs[c.cle] = 'Nombre attendu'; continue; }
        v = Number(t.replace(',', '.'));
      } else v = t;
    }
    if (c.chemin.length === 1) sortie[c.chemin[0]] = v;
    else (sortie[c.chemin[0]] as Record<string, unknown>)[c.chemin[1]] = v;
  }
  return { args: sortie, erreurs };
}

/** Vrai si la correction change au moins une valeur de l'originale. */
export const correctionModifiee = (avant: Record<string, unknown>, apres: Record<string, unknown>): boolean =>
  JSON.stringify(avant) !== JSON.stringify(apres);
