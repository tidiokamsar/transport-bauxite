import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { expect, test, type Page } from '@playwright/test';
import { ADMIN, SITE_MINE, repondre, simulerApi, type Jeu } from './api-simulee';

// Navigation par niveaux et accueil par role (lot S1, D-260 proposee), API
// simulee. Les droits de chaque compte sont ceux de la matrice role x module
// extraite de la base rejouee (docs/simplification/donnees/matrice-roles.json) :
// le menu, l'espace d'arrivee de Mon travail, la cloche, la recherche et le
// masquage des ecrans editeur sont verifies tels que l'utilisateur les voit.

interface Droit { role: string; module: string }
const MATRICE = JSON.parse(readFileSync(join(process.cwd(), 'docs', 'simplification', 'donnees', 'matrice-roles.json'), 'utf-8')) as { droits: Droit[] };

const jour = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};
const SHIFT = '00000000-0000-4000-a000-0000000000d1';

const jeu = (role: string, extra: Jeu = {}): Jeu => ({
  profiles: [{ id: ADMIN, role, full_name: 'Compte Test', status: 'active', site_id: null }],
  role_permissions: MATRICE.droits.filter((d) => d.role === role),
  notifications: [],
  sites: [{ id: SITE_MINE, name: 'Mine (test)', type: 'mine' }],
  work_shifts: [{ id: SHIFT, name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  vehicles: [{ id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active', site_id: SITE_MINE }],
  v_vehicules: [{ id: 'v1', registration: 'RC-1001', brand_model: 'Camion de test', vehicle_type: 'tipper', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE }],
  trips: [{ id: 't1', reference: 'VYG-T-001', planned_date: jour(), etat: 'PLANNED', status: 'planned', departure_site_id: SITE_MINE, arrival_site_id: SITE_MINE,
    vehicle_id: null, driver_id: null, loader_vehicle_id: null, shift_id: SHIFT }],
  ...extra,
});

const ouvrir = async (page: Page, role: string, extra: Jeu = {}, adresse = '/') => {
  await simulerApi(page, jeu(role, extra));
  await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, []));
  await page.setViewportSize({ width: 1440, height: 900 });
  await page.goto(adresse);
  await expect(page.getByRole('heading', { name: adresse === '/' ? 'Mon travail' : /./, level: 1 }).first()).toBeVisible({ timeout: 60_000 });
};

const menu = (page: Page) => page.getByRole('navigation', { name: 'Sections' });

test.describe('Navigation par niveaux (S1)', () => {
  test('niveau 1 du responsable d\'exploitation en tete, niveaux 2 et 3 replies, Tous les modules', async ({ page }) => {
    await ouvrir(page, 'operations_manager');
    const nav = menu(page);
    const niveau1 = nav.getByRole('group', { name: 'Mon travail' });
    // Lot S3 (D-262 proposee) : « Saisies rapides » remplace « Véhicules et engins » (niveau 2, et tuile « Véhicules disponibles »).
    for (const e of ['Mon travail', 'Saisies rapides', 'Planification', 'Mon poste', 'Dispatch', 'Voyages & Rotations', 'Pesée CBG', 'Événements terrain', 'Mes validations']) {
      await expect(niveau1.getByRole('button', { name: e, exact: true })).toBeVisible();
    }
    await expect(niveau1.getByRole('listitem')).toHaveCount(9);
    const suivi = nav.getByRole('button', { name: /Suivi et contrôle/ });
    const admin = nav.getByRole('button', { name: /Administration et avancé/ });
    await expect(suivi).toHaveAttribute('aria-expanded', 'false');
    await expect(admin).toHaveAttribute('aria-expanded', 'false');
    await expect(nav.getByRole('button', { name: 'Kilométrage', exact: true })).toHaveCount(0);

    // Niveau 3 : deplier, ouvrir un referentiel ; le niveau reste ouvert sur l'ecran.
    await admin.click();
    await nav.getByRole('button', { name: 'Shifts', exact: true }).click();
    await expect(page).toHaveURL(/\/admin\/shifts$/);
    await page.reload();
    await expect(menu(page).getByRole('button', { name: /Administration et avancé/ })).toHaveAttribute('aria-expanded', 'true');
    await expect(menu(page).getByRole('button', { name: 'Shifts', exact: true })).toHaveAttribute('aria-current', 'page');

    // Tous les modules : liste complete et filtre.
    await menu(page).getByRole('button', { name: 'Tous les modules' }).click();
    await expect(page).toHaveURL(/\/tous-les-modules$/);
    await expect(page.getByRole('heading', { name: 'Tous les modules', level: 1 })).toBeVisible();
    await page.getByRole('searchbox').fill('carte');
    await expect(page.getByRole('link', { name: /Carte des événements/ })).toBeVisible();
    await page.getByRole('searchbox').fill('facturation');
    await expect(page.getByRole('status').filter({ hasText: /écran\(s\) pour/ })).toBeVisible();
    await expect(page.getByText('Aucun écran ne correspond')).toBeVisible();
  });

  test('comptable : espace Finance a l\'arrivee, activites facturables et rapprochements en un clic', async ({ page }) => {
    await ouvrir(page, 'accountant', { reconciliations: [{ id: 'r1', statut: 'ouverte' }] });
    await expect(page.getByRole('heading', { name: 'Espace Finance' })).toBeVisible();
    const taches = page.getByRole('list', { name: 'Tâches de l\'espace Finance' });
    await expect(taches.getByRole('link', { name: /Activités facturables/ })).toHaveAttribute('href', '/finance/rapprochements');
    await expect(taches.getByRole('link', { name: /Rapprochement des tickets/ })).toHaveAttribute('href', '/operations/pesee/rapprochement');
    await expect(taches.getByRole('link', { name: /Contrôles et clôtures/ })).toHaveAttribute('href', '/operations/controles');
    for (const s of ['À faire maintenant (0)', 'En cours', 'Terminé aujourd\'hui', 'À surveiller']) {
      await expect(page.getByRole('heading', { name: s, exact: true })).toBeVisible();
    }
    // Le menu du comptable commence par ses ecrans quotidiens.
    await expect(menu(page).getByRole('group', { name: 'Mon travail' }).getByRole('button', { name: 'Réconciliation mensuelle' })).toBeVisible();
    await expect(page.getByText('Profil : Comptable.')).toBeVisible();
  });

  test('espace d\'arrivee selon le role : parc, maintenance, chef de poste', async ({ page }) => {
    await ouvrir(page, 'fleet_manager');
    await expect(page.getByRole('heading', { name: 'Espace Parc' })).toBeVisible();
    await expect(page.getByRole('link', { name: /Véhicules disponibles/ }).first()).toHaveAttribute('href', /\/flotte\/engins\?f\.statut=disponible/);

    await ouvrir(page, 'maintenance_chief');
    await expect(page.getByRole('heading', { name: 'Espace Maintenance' })).toBeVisible();

    await ouvrir(page, 'operations_manager');
    await expect(page.getByRole('heading', { name: 'Espace Chef de poste' })).toBeVisible();
  });

  test('affecter un camion : le Dispatch du jour s\'ouvre sur le premier voyage a affecter', async ({ page }) => {
    await ouvrir(page, 'operations_manager');
    const tuile = page.getByRole('link', { name: /Affecter un camion/ });
    await expect(tuile).toHaveAttribute('href', /\/operations\/dispatch\?.*voyage=t1/);
    await tuile.click();
    await expect(page).toHaveURL(/\/operations\/dispatch\?.*voyage=t1/);
    await expect(page.locator('tr[data-voyage-cible="oui"]')).toContainText('VYG-T-001');
  });

  test('cloche : absente pour un role sans ecran d\'alertes, presente sinon', async ({ page }) => {
    await ouvrir(page, 'driver');
    await expect(page.getByRole('button', { name: /^(\d+ alertes actives|Alertes)$/ })).toHaveCount(0);
    await expect(page.getByRole('button', { name: /validations en attente|Validations en attente/ })).toBeVisible();

    await ouvrir(page, 'director');
    await page.getByRole('button', { name: /^(\d+ alertes actives|Alertes)$/ }).click();
    await expect(page).toHaveURL(/\/pilotage\/controle/);
    await expect(page.getByRole('heading', { name: 'Accès non autorisé' })).toHaveCount(0);
  });

  test('recherche : l\'objet trouve s\'ouvre sur sa fiche ; un ecran se trouve par son nom', async ({ page }) => {
    await ouvrir(page, 'operations_manager');
    await page.keyboard.press('Control+k');
    const dialogue = page.getByRole('dialog', { name: 'Recherche globale' });
    await dialogue.getByLabel('Rechercher').fill('RC-1001');
    await expect(dialogue.getByRole('button', { name: /RC-1001/ }).first()).toBeVisible();
    await dialogue.getByLabel('Rechercher').press('Enter');
    await expect(page).toHaveURL(/\/flotte\/engins\/v1$/);

    await page.keyboard.press('Control+k');
    await dialogue.getByLabel('Rechercher').fill('kilometrage');
    await dialogue.getByRole('button', { name: /Kilométrage/ }).click();
    await expect(page).toHaveURL(/\/operations\/kilometrage$/);
  });

  test('administrateur d\'un client : ecrans editeur masques ; compte editeur : visibles', async ({ page }) => {
    await ouvrir(page, 'admin');
    await menu(page).getByRole('button', { name: /Administration et avancé/ }).click();
    await expect(menu(page).getByRole('button', { name: 'Paramètres', exact: true })).toBeVisible();
    await expect(menu(page).getByText('Publisher Center')).toHaveCount(0);
    await expect(menu(page).getByRole('button', { name: 'Licences', exact: true })).toHaveCount(0);
    await menu(page).getByRole('button', { name: 'Tous les modules' }).click();
    await expect(page.getByRole('heading', { name: 'Publisher Center' })).toHaveCount(0);

    await simulerApi(page, jeu('admin'));
    await page.route('**/rest/v1/rpc/est_editeur', (route) => repondre(route, true));
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible({ timeout: 60_000 });
    await menu(page).getByRole('button', { name: /Administration et avancé/ }).click();
    await expect(menu(page).getByRole('button', { name: 'Licences', exact: true })).toBeVisible();
  });

  test('telephone : tiroir court, niveau 1 seul a l\'ouverture', async ({ page }) => {
    await simulerApi(page, jeu('logistician'));
    await page.setViewportSize({ width: 375, height: 812 });
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible({ timeout: 60_000 });
    await expect(page.getByRole('heading', { name: 'Espace Carburant' })).toBeVisible();
    await page.getByRole('button', { name: 'Ouvrir le menu' }).click();
    const niveau1 = menu(page).getByRole('group', { name: 'Mon travail' });
    await expect(niveau1.getByRole('button', { name: 'Carburant sur le terrain' })).toBeVisible();
    await expect(niveau1.getByRole('listitem')).toHaveCount(9);
    await expect(menu(page).getByRole('button', { name: /Suivi et contrôle/ })).toHaveAttribute('aria-expanded', 'false');
  });
});
