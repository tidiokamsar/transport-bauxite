import { expect, test, type Page } from '@playwright/test';
import { ADMIN, PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Lot T6 tablette (D-210, API simulee) : correction d'une saisie refusee
// dans son formulaire d'origine pre-rempli (nouvelle saisie liee, originale
// tracee), copie de lecture datee de la liste des postes, ecran bloquant de
// version minimale.

const ID_CARBURANT = '55555555-5555-4555-8555-555555555555';
const ID_PAUSE = '66666666-6666-4666-8666-666666666666';
const DISTRIBUE = new Date(Date.now() - 3_600_000).toISOString();
const FILE = [
  {
    id: ID_CARBURANT, clientId: ID_CARBURANT, timestamp: Date.now() - 1_200_000, fonction: 'saisir_ligne_carburant', status: 'refuse', retryCount: 1,
    error: 'Engin inconnu sur cette fiche', compte: ADMIN,
    args: { p_fiche_id: 'f1', p_rang: 2, p_ligne: { vehicle_id: 'v1', litres: 120, distribue_le: DISTRIBUE, destinataire_confirme: false }, p_motif_correction: null },
  },
  {
    id: ID_PAUSE, clientId: ID_PAUSE, timestamp: Date.now() - 600_000, fonction: 'declarer_pause', status: 'a_arbitrer', retryCount: 1,
    error: 'Conflit a arbitrer par une personne : aucun service ouvert', compte: ADMIN,
    args: { p_vehicle_id: 'v1', p_phase: 'debut', p_description: 'Pause repas' },
  },
];

type Stockee = { id: string; status: string; corrigeDe?: string; remplaceePar?: string; args: Record<string, unknown> };
const lireFile = (page: Page) => page.evaluate(() => new Promise<Stockee[]>((ok, ko) => {
  const o = indexedDB.open('sigtb-hors-ligne', 1);
  o.onerror = () => ko(o.error);
  o.onsuccess = () => {
    const r = o.result.transaction('file', 'readonly').objectStore('file').getAll();
    r.onsuccess = () => { ok(r.result as Stockee[]); o.result.close(); };
    r.onerror = () => ko(r.error);
  };
}));

const poserFile = (page: Page) => page.addInitScript((file) => {
  if (sessionStorage.getItem('e2e-file-posee')) return;
  sessionStorage.setItem('e2e-file-posee', '1');
  localStorage.setItem('sigtb_offline_queue_v3', JSON.stringify(file));
}, FILE);

test.describe('T6 tablette (D-210)', () => {
  test('correction d\'une distribution refusee : formulaire d\'origine pre-rempli, nouvelle saisie liee, originale tracee', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: [{ id: 'v1', registration: 'CAM-01', site_id: null }, { id: 'v2', registration: 'CAM-02', site_id: null }] });
    const lots: Array<Array<Record<string, unknown>>> = [];
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (route) => {
      const ops = (route.request().postDataJSON() as { p_operations: Array<Record<string, unknown>> }).p_operations;
      lots.push(ops);
      return repondre(route, ops.map((o) => ({ client_id: o.client_id, accuse: 'a_arbitrer', motif: 'Conflit de test' })));
    });
    await poserFile(page);
    await page.goto('/mon-compte/saisies-hors-ligne');
    await expect(page.getByTestId('saisie-hors-ligne')).toHaveCount(2);
    await page.getByRole('link', { name: `Corriger la saisie ${ID_CARBURANT}` }).click();

    await expect(page.getByRole('heading', { name: 'Corriger une distribution refusée' })).toBeVisible();
    await expect(page.getByText('Engin inconnu sur cette fiche')).toBeVisible();
    await expect(page.getByLabel('Litres *')).toHaveValue('120');
    await expect(page.getByLabel('Numéro de ligne *')).toHaveValue('2');
    await expect(page.getByLabel('Engin destinataire *')).toHaveValue('v1');
    await page.getByLabel('Engin destinataire *').selectOption('v2');
    await page.getByLabel('Litres *').fill('150');
    await page.getByRole('button', { name: 'Envoyer la correction' }).click();

    await expect(page).toHaveURL(/\/mon-compte\/saisies-hors-ligne$/);
    await expect(page.getByText(/Correction enregistrée sur ce poste/)).toBeVisible();
    await expect.poll(() => lots.length).toBeGreaterThan(0);
    const envoyee = lots.flat().find((o) => o.corrige_client_id === ID_CARBURANT);
    expect(envoyee).toBeDefined();
    expect(envoyee!.client_id).not.toBe(ID_CARBURANT);
    expect((envoyee!.args as { p_ligne: Record<string, unknown> }).p_ligne).toMatchObject({ vehicle_id: 'v2', litres: 150 });
    expect(lots.flat().some((o) => o.client_id === ID_CARBURANT)).toBe(false);

    const file = await lireFile(page);
    const origine = file.find((t) => t.id === ID_CARBURANT)!;
    expect(origine).toMatchObject({ status: 'remplacee', remplaceePar: envoyee!.client_id });
    expect(origine.args).toEqual(FILE[0].args);
    expect(file.find((t) => t.id === envoyee!.client_id)).toMatchObject({ corrigeDe: ID_CARBURANT, status: 'a_arbitrer' });
    await expect(page.getByText('Corrigée par une nouvelle saisie (conservée sur ce poste)')).toBeVisible();
    await expect(page.getByText(`Corrige la saisie ${ID_CARBURANT}`)).toBeVisible();
    await expect(page.getByTestId('saisie-hors-ligne')).toHaveCount(3);
  });

  test('correction d\'une saisie sans formulaire dans la PWA : champs depuis ses valeurs, identifiants figes', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    const lots: Array<Array<Record<string, unknown>>> = [];
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (route) => {
      const ops = (route.request().postDataJSON() as { p_operations: Array<Record<string, unknown>> }).p_operations;
      lots.push(ops);
      return repondre(route, ops.map((o) => ({ client_id: o.client_id, accuse: 'accepte' })));
    });
    await poserFile(page);
    await page.goto(`/mon-compte/saisies-hors-ligne/${ID_PAUSE}`);
    await expect(page.getByRole('heading', { name: 'Corriger « declarer pause »' })).toBeVisible();
    await expect(page.getByLabel('Engin')).toHaveAttribute('readonly', '');
    await expect(page.getByLabel('Phase')).toHaveValue('debut');
    await page.getByLabel('Description').fill('Pause repas, piste nord');
    await page.getByRole('button', { name: 'Envoyer la correction' }).click();
    await expect(page).toHaveURL(/\/mon-compte\/saisies-hors-ligne$/);
    await expect.poll(() => lots.flat().find((o) => o.corrige_client_id === ID_PAUSE)?.args)
      .toEqual({ p_vehicle_id: 'v1', p_phase: 'debut', p_description: 'Pause repas, piste nord' });
    // Correction acceptee : elle quitte la file ; l'originale reste, corrigee.
    await expect.poll(async () => (await lireFile(page)).map((t) => [t.id, t.status]))
      .toContainEqual([ID_PAUSE, 'remplacee']);
  });

  test('copie de lecture datee des postes de travail, hors connexion, jamais en direct', async ({ page, context }) => {
    const jour = new Date().toISOString().slice(0, 10);
    await simulerApi(page, {
      profiles: PROFIL,
      postes: [{ id: 'p1', date_poste: jour, shift_id: 's1', site_id: SITE_MINE, responsable_id: null, statut: 'ouvert', consignes_recues: null,
        consignes_sortie: null, rapport: null, bilan: null, ouvert_le: `${jour}T06:00:00Z`, cloture_le: null, valide_le: null }],
      postes_equipe: [], postes_evenements: [], postes_journal: [],
      work_shifts: [{ id: 's1', display_name: 'Jour', start_time: '06:00:00', end_time: '18:00:00' }],
      sites: [{ id: SITE_MINE, name: 'Mine de Sangaredi' }], drivers: [{ id: 'c1', name: 'Mamadou Camara' }],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    await page.getByRole('button', { name: 'Postes de travail', exact: true }).click();
    await expect(page.getByRole('cell', { name: 'Mine de Sangaredi', exact: true })).toBeVisible();
    await expect.poll(() => page.evaluate(() => new Promise<string[]>((ok) => {
      const o = indexedDB.open('sigtb-copies-lecture', 1);
      o.onsuccess = () => {
        if (!o.result.objectStoreNames.contains('copies')) { ok([]); return; }
        const r = o.result.transaction('copies', 'readonly').objectStore('copies').getAllKeys();
        r.onsuccess = () => { ok((r.result as string[]).map(String)); o.result.close(); };
      };
      o.onerror = () => ok([]);
    }))).toContain(`${ADMIN}:global:postes`);

    await context.setOffline(true);
    await page.route('**/rest/v1/**', (r) => r.abort('internetdisconnected'));
    await page.getByRole('button', { name: 'Mon travail', exact: true }).click();
    await page.getByRole('button', { name: 'Postes de travail', exact: true }).click();
    const copie = page.getByTestId('copie-lecture');
    await expect(copie).toBeVisible();
    await expect(copie).toContainText(/Hors connexion, données du \d{2}\/\d{2}.*\d{2}:\d{2}/);
    await expect(copie).toContainText('Ce n\'est pas un affichage en direct');
    await context.setOffline(false);
  });

  test('version minimale : ecran bloquant au controle, version envoyee dans chaque requete', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    const versions: string[] = [];
    await page.route('**/rest/v1/rpc/verifier_version_application', (route) => {
      versions.push(route.request().headers()['x-sigtb-app-version'] ?? '');
      return repondre(route, { plateforme: 'pwa', version: '2.0.0', version_minimale: '9.0.0', accepte: false,
        motif: 'Version 2.0.0 inferieure a la version minimale 9.0.0 : mettre a jour l\'application.' });
    });
    await page.goto('/');
    const garde = page.getByTestId('garde-version');
    await expect(garde).toBeVisible({ timeout: 30_000 });
    await expect(garde.getByRole('heading', { name: 'Mettre à jour l\'application' })).toBeVisible();
    await expect(garde).toContainText('9.0.0');
    await expect(garde).toContainText('Aucune saisie n\'est envoyée tant que l\'application n\'est pas à jour');
    await expect(garde.getByRole('button', { name: 'Recharger l\'application' })).toBeVisible();
    expect(versions[0]).toBe('2.0.0');
  });

  test('version minimale : refus de la porte de synchronisation, saisies conservees', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL });
    // Controle periodique sans reponse (serveur injoignable pour cette fonction) : seul le refus de la porte compte ici.
    await page.route('**/rest/v1/rpc/verifier_version_application', (route) => route.abort('failed'));
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (route) => route.fulfill({
      status: 426, contentType: 'application/json',
      headers: { 'access-control-allow-origin': '*' },
      body: JSON.stringify({ code: 'PT426', message: 'version_application_refusee : Application sans numero de version lisible : la version 9.0.0 au moins est exigee.', hint: 'version_minimale=9.0.0', details: null }),
    }));
    await page.addInitScript((file) => {
      if (sessionStorage.getItem('e2e-file-posee')) return;
      sessionStorage.setItem('e2e-file-posee', '1');
      localStorage.setItem('sigtb_offline_queue_v3', JSON.stringify(file));
    }, [{ ...FILE[1], status: 'en_attente', error: undefined }]);
    await page.goto('/mon-compte/saisies-hors-ligne');
    const garde = page.getByTestId('garde-version');
    await expect(garde).toBeVisible({ timeout: 30_000 });
    await expect(garde).toContainText('la version 9.0.0 au moins est exigee');
    await expect.poll(async () => (await lireFile(page)).map((t) => t.id)).toEqual([ID_PAUSE]);
  });

  test('version refusee : l\'administrateur n\'est pas bloque sur l\'ecran des versions minimales', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, versions_application_minimales: [], versions_application_minimales_journal: [] });
    await page.route('**/rest/v1/rpc/verifier_version_application', (route) => repondre(route, {
      plateforme: 'pwa', version: '2.0.0', version_minimale: '9.0.0', accepte: false, motif: 'Version 2.0.0 inferieure a la version minimale 9.0.0.' }));
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/admin/versions-application');
    await expect(page.getByRole('heading', { name: 'Versions minimales d\'application', exact: true, level: 2 })).toBeVisible();
    await expect(page.getByText(/Seule la synchronisation des saisies hors connexion est bloquée/)).toBeVisible();
    await expect(page.getByTestId('garde-version')).toHaveCount(0);
    await page.goto('/');
    await expect(page.getByTestId('garde-version')).toBeVisible({ timeout: 30_000 });
  });

  test('administration : versions minimales, aucune valeur par defaut', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, versions_application_minimales: [], versions_application_minimales_journal: [] });
    const appels: unknown[] = [];
    await page.route('**/rest/v1/rpc/definir_version_minimale', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, {}); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/admin/versions-application');
    await expect(page.getByRole('heading', { name: 'Versions minimales d\'application', exact: true, level: 2 })).toBeVisible();
    await expect(page.getByText('aucune (aucun blocage)')).toHaveCount(2);
    await page.getByRole('button', { name: 'Modifier la version minimale : Application web (PWA)' }).click();
    const formulaire = page.getByRole('form', { name: 'Saisie de la version minimale' });
    await formulaire.getByLabel(/Version minimale/).fill('1.x');
    await expect(page.getByText('Format attendu')).toBeVisible();
    await formulaire.getByLabel(/Version minimale/).fill('2.1.0');
    await formulaire.getByLabel(/Motif/).fill('Protocole de synchronisation modifié');
    await expect(page.getByText(/supérieur à la version diffusée \(2\.0\.0\)/)).toBeVisible();
    await page.getByRole('button', { name: 'Enregistrer' }).click();
    await expect.poll(() => appels).toEqual([{ p_plateforme: 'pwa', p_version: '2.1.0', p_motif: 'Protocole de synchronisation modifié' }]);
  });
});
