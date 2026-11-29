import { describe, expect, it } from 'vitest';
import {
  appliquerRegle, champsLus, confianceDe, controlerPoids, dateHeureLocale, extraireChamps, lireRegles,
  niveauConfiance, normaliserPoids, normaliserUnite, type ReglesGabarit,
} from './extraction';

// GABARIT D'ESSAI, PAS UN VRAI TICKET CBG. Les regles ci-dessous recopient
// le gabarit « essai-generique » de la migration 20270113120000 ; les textes
// sont fabriques pour les tests (aucun ticket CBG reel n'a ete fourni,
// D-243). Ils ne decrivent pas la mise en page d'un vrai ticket.
const REGLES_ESSAI: ReglesGabarit = lireRegles({
  separateur_decimal: ',',
  champs: {
    ticket: { regex: '(?:TICKET|BON|PESEE|PESAGE)\\s*(?:N\\s*[°ºO0]\\.?|NO\\.?|NUM(?:ERO)?\\.?)\\s*[:#]?\\s*([A-Z0-9][A-Z0-9/-]{2,19})', drapeaux: 'i' },
    date: { regex: '\\b(\\d{1,2}[/.-]\\d{1,2}[/.-]\\d{2,4})\\b', drapeaux: '' },
    heure: { regex: '\\b(\\d{1,2}[:hH]\\d{2}(?::\\d{2})?)\\b', drapeaux: '' },
    immatriculation: { regex: '(?:IMMAT(?:RICULATION)?|CAMION|VEHICULE|V[EÉ]HICULE|PLAQUE)\\s*[:.]?\\s*([A-Z0-9][A-Z0-9 -]{3,14}[A-Z0-9])', drapeaux: 'i' },
    brut: { regex: '(?:BRUT|GROSS|POIDS\\s*1)\\s*[:.]?\\s*(\\d[\\d .,]*\\d|\\d)', drapeaux: 'i' },
    tare: { regex: '(?:TARE|POIDS\\s*2)\\s*[:.]?\\s*(\\d[\\d .,]*\\d|\\d)', drapeaux: 'i' },
    net: { regex: '(?:NET)\\s*[:.]?\\s*(\\d[\\d .,]*\\d|\\d)', drapeaux: 'i' },
    unite: { regex: '\\b(KG|TONNES?|T)\\b', drapeaux: 'i' },
    site: { regex: '(?:PONT|BASCULE|SITE)\\s*[:.]?\\s*([A-Z0-9][A-Z0-9 -]{1,30}[A-Z0-9])', drapeaux: 'i' },
  },
});

// Texte fabrique n° 1 (gabarit d'essai, pas un vrai ticket CBG) : poids en kg.
const TEXTE_ESSAI_KG = [
  'TICKET DE PESEE ESSAI',
  'Ticket N° ESSAI-0001',
  'Date : 12/03/2001   Heure : 14:35',
  'Immatriculation : ESSAI 123 AB',
  'Pont : ESSAI-PB1',
  'Brut : 52 400 KG',
  'Tare : 14 300 KG',
  'Net : 38 100 KG',
].join('\n');

// Texte fabrique n° 2 (gabarit d'essai, pas un vrai ticket CBG) : poids en
// tonnes, virgule decimale, champs manquants.
const TEXTE_ESSAI_T = [
  'BON NO ESSAI/77',
  'Poids 1 : 50,20 T',
  'Poids 2 : 14,05 T',
].join('\n');

describe('extraction OCR (gabarit d\'essai, pas un vrai ticket CBG)', () => {
  it('lit tous les champs du texte fabrique en kilogrammes', () => {
    const p = extraireChamps(TEXTE_ESSAI_KG, REGLES_ESSAI);
    expect(p.ticket.valeur).toBe('ESSAI-0001');
    expect(p.date.valeur).toBe('12/03/2001');
    expect(p.heure.valeur).toBe('14:35');
    expect(p.immatriculation.valeur).toBe('ESSAI 123 AB');
    expect(p.brut.valeur).toBe('52400');
    expect(p.tare.valeur).toBe('14300');
    expect(p.net.valeur).toBe('38100');
    expect(p.unite.valeur).toBe('kg');
    expect(p.site.valeur).toBe('ESSAI-PB1');
    expect(champsLus(p)).toBe(9);
  });

  it('laisse vides les champs non lus, sans valeur par defaut', () => {
    const p = extraireChamps(TEXTE_ESSAI_T, REGLES_ESSAI);
    expect(p.ticket.valeur).toBe('ESSAI/77');
    expect(p.brut.valeur).toBe('50.20');
    expect(p.tare.valeur).toBe('14.05');
    expect(p.unite.valeur).toBe('t');
    expect(p.net.valeur).toBeNull();
    expect(p.date.valeur).toBeNull();
    expect(p.heure.valeur).toBeNull();
    expect(p.immatriculation.valeur).toBeNull();
    expect(p.net.confiance).toBeNull();
  });

  it('ne lit rien sur un texte vide ou sans gabarit', () => {
    expect(champsLus(extraireChamps('', REGLES_ESSAI))).toBe(0);
    expect(champsLus(extraireChamps(TEXTE_ESSAI_KG, { champs: {} }))).toBe(0);
  });

  it('prend le texte d\'une zone quand le gabarit en definit une', () => {
    const regles: ReglesGabarit = { champs: { ticket: { zone: { gauche: 0, haut: 0, largeur: 0.5, hauteur: 0.1 } } } };
    const p = extraireChamps('autre texte', regles, [], { ticket: '\n  essai-42 \n' });
    expect(p.ticket.valeur).toBe('ESSAI-42');
  });

  it('calcule la confiance depuis les mots reconnus, inconnue sinon', () => {
    const mots = [{ texte: 'ESSAI-0001', confiance: 91 }, { texte: '52', confiance: 70 }, { texte: '400', confiance: 80 }];
    const p = extraireChamps(TEXTE_ESSAI_KG, REGLES_ESSAI, mots);
    expect(p.ticket.confiance).toBe(91);
    expect(p.brut.confiance).toBe(75);
    expect(p.tare.confiance).toBeNull();
    expect(confianceDe(null, mots)).toBeNull();
    expect(niveauConfiance(91)).toBe('eleve');
    expect(niveauConfiance(70)).toBe('moyen');
    expect(niveauConfiance(10)).toBe('faible');
    expect(niveauConfiance(null)).toBe('inconnu');
  });

  it('ignore une expression invalide au lieu d\'echouer', () => {
    expect(appliquerRegle('abc', { regex: '([' })).toBeNull();
  });

  it('normalise poids et unites', () => {
    expect(normaliserPoids('38 100')).toBe('38100');
    expect(normaliserPoids('38,10')).toBe('38.10');
    expect(normaliserPoids('38.100')).toBe('38100');
    expect(normaliserPoids('38,10', '.')).toBe('3810');
    expect(normaliserPoids('38.10', '.')).toBe('38.10');
    expect(normaliserPoids('3B,1')).toBeNull();
    expect(normaliserUnite('Tonnes')).toBe('t');
    expect(normaliserUnite('kg')).toBe('kg');
    expect(normaliserUnite('lb')).toBeNull();
  });

  it('assemble date et heure, refuse une date impossible', () => {
    expect(dateHeureLocale('12/03/2001', '14:35')).toBe('2001-03-12T14:35');
    expect(dateHeureLocale('1.3.01', '9h05')).toBe('2001-03-01T09:05');
    expect(dateHeureLocale('31/02/2001', '10:00')).toBeNull();
    expect(dateHeureLocale('12/03/2001', null)).toBeNull();
    expect(dateHeureLocale('12/03/2001', '25:00')).toBeNull();
  });

  it('controle la coherence net = brut - tare', () => {
    expect(controlerPoids({ brut: '52400', tare: '14300', net: '38100' }).niveau).toBe('ok');
    expect(controlerPoids({ brut: '52400', tare: '14300', net: '38000' }).niveau).toBe('bloquant');
    expect(controlerPoids({ brut: '10', tare: '14' }).niveau).toBe('bloquant');
    expect(controlerPoids({ brut: '52,4', tare: null }).niveau).toBe('attention');
    expect(controlerPoids({ brut: '50,20', tare: '14,05' }).detail).toBe('Net = 36.15');
  });

  it('lit des regles mal formees sans planter', () => {
    expect(lireRegles(null).champs).toEqual({});
    expect(lireRegles({ champs: { inconnu: { regex: 'x' }, ticket: 'x' } }).champs).toEqual({});
  });
});
