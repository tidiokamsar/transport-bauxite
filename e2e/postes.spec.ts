import { expect, test, type Page } from '@playwright/test';
import { ADMIN, PROFIL, SITE_MINE, repondre, simulerApi, menuLateral } from './api-simulee';

// Postes de travail (D-048) avec l'API simulee, aux pages standard (D-090) :
// liste, fiche (passation affichee), pointage et cloture par les fiches FPR
// et FCS (D-180), ouverture en pleine page.

const jour = new Date().toISOString().slice(0, 10);
const POSTE = {
  id: 'p1', date_poste: jour, shift_id: 's1', site_id: SITE_MINE, responsable_id: null, statut: 'ouvert',
  consignes_recues: 'Piste nord dégradée', consignes_sortie: null, rapport: null, bilan: null, ouvert_le: `${jour}T06:00:00Z`, cloture_le: null, valide_le: null,
};
const jeu = {
  profiles: PROFIL, postes: [POSTE], postes_equipe: [{ id: 'm1', poste_id: 'p1', driver_id: 'c1', vehicle_id: null, present: null, retard_minutes: null, motif_absence: null }],
  postes_evenements: [], postes_journal: [], work_shifts: [{ id: 's1', display_name: 'Jour', start_time: '06:00:00', end_time: '18:00:00' }],
  sites: [{ id: SITE_MINE, name: 'Mine de Nimba' }], drivers: [{ id: 'c1', name: 'Mamadou Camara' }],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await menuLateral(page, 'Postes de travail');
};

test.describe('Postes de travail', () => {
  test('passation affichee, presence et cloture par les fiches FPR et FCS', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['pointer_presence', 'cloturer_poste', 'ouvrir_poste']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, null); });
    }
    await ouvrir(page);
    await expect(page.getByRole('heading', { name: 'Événements récents' })).toBeVisible();
    await page.getByRole('button', { name: /^Fiche du poste Jour Mine de Nimba/ }).click();
    await expect(page).toHaveURL(/\/operations\/postes\/p1$/);
    const fiche = page.getByRole('article', { name: /^Fiche Jour · Mine de Nimba/ });
    await expect(fiche.getByText('Piste nord dégradée')).toBeVisible();

    // D-180 : cloture et pointage par les fiches FCS et FPR seulement.
    await expect(fiche.getByRole('note').filter({ hasText: 'se saisissent par la fiche de clôture et passation (FCS) et la feuille de présence (FPR)' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Clore le poste' })).toHaveCount(0);
    await fiche.getByRole('tab', { name: /Équipe et événements/ }).click();
    await expect(page.getByText('Non pointé')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Absent Mamadou Camara' })).toHaveCount(0);
    await expect(page.getByText(/La présence se pointe par la feuille de présence \(FPR\)/)).toBeVisible();

    // Les anciennes adresses renvoient vers la fiche, sans formulaire.
    await page.goto('/#/postes/p1/cloturer');
    await expect(page.getByRole('form', { name: 'Clore le poste' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer la fiche de clôture (FCS)' })).toHaveAttribute('href', /cloture_poste/);
    await page.goto('/#/postes/p1/pointer?membre=m1&presence=absent');
    await expect(page.getByRole('link', { name: 'Imprimer la feuille de présence (FPR)' })).toHaveAttribute('href', /presence_poste/, { timeout: 20_000 });
    expect(appels).toHaveLength(0);
  });

  test('ouverture d\'un poste en pleine page', async ({ page }) => {
    await simulerApi(page, { ...jeu, postes: [], postes_equipe: [] });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/ouvrir_poste', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, 'p2'); });
    await ouvrir(page);
    await expect(page.getByText('Aucun poste', { exact: true })).toBeVisible();
    await page.getByRole('link', { name: 'Ouvrir un poste' }).click();
    const f = page.getByRole('form', { name: 'Ouverture de poste' });
    await f.getByLabel('Shift *').selectOption('s1');
    await f.getByLabel('Site *').selectOption(SITE_MINE);
    await page.getByRole('button', { name: 'Ouvrir le poste' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_date: jour, p_shift_id: 's1', p_site_id: SITE_MINE });
    await expect(page).toHaveURL(/\/operations\/postes\/p2$/);
  });

  test('preparation du poste : neuf compteurs, sortie de base vie et attribution d\'une exception (D-280)', async ({ page }) => {
    await simulerApi(page, {
      ...jeu,
      work_shifts: [
        { id: 's1', display_name: 'Jour', start_time: '06:00:00', end_time: '18:00:00', is_active: true },
        { id: 's2', display_name: 'Nuit', start_time: '18:00:00', end_time: '06:00:00', is_active: true },
      ],
      vehicles: [{ id: 'v1', registration: 'KG-101' }],
      // Deux voyages du camion a chauffeurs differents : le chef designe celui de la sortie.
      trips: [
        { id: 't1', reference: 'VYG-001', planned_date: jour, shift_id: 's1', driver_id: 'c1', driver: { name: 'Alpha Test' } },
        { id: 't2', reference: 'VYG-002', planned_date: jour, shift_id: 's2', driver_id: 'c2', driver: { name: 'Bah Test' } },
      ],
      pointages_base_vie: [],
      exceptions_poste: [{ id: 'e1', categorie: 'non_retour', description: 'Sortie de base vie sans pointage de retour', statut: 'ouverte',
        vehicle_id: 'v1', driver_id: null, attribue_a: null, poste_id: 'p1' }],
    });
    for (const fonction of ['has_module_view', 'has_module_write']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => repondre(route, true));
    }
    await page.route('**/rest/v1/rpc/preparer_poste', (route) => repondre(route, {
      poste_id: 'p1', presents: 3, chauffeurs_aptes: 2, chauffeurs_inaptes: 1, chauffeurs_en_attente: 0, camions_aptes: 4,
      camions_a_verifier: 1, camions_immobilises: 1, engins_disponibles: 2, deja_affectes: null, ecarts_horloge: 0,
    }));
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['pointer_base_vie', 'attribuer_exception']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'x1'); });
    }
    await ouvrir(page);
    await page.getByRole('link', { name: 'Préparation du poste' }).click();
    await expect(page.getByRole('heading', { name: 'Préparation du poste' })).toBeVisible();
    // Neuf compteurs du serveur ; une valeur absente s'affiche « — », jamais 0.
    const compteurs = page.locator('div.grid > div');
    await expect(compteurs).toHaveCount(9);
    await expect(compteurs.filter({ hasText: 'Présents' })).toContainText('3');
    await expect(compteurs.filter({ hasText: 'Déjà affectés' })).toContainText('—');
    await expect(page.getByText(/Source : serveur \(preparer_poste\)/)).toBeVisible();
    await expect(page.getByText('Poste ouvert')).toBeVisible();

    // Sortie de base vie : pointee, rattachee au poste ouvert, autorisee par le serveur.
    await page.getByLabel('Camion').selectOption('v1');
    await expect(page.getByLabel('Voyage de la sortie').locator('option')).toHaveCount(3);
    // Par defaut le serveur deduit le voyage ; le voyage du poste affiche est indique, jamais preselectionne.
    await expect(page.getByLabel('Voyage de la sortie')).toHaveValue('');
    await expect(page.getByText('voyage du poste affiché : VYG-001')).toBeVisible();
    await page.getByLabel('Voyage de la sortie').selectOption({ label: `VYG-002 · ${jour} · Nuit · Bah Test` });
    await page.getByRole('button', { name: 'Sortie (scan)' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'pointer_base_vie').length).toBe(1);
    expect(appels[0].corps).toMatchObject({ p_vehicle: 'v1', p_type: 'sortie', p_poste_id: 'p1', p_voyage_id: 't2' });

    // Exception non resolue du site : attribuee a un compte choisi dans la liste.
    await expect(page.getByText('Camion non revenu')).toBeVisible();
    await page.getByRole('button', { name: 'Attribuer', exact: true }).click();
    await page.getByLabel('Compte attributaire').selectOption(ADMIN);
    await page.getByRole('button', { name: "Valider l'attribution" }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'attribuer_exception').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'attribuer_exception')?.corps).toMatchObject({ p_exception: 'e1', p_attribue_a: ADMIN });
  });
});
