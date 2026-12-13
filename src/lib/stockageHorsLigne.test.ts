import { describe, expect, it } from 'vitest';
import {
  CLE_FILE_V2, CLE_FILE_V3, CLE_LISTE_LOCALE, magasinLocalStorage, magasinMemoire, reprendreFileLocalStorage, type StockageCleValeur,
} from './stockageHorsLigne';

const stockageFactice = (initial: Record<string, string> = {}): StockageCleValeur & { donnees: Map<string, string> } => {
  const donnees = new Map(Object.entries(initial));
  return {
    donnees,
    getItem: (c) => donnees.get(c) ?? null,
    setItem: (c, v) => { donnees.set(c, v); },
    removeItem: (c) => { donnees.delete(c); },
  };
};

const v3 = [
  { id: 'a', clientId: 'a', timestamp: 1, fonction: 'saisir_ligne_rotation', args: { p_rang: 1 }, status: 'en_attente', retryCount: 0 },
  { id: 'b', clientId: 'b', timestamp: 2, fonction: 'saisir_ligne_carburant', args: {}, status: 'a_arbitrer', retryCount: 1, error: 'conflit' },
];

describe('Reprise de la file localStorage (T6-04)', () => {
  it('reprend v3 et v2 sans perte puis efface les anciennes cles', async () => {
    const ls = stockageFactice({
      [CLE_FILE_V3]: JSON.stringify(v3),
      [CLE_FILE_V2]: JSON.stringify([
        { id: 'c', clientId: 'c', timestamp: 3, fonction: 'saisir_pointage_fiche', args: {}, status: 'pending' },
        { id: 'd', clientId: 'd', timestamp: 4, fonction: 'saisir_pointage_fiche', args: {}, status: 'synced' },
      ]),
      [CLE_LISTE_LOCALE]: JSON.stringify(['saisir_ligne_rotation']),
    });
    const cible = magasinMemoire();
    expect(await reprendreFileLocalStorage(ls, cible, 'compte-a')).toBe(3);
    const reprises = await cible.lireTout();
    expect(reprises.map((t) => t.id).sort()).toEqual(['a', 'b', 'c']);
    expect(reprises.find((t) => t.id === 'b')).toMatchObject({ status: 'a_arbitrer', error: 'conflit', compte: 'compte-a' });
    expect(reprises.find((t) => t.id === 'c')).toMatchObject({ status: 'en_attente', retryCount: 0 });
    expect(await cible.lireMeta('liste_blanche')).toEqual(['saisir_ligne_rotation']);
    expect(ls.donnees.size).toBe(0);
  });

  it.each(['null', JSON.stringify([{ ...v3[0], id: 7 }, {}]), JSON.stringify([v3[0]])])('conserve les deux files si la reprise perdrait des donnees (%s)', async (brut) => {
    const ls = stockageFactice({ [CLE_FILE_V2]: brut, [CLE_FILE_V3]: JSON.stringify(v3) });
    const cible = magasinMemoire();
    await expect(reprendreFileLocalStorage(ls, cible, null)).rejects.toThrow();
    expect(await cible.lireTout()).toEqual([]);
    expect(ls.getItem(CLE_FILE_V2)).toBe(brut);
    expect(ls.getItem(CLE_FILE_V3)).toBe(JSON.stringify(v3));
  });

  it('sans compte connu, les elements restent sans compte (rattaches plus tard)', async () => {
    const cible = magasinMemoire();
    await reprendreFileLocalStorage(stockageFactice({ [CLE_FILE_V3]: JSON.stringify(v3) }), cible, null);
    expect((await cible.lireTout()).every((t) => t.compte === undefined)).toBe(true);
  });

  it('une erreur d\'ecriture laisse les cles intactes', async () => {
    const ls = stockageFactice({ [CLE_FILE_V3]: JSON.stringify(v3) });
    const cible = { ...magasinMemoire(), ecrire: async () => { throw new Error('quota'); } };
    await expect(reprendreFileLocalStorage(ls, cible, null)).rejects.toThrow('quota');
    expect(ls.donnees.has(CLE_FILE_V3)).toBe(true);
  });

  it('repli localStorage : garde la cle v3 et y reprend la v2', async () => {
    const ls = stockageFactice({
      [CLE_FILE_V3]: JSON.stringify(v3.slice(0, 1)),
      [CLE_FILE_V2]: JSON.stringify([{ id: 7, clientId: 'c', timestamp: 3, fonction: 'saisir_pointage_fiche', args: {}, status: 'pending' }]),
    });
    const repli = magasinLocalStorage(ls);
    expect(await reprendreFileLocalStorage(ls, repli, null)).toBe(1);
    expect((await repli.lireTout()).map((t) => t.id).sort()).toEqual(['7', 'a']);
    expect(ls.donnees.has(CLE_FILE_V2)).toBe(false);
  });
});

describe('Magasin localStorage de repli', () => {
  it.each(['[', '{}', 'null', '', JSON.stringify([...v3, {}]), JSON.stringify([...v3, v3[0]])])('conserve une file illisible (%s) au rechargement', async (brut) => {
    const ls = stockageFactice({ [CLE_FILE_V3]: brut });
    await expect(reprendreFileLocalStorage(ls, magasinMemoire(), null)).rejects.toThrow();
    await expect(magasinLocalStorage(ls).ecrire([])).rejects.toThrow();
    await expect(magasinLocalStorage(ls).retirer(['a'])).rejects.toThrow();
    expect(ls.getItem(CLE_FILE_V3)).toBe(brut);
  });

  it('ecrit, remplace par identifiant et retire', async () => {
    const m = magasinLocalStorage(stockageFactice());
    await m.ecrire([{ id: 'a', clientId: 'a', timestamp: 1, fonction: 'f', args: {}, status: 'en_attente', retryCount: 0 }]);
    await m.ecrire([{ id: 'a', clientId: 'a', timestamp: 1, fonction: 'f', args: {}, status: 'envoye', retryCount: 0 }]);
    expect(await m.lireTout()).toMatchObject([{ id: 'a', status: 'envoye' }]);
    await m.ecrireMeta('derniere_synchro', { x: 1 });
    expect(await m.lireMeta('derniere_synchro')).toEqual({ x: 1 });
    await m.retirer(['a']);
    expect(await m.lireTout()).toEqual([]);
  });
});
