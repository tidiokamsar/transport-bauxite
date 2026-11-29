import { expect, test, type Page } from '@playwright/test';
import { ADMIN, simulerApi, type Jeu } from './api-simulee';

// Espaces par metier de « Mon travail » (D-230, lot M5) avec l'API simulee, en
// largeur de telephone (390 x 844) : espaces proposes selon les droits du
// compte, tuiles et compteurs (comptes exacts de la passerelle), compteur
// indisponible affiche « - », espace par defaut memorise, ouverture de
// l'ecran existant.

const CHEF = [{ id: ADMIN, role: 'operations_manager', full_name: 'Mamadou Test', status: 'active', site_id: null }];

const droit = (module: string, ecriture: boolean, approbation = false) => ({
  role: 'operations_manager', module, can_view: true, can_create: ecriture, can_edit: ecriture, can_delete: false, can_approve: approbation,
});

const jeu = (extra: Jeu = {}): Jeu => ({
  profiles: CHEF,
  role_permissions: [droit('dashboard', false), droit('trips', true, true), droit('fuel', true)],
  notifications: [],
  postes: [{ id: 'p1' }],
  trips: [{ id: 't1' }, { id: 't2' }, { id: 't3' }],
  fiches_terrain: [{ id: 'f1' }, { id: 'f2' }],
  ...extra,
});

const ouvrir = async (page: Page, adresse = '/mon-travail') => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto(adresse);
};

test.describe('Espaces par metier (D-230)', () => {
  test('espaces proposes selon les droits, tuiles et compteurs reels', async ({ page }) => {
    await simulerApi(page, jeu());
    await ouvrir(page);
    const choix = page.getByRole('navigation', { name: 'Choisir un espace' });
    await expect(choix.getByRole('button', { name: 'Production' })).toBeVisible();
    await expect(choix.getByRole('button', { name: 'Chef de poste' })).toBeVisible();
    await expect(choix.getByRole('button', { name: 'Carburant' })).toBeVisible();
    await expect(choix.getByRole('button', { name: 'Magasin' })).toHaveCount(0);
    await expect(choix.getByRole('button', { name: 'Maintenance' })).toHaveCount(0);

    // Lot S1 (D-258 proposee) : arrivee sur l'espace du role (Chef de poste
    // pour le responsable d'exploitation), puis choix de l'espace Production.
    await expect(page.getByRole('heading', { name: 'Espace Chef de poste' })).toBeVisible();
    await choix.getByRole('button', { name: 'Production' }).click();
    await expect(page.getByRole('heading', { name: 'Espace Production' })).toBeVisible();
    const taches = page.getByRole('list', { name: 'Tâches de l\'espace Production' });
    await expect(taches.getByRole('link', { name: /Poste du jour/ })).toContainText('1');
    await expect(taches.getByRole('link', { name: /Rotations en cours/ })).toContainText('3');
    await expect(taches.getByRole('link', { name: /Saisir une fiche FR/ })).toContainText('2');
    // Sans droit de lecture des engins : pas de tuile FP.
    await expect(taches.getByRole('link', { name: /Saisir une fiche FP/ })).toHaveCount(0);

    // Gros boutons : tuiles d'au moins 48 px de haut, une colonne a 390 px.
    const boite = await taches.getByRole('link', { name: /Rotations en cours/ }).boundingBox();
    expect(boite?.height ?? 0).toBeGreaterThanOrEqual(48);
    expect(boite?.width ?? 0).toBeGreaterThan(300);
  });

  test('compteur indisponible : « - » avec le motif, jamais un nombre', async ({ page }) => {
    await simulerApi(page, jeu());
    await page.route('**/rest/v1/v_etapes_voyage_a_confirmer**', (route) =>
      route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ message: 'vue absente' }) }));
    await ouvrir(page);
    const tuile = page.locator('[data-tuile="etapes"]');
    await expect(tuile.getByLabel(/Compteur indisponible/)).toHaveText('-');
  });

  test('changer d\'espace, espace par defaut memorise sur le poste', async ({ page }) => {
    await simulerApi(page, jeu());
    await ouvrir(page);
    await page.getByRole('navigation', { name: 'Choisir un espace' }).getByRole('button', { name: 'Carburant' }).click();
    await expect(page.getByRole('heading', { name: 'Espace Carburant' })).toBeVisible();
    await expect(page).toHaveURL(/espace=carburant/);
    await expect(page.getByRole('link', { name: /Distribution \(FC\)/ })).toContainText('2');
    await page.getByRole('button', { name: 'Espace par défaut' }).click();
    await expect(page.getByRole('status').filter({ hasText: 'espace par défaut' })).toBeVisible();

    await ouvrir(page);
    await expect(page.getByRole('heading', { name: 'Espace Carburant' })).toBeVisible();
  });

  test('chef de poste : validations, lien du tableau de bord metier, ouverture d\'un ecran', async ({ page }) => {
    await simulerApi(page, jeu());
    await ouvrir(page, '/mon-travail?espace=chef-poste');
    await expect(page.getByRole('heading', { name: 'Espace Chef de poste' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Tableau de bord Chef de poste' })).toHaveAttribute('href', /tableau-de-bord\?vue=supervision/);
    // Tuile « Mon poste » (D-240) : ecran telephone du chef de poste.
    await page.getByRole('link', { name: /Mon poste/ }).click();
    await expect(page).toHaveURL(/\/operations\/mon-poste/);
  });

  test('compte sans droit metier : aucun espace, Mon travail reste disponible', async ({ page }) => {
    await simulerApi(page, jeu({ role_permissions: [droit('dashboard', false)] }));
    await ouvrir(page);
    await expect(page.getByRole('heading', { name: 'Mon travail' })).toBeVisible();
    await expect(page.getByRole('navigation', { name: 'Choisir un espace' })).toHaveCount(0);
    await expect(page.getByRole('heading', { name: /^Espace / })).toHaveCount(0);
  });
});
