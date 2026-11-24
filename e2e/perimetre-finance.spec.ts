import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Perimetre site des pieces financieres (D-225) avec l'API simulee : la RLS
// du serveur retire les pieces hors site ; l'ecran le dit quand la liste est
// vide pour un compte borne, et ne le dit pas pour un compte global.

const SITE = { id: 's1', name: 'Mine A', type: 'mine', is_active: true };
const PROFIL_SITE = [{ ...PROFIL[0], site_id: 's1' }];
const MENTION = /Votre compte est limité à son site/;

const aller = async (page: Page, ecran: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: ecran, exact: true }).click();
};

test.describe('Perimetre site des pieces financieres', () => {
  test('recouvrement vide pour un compte de site : mention du perimetre', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL_SITE, sites: [SITE], v_creances: [], contrats: [] });
    await aller(page, 'Recouvrement');
    await expect(page.getByText('Aucune créance')).toBeVisible();
    await expect(page.getByText(MENTION)).toBeVisible();
  });

  test('recouvrement vide pour un compte global : aucune mention', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [SITE], v_creances: [], contrats: [] });
    await aller(page, 'Recouvrement');
    await expect(page.getByText('Aucune créance')).toBeVisible();
    await expect(page.getByText(MENTION)).toHaveCount(0);
  });

  test('factures Neemba vides pour un compte de site : mention du perimetre', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL_SITE, sites: [SITE], factures_fournisseur: [], contrats: [] });
    await aller(page, 'Contrôle factures Neemba');
    await expect(page.getByText('Aucune facture du loueur')).toBeVisible();
    await expect(page.getByText(/factures Neemba ne sont rattachées à aucun site/)).toBeVisible();
  });
});
