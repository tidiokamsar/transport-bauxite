import { describe, expect, it } from 'vitest';
import { deplacerChamp, optionsChamp, verifierDefinition, type ChampDefinitionFiche } from './definitionFiche';

const champ: ChampDefinitionFiche = {
  id: 'compteur', libelle: 'Compteur', section: 'Engin', aide: '', type: 'entier', obligatoire: true, options: '',
};

describe('Brouillon du constructeur de fiches', () => {
  it('exige un nom et des questions complètes', () => {
    expect(verifierDefinition('', [])).toHaveLength(2);
    expect(verifierDefinition('Inspection', [{ ...champ, libelle: ' ', type: 'choix' }])).toHaveLength(2);
    expect(verifierDefinition('Inspection', [champ])).toEqual([]);
  });

  it('affiche les options uniques et non vides', () => {
    expect(optionsChamp({ ...champ, options: ' OK \n\n À vérifier\nOK' })).toEqual(['OK', 'À vérifier']);
  });

  it('réordonne sans muter le brouillon et respecte les limites', () => {
    const photo = { ...champ, id: 'autre', libelle: 'Observation' };
    const champs = [champ, photo];
    expect(deplacerChamp(champs, 1, -1)).toEqual([photo, champ]);
    expect(champs[0]).toBe(champ);
    expect(deplacerChamp(champs, 0, -1)).toBe(champs);
  });
});
