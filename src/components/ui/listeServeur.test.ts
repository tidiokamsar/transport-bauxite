import { describe, expect, it } from 'vitest';
import {
  appliquerEtatServeur, bornesPage, filtreRecherche, limiteAtteinte, lireParLots, lireTout, messageLimite, paginationServeur,
  type DefinitionServeur, type ReponseServeur, type RequetePaginable,
} from './listeServeur';

// Constructeur simule : enregistre les appels et sert une table de test
// generee (lignes etiquetees « TEST- », aucune donnee reelle).
type Appel = [string, ...unknown[]];
interface L { id: string; n: number }

const fausseRequete = (table: L[], appels: Appel[] = [], erreurAuDebut?: number): RequetePaginable<L> => {
  let debut = 0;
  let fin = table.length - 1;
  const q: RequetePaginable<L> = {
    or: (f) => { appels.push(['or', f]); return q; },
    eq: (c, v) => { appels.push(['eq', c, v]); return q; },
    order: (c, o) => { appels.push(['order', c, o]); return q; },
    range: (d, f) => { appels.push(['range', d, f]); debut = d; fin = f; return q; },
    then: (ok, ko) => {
      const r: ReponseServeur<L> = erreurAuDebut !== undefined && debut >= erreurAuDebut
        ? { data: null, error: { message: 'refus de test' }, count: null }
        : { data: table.slice(debut, fin + 1), error: null, count: table.length };
      return Promise.resolve(r).then(ok, ko);
    },
  };
  return q;
};
const table = (n: number): L[] => Array.from({ length: n }, (_, i) => ({ id: `TEST-${i + 1}`, n: i + 1 }));
const ETAT = { recherche: '', filtres: {}, tri: null, sens: 'asc' as const, page: 1, taille: 25 };

describe('PageListe : pagination serveur (T2-17)', () => {
  it('bornes de .range() inclusives, page et taille assainies', () => {
    expect(bornesPage(1, 25)).toEqual({ debut: 0, fin: 24 });
    expect(bornesPage(50, 100)).toEqual({ debut: 4900, fin: 4999 });
    expect(bornesPage(0, 0)).toEqual({ debut: 0, fin: 0 });
  });

  it('recherche : ilike sur chaque colonne, valeur entre guillemets, jokers neutralises', () => {
    expect(filtreRecherche(['numero', 'objet'], '  FAC-1 ')).toBe('numero.ilike."*FAC-1*",objet.ilike."*FAC-1*"');
    expect(filtreRecherche(['objet'], 'a,b.(c)')).toBe('objet.ilike."*a,b.(c)*"');
    expect(filtreRecherche(['objet'], 'dit "x" \\')).toBe('objet.ilike."*dit \\"x\\" \\\\*"');
    expect(filtreRecherche(['objet'], '*%')).toBeNull();
    expect(filtreRecherche([], 'x')).toBeNull();
    expect(filtreRecherche(undefined, 'x')).toBeNull();
  });

  it('etat traduit en requete : recherche, filtres connus, tri choisi puis tri par defaut, page', () => {
    const appels: Appel[] = [];
    const def: DefinitionServeur<L> = {
      recherche: ['ref'], tri: { numero: 'num' }, triDefaut: { colonne: 'cree_le', sens: 'desc' },
      filtres: [{ id: 'statut', champ: 'statut' }, { id: 'periode', appliquer: (q, v) => q.eq('mois', v) }],
    };
    appliquerEtatServeur(fausseRequete([], appels), { ...ETAT, recherche: 'abc', filtres: { statut: 'emise', periode: '2026-11', inconnu: 'x' }, tri: 'numero', sens: 'desc', page: 3, taille: 50 }, def);
    expect(appels).toEqual([
      ['or', 'ref.ilike."*abc*"'],
      ['eq', 'statut', 'emise'],
      ['eq', 'mois', '2026-11'],
      ['order', 'num', { ascending: false, nullsFirst: false }],
      ['order', 'cree_le', { ascending: false, nullsFirst: false }],
      ['range', 100, 149],
    ]);
  });

  it('tri sur une colonne non traduite : ignore, seul le tri par defaut s\'applique', () => {
    const appels: Appel[] = [];
    appliquerEtatServeur(fausseRequete([], appels), { ...ETAT, tri: 'client' }, { triDefaut: { colonne: 'id', sens: 'asc' } });
    expect(appels).toEqual([['order', 'id', { ascending: true, nullsFirst: false }], ['range', 0, 24]]);
  });

  it('5 000 lignes : compte exact, page 50 atteignable, aucune troncature', async () => {
    const t = table(5000);
    const r = await appliquerEtatServeur(fausseRequete(t), { ...ETAT, page: 50, taille: 100 }, {});
    expect(r.count).toBe(5000);
    expect(r.data?.[0].n).toBe(4901);
    expect(r.data).toHaveLength(100);
    expect(paginationServeur(5000, 50, 100, 100)).toEqual({ page: 50, pages: 50, debut: 4901, fin: 5000, horsLimites: false });
  });

  it('position dans la liste : page vide, page hors limites signalee', () => {
    expect(paginationServeur(0, 1, 25, 0)).toEqual({ page: 1, pages: 1, debut: 0, fin: 0, horsLimites: false });
    expect(paginationServeur(30, 2, 25, 5)).toMatchObject({ debut: 26, fin: 30, pages: 2 });
    expect(paginationServeur(30, 4, 25, 0)).toMatchObject({ horsLimites: true, pages: 2 });
  });

  it('limite atteinte : signalee a partir de la limite, jamais en dessous', () => {
    expect(limiteAtteinte(999)).toBe(false);
    expect(limiteAtteinte(1000)).toBe(true);
    expect(limiteAtteinte(500, 500)).toBe(true);
    expect(limiteAtteinte(null)).toBe(false);
    expect(messageLimite(10, 500)).toBeNull();
    expect(messageLimite(500, 500, 'postes')).toContain('500 postes');
  });

  it('export par lots : toutes les lignes filtrees, lots de 1 000, arret sur un lot incomplet', async () => {
    const appels: Appel[] = [];
    const r = await lireParLots(() => fausseRequete(table(2500), appels), { recherche: '', filtres: {}, tri: null, sens: 'asc' }, {});
    expect(r).toMatchObject({ erreur: '', plafonne: false });
    expect(r.lignes).toHaveLength(2500);
    expect(appels.filter((a) => a[0] === 'range')).toEqual([['range', 0, 999], ['range', 1000, 1999], ['range', 2000, 2999]]);
  });

  it('export par lots : plafond annonce, erreur remontee avec les lignes deja lues', async () => {
    const p = await lireParLots(() => fausseRequete(table(5000)), { recherche: '', filtres: {}, tri: null, sens: 'asc' }, {}, { lot: 1000, plafond: 3000 });
    expect(p.lignes).toHaveLength(3000);
    expect(p.plafonne).toBe(true);
    const e = await lireParLots(() => fausseRequete(table(5000), [], 1000), { recherche: '', filtres: {}, tri: null, sens: 'asc' }, {});
    expect(e.erreur).toBe('refus de test');
    expect(e.lignes).toHaveLength(1000);
  });

  it('lecture complete pour des totaux : ordre stable par colonne en second', async () => {
    const appels: Appel[] = [];
    const r = await lireTout(() => fausseRequete(table(1000), appels), 'id');
    expect(r.lignes).toHaveLength(1000);
    // Un lot plein exactement : un second lot (vide) confirme la fin.
    expect(appels.filter((a) => a[0] === 'range')).toEqual([['range', 0, 999], ['range', 1000, 1999]]);
    expect(appels).toContainEqual(['order', 'id', { ascending: true, nullsFirst: false }]);
  });
});
