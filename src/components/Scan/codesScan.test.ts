import { describe, expect, it } from 'vitest';
import {
  analyserCode, cheminFicheArticle, cheminFichePneu, choisirCorrespondance, contenuQr, messageIntrouvable, planifier,
  routeEtiquettesArticles, routeEtiquettesPneus,
} from './codesScan';
import { MARGE_QR, cheminSvgQr, matriceQr } from './qr';

// D-219 : contenu des etiquettes QR et analyse d'un code scanne ou saisi.

const ID = '3f2b8c1e-5a4d-4e6f-9b7a-0c1d2e3f4a5b';
const ORIGINE = 'https://sigtb.exemple.invalid';

describe('contenu du QR (D-219)', () => {
  it('porte l’adresse stable de la fiche du pneu ou de l’article', () => {
    expect(cheminFichePneu(ID)).toBe(`/flotte/pneus/${ID}`);
    expect(cheminFicheArticle(ID)).toBe(`/achats/stocks/article-${ID}`);
    expect(contenuQr(ORIGINE, 'pneu', ID)).toBe(`${ORIGINE}/flotte/pneus/${ID}`);
    expect(contenuQr(`${ORIGINE}/`, 'article', ID)).toBe(`${ORIGINE}/achats/stocks/article-${ID}`);
  });

  it('refuse une etiquette sans fiche', () => {
    expect(() => contenuQr(ORIGINE, 'pneu', '')).toThrow();
  });

  it('adresses des pages d’impression', () => {
    expect(routeEtiquettesPneus()).toBe('/flotte/pneus/etiquettes/imprimer');
    expect(routeEtiquettesPneus(ID)).toBe(`/flotte/pneus/etiquettes/imprimer?pneu=${ID}`);
    expect(routeEtiquettesArticles(ID)).toBe(`/achats/stocks/etiquettes/imprimer?article=${ID}`);
  });

  it('le QR genere se relit dans les deux sens (aller-retour)', () => {
    const contenu = contenuQr(ORIGINE, 'pneu', ID);
    expect(analyserCode(contenu)).toEqual({ type: 'fiche', objet: 'pneu', id: ID });
    expect(analyserCode(contenuQr(ORIGINE, 'article', ID))).toEqual({ type: 'fiche', objet: 'article', id: ID });
  });
});

describe('matrice QR', () => {
  it('produit une matrice carree de version valide avec ses reperes', () => {
    const m = matriceQr(contenuQr(ORIGINE, 'pneu', ID));
    expect((m.taille - 17) % 4).toBe(0);
    expect(m.taille).toBeGreaterThanOrEqual(21);
    // Coins des trois motifs de reperage : modules sombres.
    expect(m.sombre(0, 0)).toBe(true);
    expect(m.sombre(0, m.taille - 1)).toBe(true);
    expect(m.sombre(m.taille - 1, 0)).toBe(true);
    // Separateur blanc autour du repere superieur gauche.
    expect(m.sombre(7, 7)).toBe(false);
    const chemin = cheminSvgQr(m);
    expect(chemin.startsWith(`M${MARGE_QR} ${MARGE_QR}h1v1h-1z`)).toBe(true);
  });

  it('refuse un contenu vide ou non ASCII', () => {
    expect(() => matriceQr('')).toThrow();
    expect(() => matriceQr('pneu é')).toThrow();
  });
});

describe('analyse d’un code scanne (D-219)', () => {
  it('reconnait le code SIGTB d’un pneu, casse et espaces ignores', () => {
    expect(analyserCode(' pn-000123 ')).toEqual({ type: 'code', objet: 'pneu', code: 'PN-000123' });
  });

  it('un autre texte est cherche dans l’objet de l’ecran', () => {
    expect(analyserCode('FLT-001')).toEqual({ type: 'texte', code: 'FLT-001' });
    expect(analyserCode('PN-12')).toEqual({ type: 'texte', code: 'PN-12' });
    expect(analyserCode('   ')).toEqual({ type: 'vide' });
  });

  it('lit le chemin d’une adresse SIGTB, quelle que soit l’instance, sans jamais la suivre', () => {
    expect(analyserCode(`https://autre.invalid/flotte/pneus/${ID.toUpperCase()}?onglet=synthese`)).toEqual({ type: 'fiche', objet: 'pneu', id: ID });
  });

  it('refuse une adresse etrangere ou une autre fiche', () => {
    expect(analyserCode('https://exemple.invalid/payer').type).toBe('refuse');
    expect(analyserCode(`${ORIGINE}/flotte/pneus/engin-${ID}`).type).toBe('refuse');
    expect(analyserCode(`${ORIGINE}/achats/stocks/depot-${ID}`).type).toBe('refuse');
    expect(analyserCode(`${ORIGINE}/flotte/pneus/pas-un-uuid`).type).toBe('refuse');
    expect(analyserCode('http://[illisible').type).toBe('refuse');
  });
});

describe('plan de recherche', () => {
  it('ouvre une fiche, cherche un code ou affiche un message', () => {
    expect(planifier({ type: 'fiche', objet: 'article', id: ID }, 'pneu')).toEqual({ action: 'ouvrir', objet: 'article', id: ID });
    expect(planifier({ type: 'code', objet: 'pneu', code: 'PN-000001' }, 'article')).toEqual({ action: 'chercher', objet: 'pneu', code: 'PN-000001' });
    expect(planifier({ type: 'texte', code: 'FLT-001' }, 'article')).toEqual({ action: 'chercher', objet: 'article', code: 'FLT-001' });
    expect(planifier({ type: 'texte', code: 'MX123' }, 'pneu')).toEqual({ action: 'chercher', objet: 'pneu', code: 'MX123' });
    expect(planifier({ type: 'vide' }, 'pneu').action).toBe('message');
    expect(planifier({ type: 'refuse', raison: 'Non.' }, 'pneu')).toEqual({ action: 'message', message: 'Non.' });
  });

  it('message d’un code inconnu', () => {
    expect(messageIntrouvable('pneu', 'PN-999999')).toContain('Aucun pneu avec ce code');
    expect(messageIntrouvable('article', 'X')).toContain('Aucun article avec ce code');
  });
});

describe('verification du resultat du serveur', () => {
  const lignes = [
    { id: 'a', code_sigtb: 'PN-000001', numero_serie: 'MX9', tire_number: 'PN-000001' },
    { id: 'b', code_sigtb: 'PN-000002', numero_serie: 'pn-000001', tire_number: null },
  ];
  it('retient la ligne au code identique, dans l’ordre de priorite des champs', () => {
    expect(choisirCorrespondance(lignes, 'pn-000001', ['code_sigtb', 'numero_serie'])?.id).toBe('a');
    expect(choisirCorrespondance(lignes, 'mx9', ['code_sigtb', 'numero_serie'])?.id).toBe('a');
  });
  it('ne prend jamais une ligne qui ne correspond pas', () => {
    expect(choisirCorrespondance(lignes, 'PN-000003', ['code_sigtb', 'numero_serie'])).toBeNull();
    expect(choisirCorrespondance(lignes, '', ['code_sigtb'])).toBeNull();
  });
});
