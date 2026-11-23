import { describe, expect, it } from 'vitest';
import { PAGES_ADMIN, adresseAdminDepuisParametres } from './pagesAdmin';
import { lireRoute, routeListe } from '../ui/routeur';
import { routeDeVue } from '../../routes/catalogue';

// Administration decoupee en pages (lot T4 restes).

describe('pages de l\'Administration', () => {
  it('chaque page est declaree sous Parametres, avec le droit settings', () => {
    for (const p of PAGES_ADMIN) {
      const r = routeDeVue(p.vue);
      expect(r, p.vue).toBeDefined();
      expect(r?.parent).toBe('settings');
      expect(r?.droit).toEqual(['settings']);
      expect(lireRoute(routeListe(p.vue)).vue).toBe(p.vue);
    }
  });

  it('les anciennes adresses de Parametres sont redirigees', () => {
    expect(adresseAdminDepuisParametres(lireRoute('/admin/parametres'))).toBe('/admin/utilisateurs');
    expect(adresseAdminDepuisParametres(lireRoute('/admin/parametres?onglet=general'))).toBe('/admin/reglages');
    expect(adresseAdminDepuisParametres(lireRoute('/admin/parametres?onglet=pneus'))).toBe('/admin/pneus');
    expect(adresseAdminDepuisParametres(lireRoute('/admin/parametres/nouveau'))).toBe('/admin/utilisateurs/nouveau');
    expect(adresseAdminDepuisParametres(lireRoute('/admin/parametres/u1/modifier?onglet=users'))).toBe('/admin/utilisateurs/u1/modifier');
    expect(adresseAdminDepuisParametres(lireRoute('#/settings?onglet=connexions'))).toBe('/admin/journal-connexions');
  });
});
