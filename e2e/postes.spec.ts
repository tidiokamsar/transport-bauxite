import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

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
  await page.getByRole('button', { name: 'Postes de travail', exact: true }).click();
};

test.describe('Postes de travail', () => {
  test('passation affichee, presence et cloture par les fiches FPR et FCS', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['pointer_presence', 'cloturer_poste', 'ouvrir_poste']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, null); });
    }
    await ouvrir(page);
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
    await expect(page.getByRole('link', { name: 'Imprimer la feuille de présence (FPR)' })).toHaveAttribute('href', /presence_poste/);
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
});
