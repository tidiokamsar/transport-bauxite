import { describe, expect, it } from 'vitest';
import { MENTION_PERIMETRE_FINANCE, MENTION_PERIMETRE_NEEMBA, detailVidePerimetre, perimetreBorne } from './perimetreFinance';

describe('perimetre des pieces financieres (D-225)', () => {
  it('profil global : non borne', () => {
    expect(perimetreBorne({ site_id: null, perimetre_affecte: false })).toBe(false);
    expect(perimetreBorne({ site_id: null })).toBe(false);
  });
  it('profil affecte a un site ou par affectations : borne', () => {
    expect(perimetreBorne({ site_id: 'a', perimetre_affecte: false })).toBe(true);
    expect(perimetreBorne({ site_id: null, perimetre_affecte: true })).toBe(true);
  });
  it('profil absent : non borne (aucune mention inventee)', () => {
    expect(perimetreBorne(null)).toBe(false);
  });
  it('etat vide : mention ajoutee seulement pour un compte borne', () => {
    expect(detailVidePerimetre('Aucune facture.', false)).toBe('Aucune facture.');
    expect(detailVidePerimetre('Aucune facture.', true)).toBe(`Aucune facture. ${MENTION_PERIMETRE_FINANCE}`);
    expect(detailVidePerimetre('Aucune facture.', true, MENTION_PERIMETRE_NEEMBA)).toBe(`Aucune facture. ${MENTION_PERIMETRE_NEEMBA}`);
  });
});
