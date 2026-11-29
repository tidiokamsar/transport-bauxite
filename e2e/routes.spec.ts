import { expect, test } from '@playwright/test';
import { ADMIN, PROFIL, simulerApi, menuLateral } from './api-simulee';

// Routes du lot T4 (routeur maison v2, adresses sans #, KD-11) : acces
// direct, actualisation, retour arriere, anciennes adresses #/ redirigees,
// adresse inconnue, droit refuse sans requete de donnees.

const SITES = [{ id: 's1', name: 'Mine de Sangaredi', code: 'SGD', type: 'mine', city: 'Sangaredi', status: 'active' }];

test.describe('Routes sans # (lot T4)', () => {
  test('acces direct, actualisation et retour arriere sur une adresse profonde', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: SITES });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/admin/sites');
    await expect(page).toHaveURL(/\/admin\/sites$/);
    await expect(page).toHaveTitle(/Sites/);
    await page.goto('/admin/sites/nouveau');
    await expect(page.getByRole('form', { name: 'Nouveau site' })).toBeVisible();
    await page.reload();
    await expect(page).toHaveURL(/\/admin\/sites\/nouveau$/);
    await expect(page.getByRole('form', { name: 'Nouveau site' })).toBeVisible();
    // Navigation interne par le menu (niveau « Suivi et contrôle » deplie par
    // menuLateral, lot S1), puis retour du navigateur sans rechargement.
    await menuLateral(page, 'Planification');
    await expect(page).toHaveURL(/\/operations\/planification$/);
    await page.goBack();
    await expect(page).toHaveURL(/\/admin\/sites\/nouveau$/);
    await expect(page.getByRole('form', { name: 'Nouveau site' })).toBeVisible();
  });

  test('anciennes adresses #/ (favoris, liens du serveur) remplacees par la nouvelle forme', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: SITES });
    await page.goto('/#/sites/nouveau');
    await expect(page).toHaveURL(/\/admin\/sites\/nouveau$/);
    await expect(page.getByRole('form', { name: 'Nouveau site' })).toBeVisible();
    await page.goto('/#/op-planification');
    await expect(page).toHaveURL(/\/operations\/planification$/);
    // Lien produit par le serveur (mes_validations, courriel D-160).
    await page.goto('/#/alerts');
    await expect(page).toHaveURL(/\/pilotage\/controle$/);
  });

  test('la racine ouvre Mon travail ; une adresse inconnue affiche introuvable, jamais une page blanche', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible();
    await page.goto('/inconnu/adresse');
    await expect(page.getByRole('heading', { name: /Introuvable ou hors de votre périmètre/ })).toBeVisible();
  });

  test('droit refuse : page « Accès non autorisé », aucune requete de donnees du module', async ({ page }) => {
    const chauffeur = [{ id: ADMIN, role: 'driver', full_name: 'Test Chauffeur', status: 'active', site_id: null }];
    await simulerApi(page, {
      profiles: chauffeur,
      role_permissions: [{ role: 'driver', module: 'dashboard', can_view: true, can_create: false, can_edit: false, can_delete: false, can_approve: false }],
    });
    const requetesFactures: string[] = [];
    page.on('request', (r) => { if (/\/rest\/v1\/(invoices|factures)/.test(r.url())) requetesFactures.push(r.url()); });
    await page.goto('/finance/factures/f1');
    await expect(page.getByRole('heading', { name: 'Accès non autorisé' })).toBeVisible();
    await expect(page.getByText('lecture de l\'un des modules : invoices')).toBeVisible();
    await expect(page).toHaveTitle(/Accès non autorisé/);
    expect(requetesFactures).toHaveLength(0);
    // Le menu ne montre pas l'entree refusee.
    await expect(page.getByRole('button', { name: 'Facturation', exact: true })).toHaveCount(0);
  });

  test('menu en trois niveaux (lot S1) ; Sites, Shifts et Infrastructures en Administration et avancé', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    const nav = page.getByRole('navigation', { name: 'Sections' });
    await expect(nav.getByRole('group', { name: 'Mon travail' }).getByRole('button', { name: 'Mon travail', exact: true })).toBeVisible();
    await expect(nav.getByRole('button', { name: /Suivi et contrôle/ })).toHaveAttribute('aria-expanded', 'false');
    await nav.getByRole('button', { name: /Administration et avancé/ }).click();
    const referentiels = nav.getByRole('group', { name: 'Référentiels' });
    for (const e of ['Sites', 'Shifts', 'Infrastructures et fermetures']) await expect(referentiels.getByRole('button', { name: e, exact: true })).toBeVisible();
    await referentiels.getByRole('button', { name: 'Shifts', exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/shifts$/);
  });
});
