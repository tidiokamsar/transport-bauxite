import { describe, expect, it } from 'vitest';
import { erreursRegle, regleVersSaisie, routeRegles, saisieVersRegle, SAISIE_VIDE, type Regle } from './reglesCentre';

const regle: Regle = {
  id: 'r1', code: 'panne', libelle: 'Panne', origine: 'evenement', type_evenement: 'panne', source: null, conditions: { gravites: ['elevee'] },
  seuil: null, unite_seuil: null, duree_minutes: null, site_id: null, priorite: 'elevee', ouvrir_dossier: true,
  roles_destinataires: ['operations_manager'], delai_prise_en_charge_minutes: 30, escalade_roles: ['director'], escalade_delai_minutes: 30,
  validation_requise: true, separation_resolution_validation: true, actif: true, a_confirmer: false, decision: 'D-161',
};

describe('regles du centre de controle (D-161)', () => {
  it('aller-retour saisie : conditions conservees, regle confirmee', () => {
    const r = saisieVersRegle(regleVersSaisie(regle), regle);
    expect(r).toMatchObject({ code: 'panne', delai_prise_en_charge_minutes: 30, escalade_roles: ['director'], conditions: { gravites: ['elevee'] }, a_confirmer: false, source: null });
  });
  it('validation par un tiers implique la validation', () => {
    expect(saisieVersRegle({ ...regleVersSaisie(regle), validation_requise: false }, regle).validation_requise).toBe(true);
  });
  it('controles de saisie', () => {
    expect(erreursRegle({ ...SAISIE_VIDE, code: 'ok_1', libelle: 'Regle', type_evenement: 'panne' }, [])).toEqual([]);
    expect(erreursRegle({ ...SAISIE_VIDE, code: 'A', libelle: 'x', type_evenement: 'p' }, []).length).toBe(3);
    expect(erreursRegle({ ...SAISIE_VIDE, code: 'panne', libelle: 'Panne', type_evenement: 'panne' }, ['panne'])).toContain('Code déjà utilisé par une autre règle.');
    expect(erreursRegle({ ...SAISIE_VIDE, code: 'ok_1', libelle: 'Regle', type_evenement: 'panne', escalade_delai_minutes: '15' }, []).length).toBe(1);
    expect(erreursRegle({ ...SAISIE_VIDE, code: 'ok_1', libelle: 'Regle', type_evenement: 'panne', delai_prise_en_charge_minutes: '0' }, []).length).toBe(1);
  });
  it('routes', () => {
    expect(routeRegles()).toBe('/pilotage/controle/regles');
    expect(routeRegles('modifier', 'a b')).toBe('/pilotage/controle/regles/modifier?code=a+b');
  });
});
