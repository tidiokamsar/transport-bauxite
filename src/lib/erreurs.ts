// Messages d'erreur lisibles (lot S2 du mandat de simplification, D-260
// proposee) : un seul module traduit les erreurs de la base et du reseau en
// phrases du metier. Le detail technique (code, message d'origine) n'est
// jamais perdu : il est rendu replie sous le message (ui/Etats,
// MessageErreur).
//
// Regle : un message ecrit en francais par les fonctions du systeme (refus
// metier : « Motif requis », « Un voyage engage ne se supprime pas ») est
// garde tel quel, c'est l'explication la plus precise ; un message brut de la
// base ou du reseau (anglais, nom de table, contrainte) est remplace par la
// phrase de son code. Les renvois internes a une decision (D-123) sont
// retires du message affiche.
//
// Fichier pur (ni React ni Supabase), teste par vitest.

/** Erreur prete a afficher. */
export interface ErreurLisible {
  /** Phrase a afficher. */
  message: string;
  /** Detail technique a replier (code et message d'origine) ; null si rien a ajouter. */
  detail: string | null;
  /** Code SQLSTATE ou PostgREST, lu ou deduit du message ; null si inconnu. */
  code: string | null;
}

/** Phrase du metier par code d'erreur (SQLSTATE PostgreSQL, PostgREST, reseau). */
export const MESSAGES_PAR_CODE: Record<string, string> = {
  '42501': 'Vous n\'avez pas le droit de faire cette action sur ce site.',
  '22023': 'Une information saisie n\'est pas acceptée : vérifiez les champs puis recommencez.',
  '23505': 'Cet enregistrement existe déjà : un numéro ou une référence est en double.',
  '23503': 'Cet élément est lié à une donnée absente ou encore utilisée ailleurs.',
  '23502': 'Une information obligatoire manque.',
  '23514': 'Une valeur saisie ne respecte pas les règles de cet enregistrement.',
  '23P01': 'Cette période chevauche un enregistrement existant.',
  '22P02': 'Une valeur saisie n\'a pas le bon format.',
  '22001': 'Un texte saisi est trop long.',
  '22003': 'Un nombre saisi est hors des limites permises.',
  '22007': 'Une date ou une heure saisie n\'est pas valide.',
  '22008': 'Une date ou une heure saisie n\'est pas valide.',
  P0001: 'L\'opération est refusée par une règle de gestion.',
  P0002: 'L\'élément demandé est introuvable ou n\'est plus disponible.',
  '40001': 'Quelqu\'un a modifié cette donnée en même temps que vous : rechargez la page puis recommencez.',
  '55000': 'Cette opération n\'est pas possible dans l\'état actuel de l\'élément.',
  '28000': 'Votre session n\'est plus valide : reconnectez-vous.',
  '0A000': 'Cette opération n\'est pas prise en charge.',
  '42883': 'Cette opération n\'est pas encore disponible : la mise à jour du système n\'est pas installée.',
  PGRST202: 'Cette opération n\'est pas encore disponible : la mise à jour du système n\'est pas installée.',
  PGRST116: 'L\'élément demandé est introuvable.',
  PGRST301: 'Votre session a expiré : reconnectez-vous.',
  PGRST303: 'Votre session a expiré : reconnectez-vous.',
  reseau: 'SIGTB est injoignable : vérifiez le réseau puis réessayez.',
};

/** Message par defaut quand ni le code ni le message ne disent rien d'utile. */
export const MESSAGE_INCONNU = 'L\'opération n\'a pas abouti.';

// Messages bruts de la base, de PostgREST ou du navigateur, et le code qu'ils
// signalent quand l'erreur arrive sans code (texte seul).
const MOTIFS_TECHNIQUES: [RegExp, string | null][] = [
  [/permission denied|row-level security|insufficient privilege/i, '42501'],
  [/duplicate key|already exists|unique constraint/i, '23505'],
  [/violates foreign key|foreign key constraint|is still referenced/i, '23503'],
  [/null value in column|violates not-null/i, '23502'],
  [/violates check constraint/i, '23514'],
  [/violates exclusion constraint/i, '23P01'],
  [/invalid input (syntax|value)|malformed array literal|invalid uuid/i, '22P02'],
  [/value too long/i, '22001'],
  [/out of range|numeric field overflow/i, '22003'],
  [/date\/time field value|invalid date|invalid time/i, '22007'],
  [/could not serialize|deadlock detected/i, '40001'],
  [/schema cache|could not find the function|function .+ does not exist/i, '42883'],
  [/JWT expired|JWSError|invalid JWT|token is expired/i, 'PGRST301'],
  [/JSON object requested|multiple \(or no\) rows|contains 0 rows/i, 'PGRST116'],
  [/failed to fetch|networkerror|network request failed|load failed|fetch failed|ERR_NETWORK|ECONNREFUSED|timed? ?out/i, 'reseau'],
  [/query returned no rows|no data found/i, 'P0002'],
  [/relation ".+" does not exist|column ".+" does not exist|syntax error at or near|operator does not exist|cannot cast/i, null],
  // Dernier filet : tournures anglaises qu'aucun message du systeme (ecrit en francais) n'emploie.
  [/\b(the|for table|does not|cannot|could not|failed|unexpected|denied|not allowed|returned)\b/i, null],
];

const texte = (v: unknown): string => (typeof v === 'string' ? v : v === null || v === undefined ? '' : String(v));

/** Lecture tolerante : chaine, Error, erreur PostgREST ({ code, message, details, hint }). */
const lire = (erreur: unknown): { message: string; code: string | null; details: string; hint: string } => {
  if (typeof erreur === 'string') return { message: erreur, code: null, details: '', hint: '' };
  if (erreur && typeof erreur === 'object') {
    const o = erreur as { message?: unknown; code?: unknown; details?: unknown; hint?: unknown; error_description?: unknown };
    const code = texte(o.code).trim();
    return {
      message: texte(o.message ?? o.error_description),
      code: code || null,
      details: texte(o.details),
      hint: texte(o.hint),
    };
  }
  return { message: '', code: null, details: '', hint: '' };
};

/** Le message est-il un texte brut de la base ou du reseau (a ne pas afficher tel quel) ? */
export const estMessageTechnique = (message: string): boolean => MOTIFS_TECHNIQUES.some(([re]) => re.test(message));

/** Retire les renvois internes a une decision : « (D-123) », « (net CBG, D-148) » devient « (net CBG) ». */
export const sansRenvoiDecision = (message: string): string => message
  .replace(/\s*\(D-\d{2,3}(?:\s*(?:,|;|et)\s*D-\d{2,3})*\)/g, '')
  .replace(/(?:\s*[,;]\s*D-\d{2,3})+(?=\s*\))/g, '')
  .replace(/\s{2,}/g, ' ')
  .trim();

/**
 * Traduit une erreur en phrase du metier, avec son detail technique.
 * Un prefixe ecrit par l'ecran (« Recommandations non calculees : ») est
 * garde devant la traduction. Un refus de droit (42501) dit toujours qu'il
 * s'agit d'un droit, suivi du motif ecrit par le systeme quand il existe.
 */
export const traduireErreur = (erreur: unknown): ErreurLisible => {
  const { message: brut, code: codeLu, details, hint } = lire(erreur);
  const message = brut.trim();
  const technique = MOTIFS_TECHNIQUES.find(([re]) => re.test(message));
  const code = codeLu ?? technique?.[1] ?? null;
  const complements = [details, hint].filter(Boolean).join(' ; ');

  if (message && !technique) {
    const lisible = sansRenvoiDecision(message);
    const detail = [code && `Code ${code}`, lisible !== message || complements ? [message, complements].filter(Boolean).join(' ; ') : null]
      .filter(Boolean).join(' : ') || null;
    const phrase = code === '42501' ? `${MESSAGES_PAR_CODE['42501']} ${lisible}` : lisible;
    return { message: phrase, detail, code };
  }
  const origine = [message, complements].filter(Boolean).join(' ; ');
  const detail = [code && `Code ${code}`, origine].filter(Boolean).join(' : ') || null;
  const phrase = (code && MESSAGES_PAR_CODE[code]) ?? MESSAGE_INCONNU;
  if (!technique) return { message: phrase, detail, code };
  // Le fragment technique commence apres la derniere ouverture de parenthese,
  // le dernier « : » ou « ; » qui precede le motif ; le texte de l'ecran
  // avant lui est garde, et celui qui suit la parenthese fermante aussi.
  const position = message.search(technique[0]);
  const ouverture = message.lastIndexOf('(', position);
  const coupe = Math.max(ouverture, message.lastIndexOf(': ', position), message.lastIndexOf(';', position));
  const debut = coupe > 0 ? sansRenvoiDecision(message.slice(0, coupe).replace(/[\s:;,(-]+$/, '')) : '';
  const fermeture = ouverture >= 0 && ouverture === coupe ? message.indexOf(')', position) : -1;
  const suite = fermeture > 0 ? sansRenvoiDecision(message.slice(fermeture + 1).replace(/^[\s.]+/, '')) : '';
  return { message: [debut ? `${debut} : ${phrase}` : phrase, suite].filter(Boolean).join(' '), detail, code };
};

/** Phrase seule, pour les ecrans qui ne gardent qu'un texte d'erreur. */
export const messageLisible = (erreur: unknown): string => traduireErreur(erreur).message;
