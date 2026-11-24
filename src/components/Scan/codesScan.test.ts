import { describe, expect, it } from 'vitest';
import {
  analyserCode, cheminFicheArticle, cheminFichePneu, choisirCorrespondance, contenuQr, messageIntrouvable, planifier,
  routeEtiquettesArticles, routeEtiquettesPneus, cheminFiche, cheminFicheEngin, motifExact, restreindre, routeEtiquettesEngins,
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

describe('engin par scan (D-233)', () => {
  it('le QR d’un engin porte l’adresse de sa fiche et se relit', () => {
    expect(cheminFicheEngin(ID)).toBe(`/flotte/engins/${ID}`);
    expect(cheminFiche('engin', ID)).toBe(`/flotte/engins/${ID}`);
    const contenu = contenuQr(ORIGINE, 'engin', ID);
    expect(contenu).toBe(`${ORIGINE}/flotte/engins/${ID}`);
    expect(analyserCode(contenu)).toEqual({ type: 'fiche', objet: 'engin', id: ID });
    expect(analyserCode(`https://autre.invalid/flotte/engins/${ID.toUpperCase()}`)).toEqual({ type: 'fiche', objet: 'engin', id: ID });
  });

  it('adresse de la page d’impression des etiquettes des engins', () => {
    expect(routeEtiquettesEngins()).toBe('/flotte/engins/etiquettes/imprimer');
    expect(routeEtiquettesEngins(ID)).toBe(`/flotte/engins/etiquettes/imprimer?engin=${ID}`);
  });

  it('refuse une page annexe du registre des engins', () => {
    expect(analyserCode(`${ORIGINE}/flotte/engins/etiquettes/imprimer`).type).toBe('refuse');
    expect(analyserCode(`${ORIGINE}/flotte/engins/pas-un-uuid`).type).toBe('refuse');
  });

  it('une immatriculation saisie est cherchee comme engin dans le contexte engin', () => {
    expect(planifier(analyserCode(' rc-1234-a '), 'engin')).toEqual({ action: 'chercher', objet: 'engin', code: 'rc-1234-a' });
  });

  it('verifie l’immatriculation exacte, casse et espaces de bord ignores', () => {
    const engins = [{ id: 'a', registration: 'RC-1234-AB' }, { id: 'b', registration: 'RC-1234-A' }];
    expect(choisirCorrespondance(engins, ' rc-1234-a ', ['registration'])?.id).toBe('b');
    expect(choisirCorrespondance(engins, 'RC-1234', ['registration'])).toBeNull();
    expect(choisirCorrespondance(engins, 'RC 1234 A', ['registration'])).toBeNull();
  });

  it('le motif de recherche n’a aucun joker', () => {
    expect(motifExact(' RC_12%3 ')).toBe('RC\\_12\\%3');
    expect(motifExact('A\\B')).toBe('A\\\\B');
  });

  it('la distribution n’accepte qu’un engin', () => {
    expect(restreindre(planifier(analyserCode('PN-000123'), 'engin'), ['engin']).action).toBe('message');
    expect(restreindre(planifier({ type: 'fiche', objet: 'article', id: ID }, 'engin'), ['engin']).action).toBe('message');
    expect(restreindre(planifier({ type: 'fiche', objet: 'engin', id: ID }, 'engin'), ['engin'])).toEqual({ action: 'ouvrir', objet: 'engin', id: ID });
    expect(restreindre({ action: 'message', message: 'x' }, ['engin'])).toEqual({ action: 'message', message: 'x' });
  });

  it('message d’une immatriculation inconnue', () => {
    expect(messageIntrouvable('engin', 'RC-0000')).toContain('Aucun engin avec cette immatriculation');
  });
});
