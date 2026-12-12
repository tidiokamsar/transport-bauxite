import { expect, test } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Catalogue des fiches (D-104, catalogue de reference D-144) : les familles
// se lisent depuis la vue active, avec leur etat d'integration reel et leurs
// rattachements. Depuis D-139, le catalogue est un onglet des Parametres
// (administrateur) ; l'ancienne adresse #/catalogue-fiches y renvoie.

const base = { profils: [], pieces: [], champs: [], regles_validation: [], niveau: null, domaine: null, note: null, remplace_par: null };
const FICHES = [
  { ...base, code: 'FR', version: 3, nom: 'Rotations camion', objectif: 'Consigner chaque rotation.', module_proprietaire: 'trips',
    modules_consommateurs: ['trips', 'dispatch', 'planning', 'invoices', 'contracts'], profils: ['agent terrain'], pieces: ['fiche signee'],
    champs: [{ champ: 'voyage', obligatoire: true, regle: 'voyage livre' }], regles_validation: ['ticket unique'], niveau: 'T', etat_integration: 'operationnel' },
  { ...base, code: 'FP', version: 3, nom: 'Pointage des engins', objectif: 'Pointer les heures.', module_proprietaire: 'maintenance',
    modules_consommateurs: ['maintenance', 'contracts'], etat_integration: 'operationnel' },
  { ...base, code: 'FER', version: 1, nom: 'Evenement de rotation', objectif: 'Consigner un evenement de rotation.', module_proprietaire: 'trips',
    modules_consommateurs: ['planning', 'trips'], etat_integration: 'configuration_seule' },
];

test.describe('Catalogue des fiches', () => {
  test('configure un brouillon et vérifie son aperçu mobile', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.goto('/#/catalogue-fiches');
    await page.getByRole('button', { name: 'Configurer une fiche' }).click();
    await page.getByLabel('Nom de la fiche').fill('Inspection terrain');
    await page.getByRole('button', { name: 'Ajouter une question' }).click();
    const question = page.getByRole('group', { name: 'Question 1', exact: true });
    await question.getByLabel('Libellé').fill('Compteur');
    await question.getByRole('combobox').selectOption('entier');
    await page.getByRole('combobox', { name: /^Format/ }).selectOption('mobile');
    await page.getByRole('button', { name: 'Vérifier le brouillon' }).click();
    await expect(page.getByText('Brouillon valide pour l’aperçu.')).toBeVisible();
    await expect(page.getByRole('spinbutton', { name: 'Compteur' })).toBeVisible();
  });

  test('enregistre, rouvre et publie une définition', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    let brouillon: Record<string, unknown> | null = null;
    await page.route('**/rest/v1/definitions_fiches?*', async (route) => {
      await route.fulfill({ json: brouillon ? [brouillon] : [] });
    });
    await page.route('**/rest/v1/rpc/enregistrer_definition_fiche', async (route) => {
      const args = route.request().postDataJSON();
      const revision = '00000000-0000-4000-8336-000000000010';
      if (args.p_publier) expect(args.p_revision).toBe(revision);
      const ligne = { code: args.p_code, version: args.p_publier ? 1 : 0, revision, nom: args.p_nom, champs: args.p_champs };
      brouillon = args.p_publier ? null : ligne;
      await route.fulfill({ json: ligne });
    });
    await page.goto('/#/catalogue-fiches');
    await page.getByRole('button', { name: 'Configurer une fiche' }).click();
    await page.getByLabel('Code de la fiche').fill('INSPECTION');
    await page.getByLabel('Nom de la fiche').fill('Inspection terrain');
    await page.getByRole('button', { name: 'Ajouter une question' }).click();
    await page.getByRole('group', { name: 'Question 1' }).getByLabel('Libellé').fill('Compteur');
    await page.getByRole('button', { name: 'Enregistrer le brouillon' }).click();
    await expect(page.getByText('Brouillon enregistré.')).toBeVisible();
    await page.reload();
    await page.getByRole('button', { name: 'Configurer une fiche' }).click();
    await page.getByLabel('Code de la fiche').fill('INSPECTION');
    await page.getByRole('button', { name: 'Rouvrir par code' }).click();
    await expect(page.getByLabel('Nom de la fiche')).toHaveValue('Inspection terrain');
    await page.getByRole('button', { name: 'Publier la version enregistrée' }).click();
    await expect(page.getByText('Version 1 publiée dans le constructeur.')).toBeVisible();
    await page.getByRole('combobox', { name: /^Version affichée/ }).selectOption('1');
    await expect(page.getByRole('textbox', { name: 'Compteur' })).toBeVisible();
  });
  test('les familles se lisent avec leur etat d\'integration reel', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, v_fiches_catalogue_actives: FICHES, fiches_catalogue: [], v_documents_modeles_courants: [] });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/catalogue-fiches');
    // Lot T4 restes : page propre de l'Administration.
    await expect(page).toHaveURL(/\/admin\/catalogue-fiches$/);
    await expect(page.getByRole('heading', { name: 'Catalogue des fiches' })).toBeVisible({ timeout: 30_000 });
    await expect(page.getByRole('heading', { name: 'FR · Rotations camion (v3)' })).toBeVisible();
    await expect(page.getByText('Opérationnelle').first()).toBeVisible();
    await page.getByRole('navigation', { name: 'Familles de fiches' }).getByRole('button', { name: /FER/ }).click();
    await expect(page.getByRole('heading', { name: /FER · Evenement de rotation/ })).toBeVisible();
    await expect(page.getByText('Configuration seule').first()).toBeVisible();
    await expect(page.getByText('planning, trips')).toBeVisible();
    await page.getByRole('textbox', { name: /Rechercher une fiche/ }).fill('Rotations camion');
    const familles = page.getByRole('navigation', { name: 'Familles de fiches' });
    await expect(familles.getByRole('button', { name: /FER/ })).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'FR · Rotations camion (v3)' })).toBeVisible();
    await page.getByRole('textbox', { name: /Rechercher une fiche/ }).fill('zz-introuvable');
    await expect(page.getByText('Aucune fiche ne correspond aux filtres.')).toBeVisible();
  });
});
