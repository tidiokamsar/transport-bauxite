export interface ErreurPdfPublique {
  status: number;
  body: { erreur: string; request_id: string };
}

/** Produit une réponse stable sans exposer le message Postgres ou Storage. */
export function erreurPdfPublique(status: number, requestId: string): ErreurPdfPublique {
  let erreur: string;
  if (status === 404) erreur = 'Document introuvable';
  else if (status === 403) erreur = 'Accès refusé';
  else if (status === 409) erreur = 'Le document ne peut pas être traité dans son état actuel';
  else if (status === 502) erreur = 'Le service de fichiers est temporairement indisponible';
  else erreur = 'Une erreur interne est survenue';
  return { status, body: { erreur, request_id: requestId } };
}

/** Retourne seulement un code de diagnostic borné; jamais le texte d'erreur. */
export function codeErreurPdfJournal(error: unknown): string {
  if (typeof error !== 'object' || error === null) return 'unknown';
  const details = error as { code?: unknown; statusCode?: unknown };
  if (typeof details.code === 'string' && /^[A-Z0-9]{5}$/.test(details.code)) return details.code;
  if (typeof details.statusCode === 'string' && /^[45]\d\d$/.test(details.statusCode)) return details.statusCode;
  if (typeof details.statusCode === 'number' && Number.isInteger(details.statusCode) && details.statusCode >= 400 && details.statusCode <= 599) {
    return String(details.statusCode);
  }
  return 'unknown';
}
