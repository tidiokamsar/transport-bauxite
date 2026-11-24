import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Etiquettes QR et scan (D-219, lot mobile M6) avec l'API simulee :
// impression d'une etiquette depuis la fiche et en planche, saisie manuelle
// d'un code (repli sans BarcodeDetector) qui ouvre la fiche, code inconnu
// qui donne un message. La simulation ne filtre pas les requetes : la
// verification ligne a ligne du code est donc exercee.

const base = {
  brand: 'Michelin', model: 'X Works', dimension: '315/80 R22.5', purchase_price: null, retread_count: 0, max_retreads: null, cout_total: null,
  sans_numero_serie: false, fournisseur_id: null, purchase_date: null, installation_date: null, last_inspection_date: null,
  notes: null, application: null, construction: null, profondeur_initiale_mm: null, garantie_mois: null, garantie_km: null, configuration_id: null,
  vehicle_id: null, position: null, site_id: null, nb_montages: 0, km_parcourus: null, km_incomplet: false, cout_km: null, derniere_profondeur_mm: null, profondeur_mesuree_le: null,
};
const pneus = [
  { ...base, id: 'p1', tire_number: 'PN-000001', code_sigtb: 'PN-000001', numero_serie: 'MX-77', status: 'stored' },
  { ...base, id: 'p2', tire_number: 'PN-000002', code_sigtb: 'PN-000002', numero_serie: null, status: 'stored' },
  { ...base, id: 'p3', tire_number: 'PN-000003', code_sigtb: 'PN-000003', numero_serie: null, status: 'retired' },
];
const jeu = {
  profiles: PROFIL,
  tires: pneus, v_pneus: pneus,
  pneus_operations: [], pneus_propositions_immobilisation: [], pneus_interventions: [], v_pneus_positions_engins: [], alerts: [],
  vehicles: [], sites: [],
  stock_items: [{ id: 'a1', item_code: 'FLT-001', name: 'Filtre à huile', unit_of_measure: 'piece', unit_price: 15000, minimum_threshold: 5, active: true, category_id: null, suivi: 'aucun' }],
  warehouses: [], v_stock_disponibilite: [], stock_movements: [],
};

// Navigateur sans API BarcodeDetector (cas de Safari sur iPhone et de Firefox) : repli manuel.
const sansDetecteur = (page: Page) => page.addInitScript(() => { delete (window as unknown as { BarcodeDetector?: unknown }).BarcodeDetector; });

const ouvrirScanner = async (page: Page) => {
  await page.getByRole('button', { name: 'Scanner', exact: true }).click();
  const d = page.getByRole('dialog', { name: 'Scanner un code' });
  await expect(d.getByText('ne sait pas lire les codes par la caméra')).toBeVisible();
  return d;
};

test.describe('Etiquettes QR et scan (D-219)', () => {
  test('pneus : etiquette unitaire et planche, saisie manuelle et code inconnu', async ({ page }) => {
    await simulerApi(page, jeu);
    await sansDetecteur(page);
    await page.setViewportSize({ width: 1600, height: 1200 });

    // Etiquette unitaire depuis la fiche du pneu.
    await page.goto('/flotte/pneus/p1');
    const lien = page.getByRole('link', { name: 'Imprimer l\'étiquette QR' });
    await expect(lien).toHaveAttribute('href', '/flotte/pneus/etiquettes/imprimer?pneu=p1');
    await lien.click();
    await expect(page.getByRole('heading', { name: 'Étiquette QR du pneu' })).toBeVisible();
    const apercu = page.getByRole('region', { name: 'Aperçu des étiquettes' });
    await expect(apercu.locator('[data-etiquette]')).toHaveCount(1);
    await expect(apercu.getByRole('img', { name: /\/flotte\/pneus\/p1$/ })).toBeVisible();
    await expect(apercu.getByText('N° série MX-77')).toBeVisible();
    await expect(page.getByRole('button', { name: /Imprimer l’étiquette/ })).toBeEnabled();

    // Planche : pneus du parc seulement (le reforme est exclu), selection modifiable.
    await page.goto('/flotte/pneus/etiquettes/imprimer');
    await expect(page.getByRole('heading', { name: 'Étiquettes QR des pneus' })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Aperçu des étiquettes' }).locator('[data-etiquette]')).toHaveCount(2);
    await page.getByRole('button', { name: 'Tout décocher' }).click();
    await expect(page.getByRole('button', { name: /Imprimer/ })).toBeDisabled();
    await page.getByRole('checkbox', { name: /PN-000002/ }).check();
    await expect(page.getByRole('region', { name: 'Aperçu des étiquettes' }).locator('[data-etiquette="PN-000002"]')).toBeVisible();

    // Scan sans camera : saisie manuelle d'un code inconnu, puis d'un numero de serie.
    await page.goto('/flotte/pneus?espace=registre');
    let d = await ouvrirScanner(page);
    await d.getByLabel('Code saisi à la main').fill('PN-999999');
    await d.getByRole('button', { name: 'Ouvrir la fiche' }).click();
    await expect(d.getByRole('alert')).toContainText('Aucun pneu avec ce code');
    await expect(page).toHaveURL(/\/flotte\/pneus\?espace=registre$/);

    await d.getByLabel('Code saisi à la main').fill('pn-000001');
    await d.getByRole('button', { name: 'Ouvrir la fiche' }).click();
    await expect(page).toHaveURL(/\/flotte\/pneus\/p1$/);
    await expect(page.getByRole('dialog', { name: 'Scanner un code' })).toHaveCount(0);

    // Adresse d'une etiquette etrangere : jamais suivie.
    await page.goto('/flotte/pneus?espace=registre');
    d = await ouvrirScanner(page);
    await d.getByLabel('Code saisi à la main').fill('https://exemple.invalid/payer');
    await d.getByRole('button', { name: 'Ouvrir la fiche' }).click();
    await expect(d.getByRole('alert')).toContainText('n’est pas une étiquette SIGTB');
  });

  test('stock : etiquette d’article, saisie manuelle et code inconnu', async ({ page }) => {
    await simulerApi(page, jeu);
    await sansDetecteur(page);
    await page.setViewportSize({ width: 1600, height: 1200 });

    await page.goto('/achats/stocks/article-a1');
    await expect(page.getByRole('article', { name: 'Fiche FLT-001' })).toBeVisible();
    await page.getByRole('link', { name: 'Imprimer l\'étiquette QR' }).click();
    await expect(page.getByRole('heading', { name: 'Étiquette QR de l’article' })).toBeVisible();
    const apercu = page.getByRole('region', { name: 'Aperçu des étiquettes' });
    await expect(apercu.locator('[data-etiquette="FLT-001"]')).toBeVisible();
    await expect(apercu.getByRole('img', { name: /\/achats\/stocks\/article-a1$/ })).toBeVisible();

    await page.goto('/achats/stocks');
    await expect(page.getByRole('link', { name: 'Étiquettes QR' })).toHaveAttribute('href', '/achats/stocks/etiquettes/imprimer');
    const d = await ouvrirScanner(page);
    await d.getByLabel('Code saisi à la main').fill('XYZ-404');
    await d.getByRole('button', { name: 'Ouvrir la fiche' }).click();
    await expect(d.getByRole('alert')).toContainText('Aucun article avec ce code');

    await d.getByLabel('Code saisi à la main').fill('flt-001');
    await d.getByRole('button', { name: 'Ouvrir la fiche' }).click();
    await expect(page).toHaveURL(/\/achats\/stocks\/article-a1$/);
    await expect(page.getByRole('article', { name: 'Fiche FLT-001' })).toBeVisible();
  });
});
