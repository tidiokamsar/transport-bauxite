import { describe, expect, it } from 'vitest';
import { champsVisibles, deplacerChamp, optionsChamp, verifierDefinition, type ChampDefinitionFiche } from './definitionFiche';

const champ: ChampDefinitionFiche = {
  id: 'compteur', libelle: 'Compteur', section: 'Engin', aide: '', type: 'entier', obligatoire: true, options: '',
};

describe('Brouillon du constructeur de fiches', () => {
  it('valide les options et utilise le choix coché dans les conditions', () => {
    const cases = { ...champ, type: 'cases' as const, options: 'Freins\nPneus' };
    const radio = { ...champ, id: 'decision', type: 'radio' as const, options: 'Oui\nNon', valeurDefaut: 'Oui' };
    const condition = { ...champ, id: 'note', afficherSi: { source: champ.id, valeur: 'Pneus' } };
    expect(verifierDefinition('Inspection', [cases, radio, condition])).toEqual([]);
    expect(verifierDefinition('Inspection', [{ ...cases, options: '' }, { ...radio, valeurDefaut: 'Autre' }])).toHaveLength(2);
    expect(champsVisibles([cases, radio, condition], { compteur: 'Freins\nPneus' })).toEqual([cases, radio, condition]);
    expect(champsVisibles([cases, radio, condition], { compteur: 'Freins' })).toEqual([cases, radio]);
  });
  it('compare un seuil décimal et distingue zéro d’une réponse vide', () => {
    const alerte = { ...champ, id: 'alerte', afficherSi: { source: champ.id, operateur: 'superieur' as const, valeur: '2,5' } };
    const controle = { ...champ, id: 'controle', afficherSi: { source: champ.id, operateur: 'renseigne' as const, valeur: '' } };
    expect(verifierDefinition('Inspection', [champ, alerte, controle])).toEqual([]);
    expect(champsVisibles([champ, alerte, controle], { compteur: '0' })).toEqual([champ, controle]);
    expect(champsVisibles([champ, alerte, controle], { compteur: '3' })).toEqual([champ, alerte, controle]);
    expect(champsVisibles([champ, alerte, controle], { compteur: ' ' })).toEqual([champ]);
  });
  it('applique les conditions en chaîne sans utiliser les réponses masquées', () => {
    const anomalie = { ...champ, id: 'anomalie', afficherSi: { source: champ.id, valeur: '100' } };
    const motif = { ...champ, id: 'motif', afficherSi: { source: anomalie.id, valeur: 'Oui' } };
    expect(champsVisibles([champ, anomalie, motif], { compteur: '99', anomalie: 'Oui' })).toEqual([champ]);
    expect(champsVisibles([champ, anomalie, motif], { compteur: '100', anomalie: 'Oui' })).toEqual([champ, anomalie, motif]);
    expect(verifierDefinition('Inspection', [anomalie, champ])).toHaveLength(1);
  });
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
