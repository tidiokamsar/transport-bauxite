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
    cancel() { annule?.(); },
  });
}

describe('Limite du corps JSON PDF', () => {
  it('accepte un JSON à la limite en octets', async () => {
    const texte = JSON.stringify({ document_id: '123', copie: 1 });
    const bytes = octets(texte);
    await expect(lireJsonLimite(flux([bytes]), String(bytes.byteLength), bytes.byteLength))
      .resolves.toEqual({ document_id: '123', copie: 1 });
  });

  it('rejette une longueur annoncée excessive ou invalide', () => {
    expect(() => verifierLongueurDeclaree('4097', 4096)).toThrow(CorpsTropVolumineux);
    expect(() => verifierLongueurDeclaree('invalide', 4096)).toThrow(SyntaxError);
  });

  it('interrompt un flux sans longueur annoncée dès le dépassement', async () => {
    let annule = false;
    await expect(lireJsonLimite(flux([octets('{"a"'), octets(':1}')], () => { annule = true; }), null, 5))
      .rejects.toBeInstanceOf(CorpsTropVolumineux);
    expect(annule).toBe(true);
  });

  it('refuse un JSON mal formé', async () => {
    await expect(lireJsonLimite(flux([octets('{')]), null, 4096)).rejects.toThrow(SyntaxError);
  });
});
