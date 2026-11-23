import { describe, expect, it } from 'vitest';
import { ONGLETS_DISPATCH, adresseOnglet, ongletDeRoute, redirectionOnglet } from './pagesDispatch';
import { lireRoute } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';

// Sous-pages routees du Dispatch (lot T4 restes).

describe('sous-pages du Dispatch', () => {
  it('chaque sous-page est declaree dans la table des routes, sous le Dispatch', () => {
    for (const o of ONGLETS_DISPATCH) {
      const r = routeDeVue(o.vue);
      expect(r, o.vue).toBeDefined();
      if (o.vue !== 'dispatch') expect(r?.parent).toBe('dispatch');
    }
  });

  it('adresse et lecture se correspondent', () => {
    for (const o of ONGLETS_DISPATCH) expect(ongletDeRoute(lireRoute(adresseOnglet(o.cle)))).toBe(o.cle);
    expect(adresseOnglet('supervision')).toBe('/operations/dispatch/supervision');
    expect(adresseOnglet('affectations')).toBe('/operations/dispatch');
  });

  it('l\'ancienne forme ?onglet= est redirigee en gardant le contexte', () => {
    expect(redirectionOnglet(lireRoute('/operations/dispatch?onglet=shift&date=2026-11-23'))).toBe('/operations/dispatch/shift?date=2026-11-23');
    expect(redirectionOnglet(lireRoute('/operations/dispatch?onglet=inconnu'))).toBe('/operations/dispatch');
    expect(redirectionOnglet(lireRoute('/operations/dispatch'))).toBeNull();
    expect(redirectionOnglet(lireRoute('#/dispatch?onglet=voyages'))).toBe('/operations/dispatch/voyages');
  });
});
