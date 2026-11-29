import { describe, expect, it } from 'vitest';
import { CorpsTropVolumineux, lireJsonLimite, verifierLongueurDeclaree } from '../../supabase/functions/_shared/jsonLimite';

const octets = (valeur: string) => new TextEncoder().encode(valeur);

function flux(morceaux: Uint8Array[], annule?: () => void): ReadableStream<Uint8Array> {
  let index = 0;
  return new ReadableStream({
    pull(controleur) {
      if (index < morceaux.length) controleur.enqueue(morceaux[index++]);
      else controleur.close();
    },
    cancel() {
      annule?.();
    },
  });
}

describe('Limite du corps JSON IoT', () => {
  it('accepte un JSON dont la taille en octets atteint la limite', async () => {
    const texte = JSON.stringify({ position: 'é' });
    const bytes = octets(texte);
    await expect(lireJsonLimite(flux([bytes]), String(bytes.byteLength), bytes.byteLength))
      .resolves.toEqual({ position: 'é' });
  });

  it('rejette un Content-Length excessif avant de lire le flux', () => {
    expect(() => verifierLongueurDeclaree('1001', 1000)).toThrow(CorpsTropVolumineux);
    expect(() => verifierLongueurDeclaree('invalide', 1000)).toThrow(SyntaxError);
  });

  it('interrompt un flux sans Content-Length lorsqu’il dépasse la limite', async () => {
    let annule = false;
    await expect(lireJsonLimite(flux([octets('{"a"'), octets(':1}')], () => { annule = true; }), null, 5))
      .rejects.toBeInstanceOf(CorpsTropVolumineux);
    expect(annule).toBe(true);
  });

  it('refuse le JSON mal formé et les octets UTF-8 invalides', async () => {
    await expect(lireJsonLimite(flux([octets('{')]), null, 100)).rejects.toThrow(SyntaxError);
    await expect(lireJsonLimite(flux([new Uint8Array([0xff])]), null, 100)).rejects.toThrow(TypeError);
  });
});
