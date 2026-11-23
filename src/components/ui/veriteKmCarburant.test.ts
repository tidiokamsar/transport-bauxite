import { describe, expect, it } from 'vitest';
import { NIVEAUX_VERITE, natureCarburantFiche, natureKmDossier, veriteCarburant, veriteKilometrage } from './niveauxVerite';

// Niveaux de verite du kilometrage et du carburant (lot T4, D-211 proposee) :
// seule la valeur validee est facturable ; absence = « Sans données », jamais
// une valeur supposee.

describe('veriteKilometrage', () => {
  it('valide facturable, mesure, declare et reference non facturables, estime etiquete', () => {
    expect(veriteKilometrage('valide')).toMatchObject({ niveau: 'valide', libelle: 'Validé' });
    expect(veriteKilometrage('releves')).toMatchObject({ niveau: 'saisi', libelle: 'Mesuré, non validé' });
    expect(veriteKilometrage('declare')).toMatchObject({ niveau: 'provisoire', libelle: 'Déclaré' });
    expect(veriteKilometrage('reference')).toMatchObject({ niveau: 'provisoire', libelle: 'Référence' });
    expect(veriteKilometrage('estime').libelle).toMatch(/non facturable/);
    expect(NIVEAUX_VERITE[veriteKilometrage('valide').niveau].facturable).toBe(true);
    for (const n of ['releves', 'declare', 'reference', 'estime'] as const) {
      expect(NIVEAUX_VERITE[veriteKilometrage(n).niveau].facturable).toBe(false);
    }
  });

  it('rien = sans donnees', () => {
    expect(veriteKilometrage(null)).toMatchObject({ niveau: 'absent', libelle: 'Sans données' });
    expect(veriteKilometrage(undefined).niveau).toBe('absent');
  });

  it('source de dossier_rotation : releves, compteurs du voyage, sinon rien (jamais suppose mesure)', () => {
    expect(natureKmDossier('releves_compteur du voyage (maximum - minimum)', 52)).toBe('releves');
    expect(natureKmDossier('trips.km_start et trips.km_end', 40)).toBe('declare');
    expect(natureKmDossier('sans releve kilometrique exploitable pour ce voyage', null)).toBeNull();
    expect(natureKmDossier('releves_compteur du voyage (maximum - minimum)', null)).toBeNull();
    expect(natureKmDossier('texte inconnu', 12)).toBeNull();
    expect(natureKmDossier(null, 12)).toBeNull();
  });
});

describe('veriteCarburant', () => {
  it('fiche validee seule validee ; fiche en attente, saisie unitaire et origine non lue jamais validees', () => {
    expect(veriteCarburant('fiche_validee')).toMatchObject({ niveau: 'valide', libelle: 'Validé' });
    expect(veriteCarburant('fiche_non_validee')).toMatchObject({ niveau: 'saisi', libelle: 'Non validé' });
    expect(veriteCarburant('saisie_unitaire')).toMatchObject({ niveau: 'provisoire', libelle: 'Déclaré' });
    expect(veriteCarburant('origine_inconnue')).toMatchObject({ niveau: 'saisi', libelle: 'Origine non lue' });
    expect(veriteCarburant(null)).toMatchObject({ niveau: 'absent', libelle: 'Sans données' });
  });

  it('nature selon la fiche d\'origine', () => {
    expect(natureCarburantFiche('validee', true)).toBe('fiche_validee');
    expect(natureCarburantFiche('archivee', true)).toBe('fiche_validee');
    expect(natureCarburantFiche('saisie', true)).toBe('fiche_non_validee');
    expect(natureCarburantFiche(null, true)).toBe('fiche_non_validee');
    expect(natureCarburantFiche(null, false)).toBe('saisie_unitaire');
    expect(natureCarburantFiche('validee', true, false)).toBe('origine_inconnue');
    expect(natureCarburantFiche(null, false, false)).toBe('origine_inconnue');
  });
});
