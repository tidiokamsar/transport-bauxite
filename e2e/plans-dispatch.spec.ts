import { deflateSync } from 'node:zlib';
import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Plans de site valides en surimpression de la carte du Dispatch (D-209
// proposee) avec l'API simulee. L'image est un PNG gris uni genere ici
// (aucun document tiers) ; coordonnees et noms sont synthetiques.

const crc = (b: Buffer) => {
  let c = ~0;
  for (const o of b) { c ^= o; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1)); }
  return (~c >>> 0);
};
const bloc = (type: string, donnees: Buffer) => {
  const t = Buffer.concat([Buffer.from(type, 'ascii'), donnees]);
  const l = Buffer.alloc(4); l.writeUInt32BE(donnees.length);
  const c = Buffer.alloc(4); c.writeUInt32BE(crc(t));
  return Buffer.concat([l, t, c]);
};
const pngSynthetique = (largeur: number, hauteur: number) => {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(largeur, 0); ihdr.writeUInt32BE(hauteur, 4); ihdr[8] = 8; ihdr[9] = 0;
  const lignes = Buffer.alloc((largeur + 1) * hauteur, 0x99);
  for (let y = 0; y < hauteur; y++) lignes[y * (largeur + 1)] = 0;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), bloc('IHDR', ihdr), bloc('IDAT', deflateSync(lignes)), bloc('IEND', Buffer.alloc(0))]);
};

const SHIFT = '00000000-0000-4000-a000-0000000000d1';
const plan = (id: string, extra: Record<string, unknown> = {}) => ({
  id, site_id: SITE_MINE, site_nom: 'Mine test', nom: `Plan ${id}`, source_document: 'Document de test', date_document: '2026-01-15', statut: 'valide',
  chemin: `plan_site/${id}/img.png`, largeur_px: 200, hauteur_px: 100,
  transformation: { a: 0.00002, b: 0, c: 11.05, d: 0, e: -0.00002, f: -13.9 },
  opacite_defaut: 0.6, erreur_max_m: 1.5, cale_le: '2026-02-01T10:00:00Z', retire_le: null, ...extra,
});

const JEU = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine test', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt', type: 'depot' }],
  work_shifts: [{ id: SHIFT, name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  v_plans_site: [
    plan('valide'),
    plan('brouillon', { statut: 'brouillon' }),
    plan('retire', { statut: 'retire', retire_le: '2026-03-01T00:00:00Z' }),
    plan('autre-site', { site_id: SITE_DEPOT }),
  ],
  v_zones_site: [{
    id: 'z1', site_id: SITE_MINE, code: 'CH-T', libelle: 'Chargement test', type: 'point_chargement', categorie: 'zone', statut: 'en_service', en_vigueur: true,
    couleur: null, geometrie: { type: 'Polygon', coordinates: [[[-13.9, 11.05], [-13.898, 11.05], [-13.898, 11.049], [-13.9, 11.05]]] },
    alerte_entree: false, alerte_sortie: false, modifie_le: null,
  }],
};

const ouvrirSupervision = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1300 });
  await page.goto('/operations/dispatch/supervision');
  await expect(page.getByRole('heading', { name: 'Supervision des voyages en cours' })).toBeVisible();
};

test.describe('Plans de site sur la carte du Dispatch', () => {
  test('superposition, interrupteur, opacite, legende et memorisation', async ({ page }) => {
    await simulerApi(page, JEU);
    await page.route('**/storage/v1/object/**', (route) => route.fulfill({ status: 200, contentType: 'image/png', body: pngSynthetique(200, 100) }));
    await ouvrirSupervision(page);

    // Sans position recente, la carte s'affiche pour le plan valide du site.
    const cadre = page.getByRole('region', { name: 'Plans de site' });
    await expect(cadre).toBeVisible();
    await expect(cadre.getByRole('button', { name: /Plans de site \(1\)/ })).toBeVisible();
    await cadre.getByRole('button', { name: /Plans de site/ }).click();
    // Brouillon, retire et plan d'un autre site ne sont pas proposes.
    await expect(cadre.getByRole('checkbox', { name: /Afficher le plan/ })).toHaveCount(1);
    const inter = cadre.getByRole('checkbox', { name: 'Afficher le plan Plan valide' });
    await expect(inter).not.toBeChecked();
    await expect(page.locator('img.sigtb-plan-site')).toHaveCount(0);

    // Afficher : image posee, legende et avertissement.
    await inter.check();
    const image = page.locator('img.sigtb-plan-site');
    await expect(image).toHaveCount(1);
    await expect(image).toHaveCSS('opacity', '0.6');
    const legende = cadre.getByLabel('Légende des plans');
    await expect(legende).toContainText('Document de test');
    await expect(legende).toContainText('calé le');
    await expect(legende).toContainText('erreur de calage max 1,5 m');
    await expect(legende).toContainText('Image recalée : position indicative');

    // Opacite.
    await cadre.getByLabel('Opacité du plan Plan valide').fill('0.3');
    await expect(image).toHaveCSS('opacity', '0.3');

    // Zones et pistes validees en option.
    await expect(page.locator('path.leaflet-interactive')).toHaveCount(0);
    await cadre.getByRole('checkbox', { name: 'Afficher les zones et pistes validées' }).check();
    await expect(page.locator('path.leaflet-interactive')).toHaveCount(1);

    // Memorise par utilisateur : relu apres rechargement.
    await page.reload();
    await expect(page.getByRole('heading', { name: 'Supervision des voyages en cours' })).toBeVisible();
    await expect(page.locator('img.sigtb-plan-site')).toHaveCount(1);
    await expect(page.locator('img.sigtb-plan-site')).toHaveCSS('opacity', '0.3');

    // Masquer.
    await page.getByRole('region', { name: 'Plans de site' }).getByRole('button', { name: /Plans de site/ }).click();
    await page.getByRole('checkbox', { name: 'Afficher le plan Plan valide' }).uncheck();
    await expect(page.locator('img.sigtb-plan-site')).toHaveCount(0);
  });

  test('aucun plan valide : ni carte ni message', async ({ page }) => {
    await simulerApi(page, { ...JEU, v_plans_site: [plan('brouillon', { statut: 'brouillon' })] });
    await ouvrirSupervision(page);
    await expect(page.getByText('Aucun voyage en cours')).toBeVisible();
    await expect(page.getByRole('region', { name: 'Plans de site' })).toHaveCount(0);
    await expect(page.getByRole('alert')).toHaveCount(0);
  });

  test('erreur de lecture des plans : message explicite, supervision disponible', async ({ page }) => {
    await simulerApi(page, JEU);
    await page.route('**/rest/v1/v_plans_site**', (route) =>
      route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ message: 'refus de test', code: '42501' }) }));
    await ouvrirSupervision(page);
    await expect(page.getByText('Plans de site illisibles : refus de test', { exact: false })).toBeVisible();
    await expect(page.getByText('Aucun voyage en cours')).toBeVisible();
  });
});
