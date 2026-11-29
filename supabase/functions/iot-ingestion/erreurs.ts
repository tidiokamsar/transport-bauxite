/** Ne conserve qu'un code de diagnostic borné, jamais un message DB ou réseau. */
export function codeErreurIotJournal(error: unknown): string {
  if (typeof error !== 'object' || error === null) return 'unknown';
  const details = error as { code?: unknown; statusCode?: unknown };
  if (typeof details.code === 'string' && /^[A-Z0-9]{5}$/.test(details.code)) return details.code;
  if (typeof details.statusCode === 'number' && Number.isInteger(details.statusCode)
      && details.statusCode >= 400 && details.statusCode <= 599) return String(details.statusCode);
  if (typeof details.statusCode === 'string' && /^[45]\d\d$/.test(details.statusCode)) return details.statusCode;
  return 'unknown';
}

/** Aligné sur appareil_par_jeton : les longueurs hors plage sont refusées avant RPC. */
export function longueurCleAppareilValide(cle: string): boolean {
  return cle.length >= 16 && cle.length <= 256;
}
