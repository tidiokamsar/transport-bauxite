import { expect, it } from 'vitest';
import { soumissionEncaissement } from './soumissionEncaissement';

it('retrouve une demande sans état du formulaire jusqu’à confirmation', async () => {
  const valeurs = new Map<string, string>();
  const obtenir = (auteur = 'alice', contenu = 'banque') => soumissionEncaissement(auteur, contenu, {
    getItem: nom => valeurs.get(nom) ?? null,
    setItem: (nom, valeur) => { valeurs.set(nom, valeur); },
    removeItem: nom => { valeurs.delete(nom); },
  });
  const initiale = await obtenir();
  expect([...valeurs.keys()][0]).toMatch(/^encaissement:[a-f0-9]{64}$/);
  expect((await obtenir('bob')).cle).not.toBe(initiale.cle);
  expect((await obtenir('alice', 'autre')).cle).not.toBe(initiale.cle);
  expect((await obtenir()).cle).toBe(initiale.cle);
  initiale.confirmer();
  const suivante = await obtenir();
  expect(suivante.cle).not.toBe(initiale.cle);
  initiale.confirmer();
  expect((await obtenir()).cle).toBe(suivante.cle);
});
