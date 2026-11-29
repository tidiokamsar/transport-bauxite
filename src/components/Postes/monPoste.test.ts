import { describe, expect, it } from 'vitest';
import { CLOTURE_VIDE, argsCloture, choisirPoste, erreursCloture, lignesObjectif, lireConsignesDetail, voyageEnCours, voyageNonTermine } from './monPoste';

// Mon poste (D-240) : regles pures de l'ecran du chef de poste.

describe('cloture structuree', () => {
  it('exige au moins un champ, et un motif si des voyages ne sont pas termines', () => {
    expect(erreursCloture(CLOTURE_VIDE, 0).consignes).toBeDefined();
    expect(erreursCloture({ ...CLOTURE_VIDE, remarque: 'Rien à signaler' }, 0)).toEqual({});
    expect(erreursCloture({ ...CLOTURE_VIDE, camions_indisponibles: ['c1'] }, 0)).toEqual({});
    expect(erreursCloture({ ...CLOTURE_VIDE, remarque: 'RAS' }, 2).motif).toContain('2 voyage(s)');
    expect(erreursCloture({ ...CLOTURE_VIDE, remarque: 'x'.repeat(2001) }, 0).remarque).toBeDefined();
  });
  it('construit les arguments sans champ vide ni camion en double', () => {
    const a = argsCloture('p1', { ...CLOTURE_VIDE, points_attention: '  Piste  ', camions_indisponibles: ['c1', 'c1', 'c2'] }, 3);
    expect(a).toEqual({
      p_poste_id: 'p1', p_points_attention: 'Piste', p_camions_indisponibles: ['c1', 'c2'], p_consignes_securite: null,
      p_remarque: null, p_rapport: null, p_motif: null, p_version: 3,
    });
  });
  it('lit le detail des consignes de facon defensive', () => {
    expect(lireConsignesDetail(null)).toBeNull();
    expect(lireConsignesDetail([])).toBeNull();
    const d = lireConsignesDetail({ points_attention: 'A', camions_indisponibles: [{ vehicle_id: 'v', immatriculation: 'X' }, 3], remarque: ' ' });
    expect(d?.points_attention).toBe('A');
    expect(d?.camions_indisponibles).toHaveLength(1);
    expect(d?.remarque).toBeNull();
  });
});

describe('choix du poste et objectif', () => {
  const p = (id: string, statut: string, resp: string | null, ouvert: string) => ({ id, statut, responsable_id: resp, date_poste: '2026-11-29', ouvert_le: ouvert });
  it('prend le poste demande, sinon le plus recent ouvert dont on est responsable', () => {
    const liste = [p('a', 'ouvert', 'u', '2026-11-29T06:00'), p('b', 'en_cours', 'u', '2026-11-29T07:00'), p('c', 'ouvert', 'v', '2026-11-29T08:00')];
    expect(choisirPoste(liste, null, 'u')?.id).toBe('b');
    expect(choisirPoste(liste, 'c', 'u')?.id).toBe('c');
    expect(choisirPoste(liste, 'z', 'u')).toBeNull();
    expect(choisirPoste(liste, null, 'w')).toBeNull();
  });
  it('n\'invente aucune valeur d\'objectif', () => {
    expect(lignesObjectif([])[0].valeur).toContain('sans données');
    const l = lignesObjectif([{ tonnes_cible: 100, voyages_cible: null, tonnes_livrees: 40.5, voyages_livres: 2 }]);
    expect(l.find((x) => x.libelle === 'Voyages : objectif')?.valeur).toBe('sans données');
    expect(l.find((x) => x.libelle === 'Tonnes : objectif')?.valeur).toContain('100');
  });
  it('distingue voyage non termine et rotation en cours', () => {
    expect(voyageNonTermine('PLANNED')).toBe(true);
    expect(voyageEnCours('PLANNED')).toBe(false);
    expect(voyageEnCours('LOADING')).toBe(true);
    expect(voyageNonTermine('DELIVERED')).toBe(false);
  });
});
