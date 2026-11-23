import { expect, test, type Page } from '@playwright/test';
import { ADMIN, PROFIL, simulerApi } from './api-simulee';

// PWA hors ligne (lot T6) avec l'API simulee : file en IndexedDB reprise de
// localStorage et rattachee au compte (T6-04, TD-13), bandeau « hors
// connexion » date (T6-05), coquille precachee servie sans reseau (T6-02).
// Les tests de sortie contre une vraie base (T6-08) restent a faire sur la
// pile jetable de T3-13.

const ANCIENNE_FILE = [{
  id: '11111111-1111-4111-8111-111111111111', clientId: '11111111-1111-4111-8111-111111111111', timestamp: Date.now() - 3_600_000,
  fonction: 'saisir_ligne_rotation', args: { p_rang: 1 }, status: 'en_attente', retryCount: 0,
}];

const lireFileIndexedDb = (page: Page) => page.evaluate(() => new Promise<Array<{ id: string; compte?: string; status: string }>>((ok, ko) => {
  const ouverture = indexedDB.open('sigtb-hors-ligne', 1);
  ouverture.onerror = () => ko(ouverture.error);
  ouverture.onsuccess = () => {
    const req = ouverture.result.transaction('file', 'readonly').objectStore('file').getAll();
    req.onsuccess = () => { ok(req.result); ouverture.result.close(); };
    req.onerror = () => ko(req.error);
  };
}));

test.describe('PWA hors ligne', () => {
  test('la file localStorage est reprise dans IndexedDB, rattachee au compte et conservee au rechargement', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.addInitScript((file) => {
      if (sessionStorage.getItem('e2e-file-posee')) return;
      sessionStorage.setItem('e2e-file-posee', '1');
      localStorage.setItem('sigtb_offline_queue_v3', JSON.stringify(file));
    }, ANCIENNE_FILE);
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Bonjour, Aminata' })).toBeVisible();
    await expect(page.getByRole('button', { name: /Saisies non confirmées/ })).toBeVisible();
    await expect.poll(async () => (await lireFileIndexedDb(page)).map((t) => t.compte)).toEqual([ADMIN]);
    expect(await page.evaluate(() => localStorage.getItem('sigtb_offline_queue_v3'))).toBeNull();

    await page.reload();
    await expect(page.getByRole('heading', { name: 'Bonjour, Aminata' })).toBeVisible();
    await expect(page.getByRole('button', { name: /Saisies non confirmées/ })).toBeVisible();
    expect(await lireFileIndexedDb(page)).toHaveLength(1);

    await page.getByRole('button', { name: /Saisies non confirmées/ }).click();
    await expect(page.getByText('saisir ligne rotation')).toBeVisible();
    await expect(page.getByTestId('diagnostic-file')).toContainText('IndexedDB');
    await expect(page.getByText(/les saisies non envoyées restent sur ce poste/)).toBeVisible();
  });

  test('hors connexion : bandeau date, aucune donnee presentee comme actuelle', async ({ page, context }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Bonjour, Aminata' })).toBeVisible();
    await expect(page.getByTestId('bandeau-hors-ligne')).toHaveCount(0);
    // Premiere visite : la coquille doit etre precachee avant la coupure.
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller), { timeout: 30_000 }).toBe(true);
    await context.setOffline(true);
    const bandeau = page.getByTestId('bandeau-hors-ligne');
    await expect(bandeau).toBeVisible();
    await expect(bandeau).toContainText(/Données du \d{2}\/\d{2}.*\d{2}:\d{2} au plus tard/);
    await expect(bandeau).toContainText('ne sont pas actualisées');
    await expect(page.getByRole('button', { name: /Hors ligne/ })).toBeVisible();
    await context.setOffline(false);
    await expect(bandeau).toHaveCount(0);
  });

  test('coquille precachee et versionnee servie sans reseau', async ({ page, context }) => {
    await simulerApi(page, { profiles: PROFIL });
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Bonjour, Aminata' })).toBeVisible();
    await page.evaluate(async () => { await navigator.serviceWorker.ready; });
    await expect.poll(() => page.evaluate(() => !!navigator.serviceWorker.controller), { timeout: 30_000 }).toBe(true);
    const caches = await page.evaluate(async () => {
      const noms = (await window.caches.keys()).filter((k) => k.startsWith('sigtb-coquille-'));
      const entrees = noms.length ? (await (await window.caches.open(noms[0])).keys()).map((r) => new URL(r.url).pathname) : [];
      return { noms, entrees };
    });
    expect(caches.noms).toHaveLength(1);
    expect(caches.noms[0]).not.toBe('sigtb-coquille-dev');
    expect(caches.entrees).toContain('/');
    expect(caches.entrees).toContain('/manifest.webmanifest');
    expect(caches.entrees.filter((p) => p.startsWith('/assets/')).length).toBeGreaterThan(10);
    expect(caches.entrees.some((p) => p.startsWith('/rest/') || p.startsWith('/auth/'))).toBe(false);

    await context.setOffline(true);
    await page.reload();
    await expect(page).toHaveTitle(/SIGTB/);
    await expect(page.locator('#root')).not.toBeEmpty();
    await expect(page.getByTestId('bandeau-hors-ligne').or(page.getByRole('heading', { name: 'Connexion' }))).toBeVisible();
  });

  test('manifeste installable : icones PNG 192, 512 et masquable', async ({ request }) => {
    const manifeste = await (await request.get('/manifest.webmanifest')).json();
    expect(manifeste).toMatchObject({ display: 'standalone', id: '/', short_name: 'SIGTB' });
    const icones = manifeste.icons as Array<{ src: string; sizes: string; purpose: string }>;
    expect(icones.some((i) => i.sizes === '192x192')).toBe(true);
    expect(icones.some((i) => i.sizes === '512x512' && i.purpose === 'maskable')).toBe(true);
    for (const i of icones) expect((await request.get(i.src)).ok()).toBe(true);
  });
});
