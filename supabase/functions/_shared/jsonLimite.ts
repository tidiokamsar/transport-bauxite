/** Erreur commune quand un corps HTTP dépasse son budget en octets. */
export class CorpsTropVolumineux extends Error {
  constructor() {
    super('Corps JSON trop volumineux');
    this.name = 'CorpsTropVolumineux';
  }
}

/** Rejette tôt une longueur déclarée invalide ou supérieure à la limite. */
export function verifierLongueurDeclaree(longueur: string | null, maximum: number): void {
  if (longueur === null) return;
  if (!/^\d+$/.test(longueur)) throw new SyntaxError('Content-Length invalide');
  if (Number(longueur) > maximum) throw new CorpsTropVolumineux();
}

/** Lit puis parse un flux JSON sans jamais accumuler plus que `maximum`. */
export async function lireJsonLimite(
  corps: ReadableStream<Uint8Array> | null,
  longueurDeclaree: string | null,
  maximum: number,
): Promise<unknown> {
  verifierLongueurDeclaree(longueurDeclaree, maximum);
  const lecteur = corps?.getReader();
  if (!lecteur) throw new SyntaxError('Corps absent');

  const morceaux: Uint8Array[] = [];
  let taille = 0;
  try {
    while (true) {
      const { done, value } = await lecteur.read();
      if (done) break;
      taille += value.byteLength;
      if (taille > maximum) {
        try {
          await lecteur.cancel();
        } catch {
          // L'erreur de limite reste prioritaire si l'annulation échoue.
        }
        throw new CorpsTropVolumineux();
      }
      morceaux.push(value);
    }
  } finally {
    lecteur.releaseLock();
  }

  const octets = new Uint8Array(taille);
  let offset = 0;
  for (const morceau of morceaux) {
    octets.set(morceau, offset);
    offset += morceau.byteLength;
  }
  return JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(octets));
}
