import { describe, expect, it } from 'vitest';
import {
  CATEGORIES_CONSIGNE, DUREE_DEFAUT_HEURES, DUREES_HEURES, destinataire, etatConsigne, libelleCategorie, motifAnnulationValide,
  texteConsigneValide,
} from './consignesDispatch';

describe('consignes du dispatch au chauffeur (D-215)', () => {
  it('etat : annulee et lue priment, expiree seulement sans lecture', () => {
    expect(etatConsigne({ annulee_le: null, lu_le: null, expiree: false })).toBe('non_lue');
    expect(etatConsigne({ annulee_le: null, lu_le: '2026-11-24T08:00:00Z', expiree: true })).toBe('lue');
    expect(etatConsigne({ annulee_le: null, lu_le: null, expiree: true })).toBe('expiree');
    expect(etatConsigne({ annulee_le: '2026-11-24T09:00:00Z', lu_le: '2026-11-24T08:00:00Z', expiree: false })).toBe('annulee');
  });

  it('texte et motif : bornes du serveur', () => {
    expect(texteConsigneValide('  ab ')).toBe(false);
    expect(texteConsigneValide('abc')).toBe(true);
    expect(texteConsigneValide('x'.repeat(501))).toBe(false);
    expect(motifAnnulationValide('non')).toBe(false);
    expect(motifAnnulationValide('Erreur de camion')).toBe(true);
  });

  it('categories et durees conformes au serveur', () => {
    expect(CATEGORIES_CONSIGNE.map((c) => c.code)).toEqual(['information', 'itineraire', 'chargement', 'dechargement', 'attente', 'securite', 'autre']);
    expect(libelleCategorie('securite')).toBe('Sécurité');
    expect(libelleCategorie('inconnue')).toBe('inconnue');
    expect(DUREES_HEURES.every((h) => h >= 1 && h <= 72)).toBe(true);
    expect(DUREES_HEURES).toContain(DUREE_DEFAUT_HEURES);
  });

  it('destinataire lisible, jamais invente', () => {
    expect(destinataire({ cible: 'voyage', immatriculation: 'RC-1', trip_reference: 'VYG-1' })).toBe('camion RC-1 (voyage VYG-1)');
    expect(destinataire({ cible: 'poste', immatriculation: null, trip_reference: null })).toBe('camion — (tout le poste)');
    expect(destinataire({ cible: 'camion', immatriculation: 'RC-2', trip_reference: null })).toBe('camion RC-2');
  });
});
