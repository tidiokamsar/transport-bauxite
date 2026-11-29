// Contexte de saisie (lot S3 du mandat de simplification, D-262 proposee) :
// valeurs que le systeme connait deja et qu'un formulaire reprend au lieu de
// les redemander (mandat 5.3 et 5.4 ; audit, tableau 4.5). Rien n'est
// invente : chaque valeur vient d'un choix de l'utilisateur (site de la
// barre du haut), de son compte (site d'affectation), d'un referentiel qui
// n'a qu'une valeur possible (seul site, seule cuve, seul contrat), d'un
// enregistrement existant (poste ouvert du jour) ou de l'horloge. Sans
// source, le champ reste vide et l'utilisateur choisit. Fichier pur, teste
// par vitest (contexteSaisie.test.ts).

export type OrigineValeur = 'barre' | 'profil' | 'unique' | 'poste' | 'horaire' | 'derniere';

/** Phrase courte affichee sous un champ prerempli : d'ou vient la valeur. */
export const LIBELLE_ORIGINE: Record<OrigineValeur, string> = {
  barre: 'Repris du site choisi en haut de l\'écran.',
  profil: 'Repris du site de votre compte.',
  unique: 'Seul choix possible : prérempli.',
  poste: 'Repris du poste ouvert aujourd\'hui.',
  horaire: 'Déduit de l\'heure et des horaires des postes.',
  derniere: 'Reprend votre dernière saisie.',
};

export interface ValeurDeduite { valeur: string; origine: OrigineValeur | null }

export const SANS_VALEUR: ValeurDeduite = { valeur: '', origine: null };

/**
 * Site par defaut d'une saisie : celui choisi dans la barre du haut, sinon
 * le site du compte, sinon le seul site actif. Un site absent de la liste
 * lue (hors des sites autorises) n'est jamais repris.
 */
export const siteParDefaut = (
  choisi: string | null | undefined,
  duCompte: string | null | undefined,
  sites: readonly { id: string }[],
): ValeurDeduite => {
  if (choisi && sites.some((s) => s.id === choisi)) return { valeur: choisi, origine: 'barre' };
  if (duCompte && sites.some((s) => s.id === duCompte)) return { valeur: duCompte, origine: 'profil' };
  if (sites.length === 1) return { valeur: sites[0].id, origine: 'unique' };
  return SANS_VALEUR;
};

/** Seule valeur d'une liste (seule cuve, seul contrat, seul depot) ; sinon rien. */
export const valeurUnique = (liste: readonly { id: string }[] | null | undefined): ValeurDeduite =>
  liste && liste.length === 1 ? { valeur: liste[0].id, origine: 'unique' } : SANS_VALEUR;

/** Minutes depuis minuit d'une heure « HH:MM » ou « HH:MM:SS » ; null si illisible. */
export const minutesDe = (h: string | null | undefined): number | null => {
  const m = /^(\d{1,2}):(\d{2})/.exec(h ?? '');
  if (!m) return null;
  const n = Number(m[1]) * 60 + Number(m[2]);
  return Number(m[1]) < 24 && Number(m[2]) < 60 ? n : null;
};

export interface ShiftHoraire { id: string; start_time: string | null; end_time: string | null }

/**
 * Shift dont les horaires contiennent l'instant (un shift de nuit passe
 * minuit : debut 18:00, fin 06:00). Plusieurs shifts ou aucun : rien.
 */
export const shiftDeLHeure = (shifts: readonly ShiftHoraire[], maintenant: Date): ValeurDeduite => {
  const t = maintenant.getHours() * 60 + maintenant.getMinutes();
  const contient = shifts.filter((s) => {
    const d = minutesDe(s.start_time);
    const f = minutesDe(s.end_time);
    if (d === null || f === null || d === f) return false;
    return d < f ? t >= d && t < f : t >= d || t < f;
  });
  return contient.length === 1 ? { valeur: contient[0].id, origine: 'horaire' } : SANS_VALEUR;
};

export interface PosteDuJour { id: string; shift_id: string | null; site_id: string | null; statut: string }

/**
 * Shift par defaut : celui du poste ouvert ou en cours du jour sur le site
 * (un seul candidat), sinon celui que designent les horaires.
 */
export const shiftParDefaut = (
  postes: readonly PosteDuJour[],
  site: string | null | undefined,
  shifts: readonly ShiftHoraire[],
  maintenant: Date,
): ValeurDeduite => {
  const ouverts = postes.filter((p) => ['ouvert', 'en_cours'].includes(p.statut) && p.shift_id && (!site || !p.site_id || p.site_id === site));
  const distincts = [...new Set(ouverts.map((p) => p.shift_id as string))];
  if (distincts.length === 1) return { valeur: distincts[0], origine: 'poste' };
  return shiftDeLHeure(shifts, maintenant);
};

/** Valeur d'un champ datetime-local (heure locale, a la minute). */
export const maintenantLocal = (d = new Date()) => {
  const p = (n: number) => String(n).padStart(2, '0');
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};

/** Date locale AAAA-MM-JJ. */
export const jourLocal = (d = new Date()) => maintenantLocal(d).slice(0, 10);

/**
 * Complete les champs vides d'une saisie avec les valeurs deduites ; un
 * champ deja rempli (par l'adresse ou par l'utilisateur) n'est jamais
 * remplace.
 */
export const completer = <V extends Record<string, unknown>>(valeurs: V, deduites: Partial<Record<keyof V, ValeurDeduite>>): V => {
  const sortie: Record<string, unknown> = { ...valeurs };
  for (const [cle, d] of Object.entries(deduites) as [string, ValeurDeduite | undefined][]) {
    if (d && d.valeur !== '' && (sortie[cle] === '' || sortie[cle] === undefined || sortie[cle] === null)) sortie[cle] = d.valeur;
  }
  return sortie as V;
};
