import { readFileSync } from 'node:fs';
import { expect, test, type Page } from '@playwright/test';
import { ADMIN, PROFIL, repondre, simulerApi } from './api-simulee';

// Lot T6, restes (API simulee) : page « Saisies hors connexion » (T6-07),
// boutons « Necessite une connexion » (T6-06), copie de lecture datee d'une
// liste de referentiel (T6-05). Coupure reseau par context.setOffline.

const ID_ATTENTE = '22222222-2222-4222-8222-222222222222';
const ID_REFUS = '33333333-3333-4333-8333-333333333333';
const FILE = [
  { id: ID_ATTENTE, clientId: ID_ATTENTE, timestamp: Date.now() - 600_000, fonction: 'saisir_pointage_fiche', args: { p_rang: 1 }, status: 'en_attente', retryCount: 0 },
  { id: ID_REFUS, clientId: ID_REFUS, timestamp: Date.now() - 1_200_000, fonction: 'saisir_ligne_carburant', args: { p_rang: 2 }, status: 'refuse', retryCount: 1, error: 'Fiche deja validee' },
];

const lireFile = (page: Page) => page.evaluate(() => new Promise<Array<{ id: string; status: string; compte?: string }>>((ok, ko) => {
  const o = indexedDB.open('sigtb-hors-ligne', 1);
  o.onerror = () => ko(o.error);
  o.onsuccess = () => {
    const r = o.result.transaction('file', 'readonly').objectStore('file').getAll();
    r.onsuccess = () => { ok(r.result); o.result.close(); };
    r.onerror = () => ko(r.error);
  };
}));

test.describe('Saisies hors connexion (T6 restes)', () => {
  test('page du compte : etats, motif serveur, relance desactivee hors connexion, abandon trace, export', async ({ page, context }) => {
    await simulerApi(page, { profiles: PROFIL });
    // Envoi automatique sans accuse : la saisie revient « en attente » (une saisie partie sans accuse ne s'abandonne pas).
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (r) => repondre(r, []));
    await page.addInitScript((file) => {
      if (sessionStorage.getItem('e2e-file-posee')) return;
      sessionStorage.setItem('e2e-file-posee', '1');
      localStorage.setItem('sigtb_offline_queue_v3', JSON.stringify(file));
    }, FILE);
    await page.goto('/mon-compte/saisies-hors-ligne');
    await expect(page.getByRole('heading', { name: 'Saisies hors connexion' })).toBeVisible();
    await expect.poll(async () => (await lireFile(page)).map((t) => t.compte)).toEqual([ADMIN, ADMIN]);
    const lignes = page.getByTestId('saisie-hors-ligne');
    await expect(lignes).toHaveCount(2);
    await expect(page.getByText('Motif du serveur : Fiche deja validee')).toBeVisible();
    await expect(page.getByText('Refusée par le serveur')).toBeVisible();

    await context.setOffline(true);
    await expect(page.getByRole('button', { name: /Nécessite une connexion/ })).toBeDisabled();

    // Abandon : confirmation, puis la saisie reste tracee (jamais supprimee).
    await page.getByRole('button', { name: `Abandonner la saisie ${ID_ATTENTE}` }).click();
    await page.getByRole('dialog').getByRole('button', { name: 'Abandonner' }).click();
    await expect(page.getByText('Saisie abandonnée : elle reste tracée sur ce poste.')).toBeVisible();
    await expect(page.getByText('Abandonnée (conservée sur ce poste)')).toBeVisible();
    await expect(lignes).toHaveCount(2);
    await expect.poll(async () => (await lireFile(page)).find((t) => t.id === ID_ATTENTE)?.status).toBe('abandonne');

    const telechargement = page.waitForEvent('download');
    await page.getByRole('button', { name: 'Exporter pour l\'assistance' }).click();
    const fichier = await telechargement;
    expect(fichier.suggestedFilename()).toMatch(/^sigtb-saisies-hors-ligne-\d{8}-\d{4}\.json$/);
    const doc = JSON.parse(readFileSync(await fichier.path(), 'utf8'));
    expect(doc.compte).toBe(ADMIN);
    expect(doc.saisies.map((s: { client_id: string; statut: string }) => [s.client_id, s.statut]).sort())
      .toEqual([[ID_ATTENTE, 'abandonne'], [ID_REFUS, 'refuse']]);
    await context.setOffline(false);
  });

  test('copie de lecture datee d\'une liste de referentiel, jamais presentee comme actuelle', async ({ page, context }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      v_vehicules: [{ id: 'v1', registration: 'CAM-01', status: 'active', brand_model: 'Howo', statut_operationnel: 'disponible', site_id: null }],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    await page.getByRole('button', { name: 'Véhicules et engins', exact: true }).click();
    await expect(page.getByText('CAM-01').first()).toBeVisible();
    await expect(page.getByTestId('copie-lecture')).toHaveCount(0);
    // Laisse a l'effet le temps d'ecrire la copie (le perimetre memorise du compte, D-210, n'est pas une copie).
    await expect.poll(() => page.evaluate(() => new Promise<number>((ok) => {
      const o = indexedDB.open('sigtb-copies-lecture', 1);
      o.onsuccess = () => {
        if (!o.result.objectStoreNames.contains('copies')) { ok(0); return; }
        const r = o.result.transaction('copies', 'readonly').objectStore('copies').getAllKeys();
        r.onsuccess = () => { ok((r.result as IDBValidKey[]).filter((k) => !String(k).startsWith('perimetre:')).length); o.result.close(); };
      };
      o.onerror = () => ok(0);
    }))).toBe(1);

    await context.setOffline(true);
    await page.route('**/rest/v1/**', (r) => r.abort('internetdisconnected'));
    await page.getByRole('button', { name: 'Mon travail', exact: true }).click();
    await page.getByRole('button', { name: 'Véhicules et engins', exact: true }).click();
    const copie = page.getByTestId('copie-lecture');
    await expect(copie).toBeVisible();
    await expect(copie).toContainText(/Hors connexion, données du \d{2}\/\d{2}.*\d{2}:\d{2}/);
    await expect(copie).toContainText('n\'est pas actualisée');
    await expect(page.getByText('CAM-01').first()).toBeVisible();
    await context.setOffline(false);
  });

  test('aucune saisie d\'un autre compte ; lien depuis l\'indicateur', async ({ page }) => {
    const AUTRE = '00000000-0000-4000-a000-0000000000c9';
    const ID_AUTRE = '44444444-4444-4444-8444-444444444444';
    await simulerApi(page, { profiles: PROFIL });
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (r) => repondre(r, []));
    await page.addInitScript((file) => {
      if (sessionStorage.getItem('e2e-file-posee')) return;
      sessionStorage.setItem('e2e-file-posee', '1');
      localStorage.setItem('sigtb_offline_queue_v3', JSON.stringify(file));
    }, [
      { ...FILE[0], compte: ADMIN },
      { id: ID_AUTRE, clientId: ID_AUTRE, timestamp: Date.now(), fonction: 'declarer_pause', args: {}, status: 'en_attente', retryCount: 0, compte: AUTRE },
    ]);
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Bonjour, Aminata' })).toBeVisible({ timeout: 30_000 });
    await page.getByRole('button', { name: /Saisies non confirmées/ }).click();
    await page.getByRole('link', { name: 'Voir toutes mes saisies hors connexion' }).click();
    await expect(page).toHaveURL(/\/mon-compte\/saisies-hors-ligne$/);
    await expect(page.getByTestId('saisie-hors-ligne')).toHaveCount(1);
    await expect(page.getByText('declarer pause')).toHaveCount(0);
    await expect(page.getByText(ID_AUTRE)).toHaveCount(0);
  });

  test('page d\'action : « Necessite une connexion » hors connexion, retablie au retour du reseau', async ({ page, context }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      v_vehicules: [{ id: 'v1', registration: 'CAM-01', status: 'active', brand_model: 'Howo', statut_operationnel: 'disponible', site_id: null, propriete: null }],
      v_fiche_vehicule: [], journal_flotte: [], immobilisations: [], fuel_transactions: [], controles_depart: [],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/flotte/engins/v1');
    await page.getByRole('article', { name: 'Fiche CAM-01' }).getByRole('link', { name: 'Suspendre' }).click();
    const formulaire = page.getByRole('form', { name: 'Suspendre CAM-01' });
    await formulaire.getByLabel('Motif *').fill('Contrôle technique à refaire');
    await expect(formulaire.getByRole('button', { name: 'Suspendre l\'engin' })).toBeEnabled();
    await context.setOffline(true);
    await expect(formulaire.getByRole('button', { name: 'Nécessite une connexion' })).toBeDisabled();
    await expect(formulaire.getByTestId('connexion-requise')).toContainText('vérifiée par le serveur');
    await context.setOffline(false);
    await expect(formulaire.getByRole('button', { name: 'Suspendre l\'engin' })).toBeEnabled();
  });
});
