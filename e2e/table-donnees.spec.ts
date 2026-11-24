import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Table de donnees avancee et mode sombre (D-252), avec l'API simulee :
// filtres a plusieurs valeurs et pastilles, colonnes et densite gardees
// apres rechargement, selection et export CSV de la selection, bascule du
// theme dans l'en-tete.

const site = (id: string, name: string, type: string, actif: boolean) => ({
  id, name, type, organisation_id: null, address: null, city: 'Boké', country: 'Guinée', latitude: null, longitude: null,
  contact_name: `Contact ${name}`, contact_phone: null, contact_email: null, capacity: null, is_active: actif, responsable_id: null, notes: null,
});
const JEU = {
  profiles: PROFIL,
  sites: [site('s1', 'Mine Sangaredi', 'mine', true), site('s2', 'Port de Kamsar', 'port', true), site('s3', 'Dépôt nord', 'depot', false)],
  affectations_sites: [],
  journal_affectations_sites: [],
};

const ouvrir = async (page: Page, adresse: string) => {
  await page.setViewportSize({ width: 1600, height: 1100 });
  await page.goto(adresse);
};

test.describe('Table de donnees avancee (D-252)', () => {
  test('filtres multiples, pastilles retirables, colonnes et densite gardees, export de la selection', async ({ page }) => {
    await simulerApi(page, JEU);
    await ouvrir(page, '/admin/sites');
    await expect(page.getByRole('button', { name: 'Fiche Mine Sangaredi' })).toBeVisible();

    // Deux valeurs du meme filtre : l'une ou l'autre.
    await page.getByText('Filtres multiples').click();
    await page.getByRole('checkbox', { name: 'Mine', exact: true }).check();
    await page.getByRole('checkbox', { name: 'Port', exact: true }).check();
    await expect(page).toHaveURL(/f\.type=mine%7Cport|f\.type=mine\|port/);
    await expect(page.getByRole('button', { name: 'Fiche Dépôt nord' })).toHaveCount(0);
    await expect(page.getByRole('button', { name: 'Fiche Port de Kamsar' })).toBeVisible();
    await expect(page.getByLabel('Filtrer : Type')).toHaveValue('mine|port');
    const pastilles = page.getByRole('list', { name: 'Filtres actifs' });
    await pastilles.getByRole('button', { name: /Retirer le filtre Type : Port/ }).click();
    await expect(page.getByRole('button', { name: 'Fiche Port de Kamsar' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Effacer les filtres' }).click();
    await expect(page.getByRole('button', { name: 'Fiche Dépôt nord' })).toBeVisible();

    // Colonne masquee par defaut reaffichee, densite compacte : gardees apres rechargement.
    await page.getByText('Colonnes', { exact: true }).click();
    await page.getByRole('checkbox', { name: 'Contact', exact: true }).check();
    await page.getByText('Colonnes', { exact: true }).click();
    await page.getByRole('button', { name: 'Lignes confortables' }).click();
    await expect(page.getByRole('button', { name: 'Lignes compactes' })).toHaveAttribute('aria-pressed', 'true');
    await page.reload();
    await expect(page.getByRole('columnheader', { name: 'Contact', exact: true })).toBeVisible();
    await expect(page.getByRole('button', { name: 'Lignes compactes' })).toBeVisible();

    // Selection gardee, export CSV de la selection seule.
    await page.getByRole('button', { name: 'Sélectionner', exact: true }).click();
    await page.getByRole('checkbox', { name: 'Sélectionner Fiche Mine Sangaredi' }).check();
    await page.getByRole('checkbox', { name: 'Sélectionner Fiche Dépôt nord' }).check();
    const barre = page.getByRole('toolbar', { name: 'Actions groupées' });
    await expect(barre).toContainText('2 sélectionnés');
    const telechargement = page.waitForEvent('download');
    await barre.getByRole('button', { name: 'Exporter la sélection (CSV)' }).click();
    const fichier = await telechargement;
    expect(fichier.suggestedFilename()).toMatch(/_selection/);
  });

  test('mode sombre : bascule dans l\'en-tete, gardee apres rechargement', async ({ page }) => {
    await simulerApi(page, JEU);
    await page.emulateMedia({ colorScheme: 'light' });
    await ouvrir(page, '/admin/sites');
    const html = page.locator('html');
    await expect(html).not.toHaveClass(/sombre/);
    const bascule = page.getByTestId('bascule-theme');
    await expect(bascule).toHaveAccessibleName(/Thème : Système/);
    await bascule.click(); // Clair
    await expect(bascule).toHaveAccessibleName(/Thème : Clair/);
    await bascule.click(); // Sombre
    await expect(html).toHaveClass(/sombre/);
    const fond = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
    expect(fond).toBe('rgb(20, 17, 16)');
    await page.reload();
    await expect(html).toHaveClass(/sombre/);
    await page.getByTestId('bascule-theme').click(); // Systeme (appareil clair)
    await expect(html).not.toHaveClass(/sombre/);
  });
});
