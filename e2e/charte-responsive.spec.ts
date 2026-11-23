import { expect, test } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Charte T4 : ecrans principaux en 375, 768 et 1440 px (doc 21), captures
// dans test-results/charte-*.png ; aucune largeur ne doit provoquer de
// defilement horizontal de la page. Bouton principal sur le role action
// (contraste AA, plus de degrade orange 500).

const SITES = [
  { id: 's1', name: 'Mine Sangarédi', type: 'mine', organisation_id: null, address: null, city: 'Sangarédi', country: 'Guinée', latitude: null, longitude: null,
    contact_name: null, contact_phone: null, contact_email: null, capacity: null, is_active: true, responsable_id: null, notes: null },
  { id: 's2', name: 'Port de Kamsar', type: 'port', organisation_id: null, address: null, city: 'Kamsar', country: 'Guinée', latitude: null, longitude: null,
    contact_name: null, contact_phone: null, contact_email: null, capacity: null, is_active: false, responsable_id: null, notes: null },
];
const JEU = { profiles: PROFIL, sites: SITES, affectations_sites: [], journal_affectations_sites: [], vehicles: [], trips: [] };

const FORMATS = [
  { nom: 'telephone', largeur: 375, hauteur: 812 },
  { nom: 'tablette', largeur: 768, hauteur: 1024 },
  { nom: 'bureau', largeur: 1440, hauteur: 900 },
];

const ECRANS = [
  { nom: 'tableau-de-bord', adresse: '/', attendu: (p: import('@playwright/test').Page) => p.getByRole('heading', { name: 'Bonjour, Aminata' }) },
  { nom: 'liste-sites', adresse: '/#/sites', attendu: (p: import('@playwright/test').Page) => p.getByRole('heading', { name: 'Sites', level: 1 }) },
  { nom: 'fiche-site', adresse: '/#/sites/s1', attendu: (p: import('@playwright/test').Page) => p.getByRole('tab', { name: /Informations/ }) },
];

test.describe('Charte T4, responsive', () => {
  for (const f of FORMATS) {
    for (const e of ECRANS) {
      test(`${e.nom} en ${f.largeur} px`, async ({ page }) => {
        await page.setViewportSize({ width: f.largeur, height: f.hauteur });
        await simulerApi(page, JEU);
        await page.goto(e.adresse);
        await expect(e.attendu(page)).toBeVisible();
        const debord = await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth);
        expect(debord, 'defilement horizontal de la page').toBeLessThanOrEqual(1);
        await page.screenshot({ path: `test-results/charte-${e.nom}-${f.largeur}.png`, fullPage: true });
      });
    }
  }

  test('tokens appliques : fond de page et bouton principal AA', async ({ page }) => {
    await simulerApi(page, JEU);
    await page.goto('/#/sites/nouveau');
    const bouton = page.getByRole('button', { name: /Enregistrer|Créer/ }).last();
    await expect(bouton).toBeVisible();
    const fond = await bouton.evaluate((b) => getComputedStyle(b).backgroundColor);
    expect(fond).toBe('rgb(173, 66, 18)');
    const corps = await page.evaluate(() => getComputedStyle(document.body).backgroundColor);
    expect(corps).toBe('rgb(246, 243, 240)');
  });
});
