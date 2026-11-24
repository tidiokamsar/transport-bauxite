import { expect, test } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Dessin d'une zone sur la carte du georeperage (D-206) : trois clics posent
// trois sommets, recopies dans le champ des sommets.
test('georeperage : dessiner une zone au clic sur la carte', async ({ page }) => {
  await simulerApi(page, { profiles: PROFIL, sites: [], v_evenements_geographiques: [], v_presences_zones: [], v_zones_site: [] });
  await page.route('**/tile.openstreetmap.org/**', (route) => route.abort());
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Paramètres', exact: true }).waitFor();
  await page.getByRole('button', { name: 'Géorepérage', exact: true }).click();
  await page.getByRole('button', { name: 'Zone ou voie' }).click();
  // Nouvelle zone : le mode dessin est actif d'emblee (barre au-dessus de la carte).
  await expect(page.getByRole('button', { name: 'Terminer le dessin' })).toBeVisible();
  const carte = page.locator('.leaflet-container').first();
  await carte.scrollIntoViewIfNeeded();
  const b = (await carte.boundingBox())!;
  for (const [x, y] of [[0.4, 0.4], [0.6, 0.4], [0.5, 0.6]]) await page.mouse.click(b.x + b.width * x, b.y + b.height * y);
  const champ = page.getByRole('form', { name: 'Saisie de zone' }).getByLabel(/Sommets du polygone/);
  await expect(champ).not.toHaveValue('');
  const lignes = (await champ.inputValue()).trim().split('\n');
  expect(lignes.length).toBeGreaterThanOrEqual(3);
  await expect(page.getByText(/3 point\(s\) posé\(s\)/)).toBeVisible();
});

// Un clic a l'interieur d'une zone existante pose un point (zones non interactives pendant le dessin).
test('georeperage : dessiner par-dessus une zone existante', async ({ page }) => {
  await simulerApi(page, { profiles: PROFIL, sites: [], v_evenements_geographiques: [], v_presences_zones: [],
    v_zones_site: [{ id: 'z1', site_id: null, site_nom: null, type: 'zone_attente', categorie: 'zone', code: 'ZA-1', libelle: 'Attente',
      statut: 'en_service', actif: true, en_vigueur: true, couleur: null, alerte_entree: false, alerte_sortie: false, valide_du: null, valide_au: null,
      capacite: null, unite_capacite: null, description: null, surface_m2: 1, longueur_m: null, presence_max_minutes: null, geofence_zone_id: null,
      modifie_le: null, geometrie: { type: 'Polygon', coordinates: [[[-13.6, 11.9], [-13.5, 11.9], [-13.5, 12.0], [-13.6, 12.0], [-13.6, 11.9]]] } }] });
  await page.route('**/tile.openstreetmap.org/**', (route) => route.abort());
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Paramètres', exact: true }).waitFor();
  await page.getByRole('button', { name: 'Géorepérage', exact: true }).click();
  await page.getByRole('button', { name: 'Zone ou voie' }).click();
  const carte = page.locator('.leaflet-container').first();
  const b = (await carte.boundingBox())!;
  await page.mouse.click(b.x + b.width * 0.5, b.y + b.height * 0.5);
  await expect(page.getByText(/1 point\(s\) posé\(s\)/)).toBeVisible();
});
