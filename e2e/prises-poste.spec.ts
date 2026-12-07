import { expect, test, type Page } from '@playwright/test';
import { PROFIL, ADMIN, repondre, simulerApi, menuLateral } from './api-simulee';

// Prises de poste HSE (HSEC 1, D-279) avec l'API simulee : liste du quart
// (apte, inapte, en attente), saisie directe, regles reprises a l'ecran
// (alcoolemie non realisee = inapte, motif exige), correction motivee.
// Les refus definitifs sont ceux du serveur (pgTAP 325).

const jour = new Date().toISOString().slice(0, 10);
const jeu = {
  profiles: PROFIL,
  work_shifts: [{ id: 'q1', display_name: 'Poste A' }, { id: 'q2', display_name: 'Poste B' }],
  drivers: [{ id: 'c1', name: 'Mamadou Camara' }, { id: 'c2', name: 'Ibrahima Sow' }, { id: 'c3', name: 'Fode Bangoura' }],
  vehicles: [{ id: 'v1', registration: 'CAM-01' }],
  hse_prises_poste: [{
    id: 'p1', driver_id: 'c2', date_poste: jour, shift_id: 'q1', effectue_le: new Date().toISOString(), decision: 'inapte',
    alcoolemie: 'realise_positif', stupefiants: 'non_requis', motif_inaptitude: 'Taux positif', chauffeur_remplacant: 'c3',
    remplace_id: null, motif_correction: null, agent_id: ADMIN, observation: null,
    epi_casque: true, epi_chaussures: true, epi_haute_visibilite: true, epi_radio: true,
    fatigue: false, somnolence: false, vigilance_alteree: false, medicaments_vigilance: false,
  }],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1300 });
  await page.goto('/');
  await menuLateral(page, 'Prises de poste HSE');
  await expect(page.getByRole('heading', { name: 'Prises de poste HSE' })).toBeVisible();
};

test.describe('Prises de poste HSE (HSEC 1)', () => {
  test('liste du quart : apte, inapte avec remplacant, en attente ; saisie inapte motivee', async ({ page }) => {
    await simulerApi(page, jeu);
    await page.route('**/rest/v1/rpc/aptitudes_chauffeurs', (route) => repondre(route, [
      { driver_id: 'c1', aptitude: 'en_attente', chauffeur_remplacant: null },
      { driver_id: 'c2', aptitude: 'inapte', chauffeur_remplacant: 'c3' },
      { driver_id: 'c3', aptitude: 'apte', chauffeur_remplacant: null },
    ]));
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/enregistrer_prise_poste_hse', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, 'p2'); });
    await ouvrir(page);

    await expect(page.getByRole('listitem').filter({ hasText: 'Ibrahima Sow' })).toContainText('Inapte');
    await expect(page.getByRole('listitem').filter({ hasText: 'Ibrahima Sow' })).toContainText('remplaçant : Fode Bangoura');
    await expect(page.getByRole('listitem').filter({ hasText: /^Fode Bangoura/ })).toContainText('Apte');
    await expect(page.getByRole('listitem').filter({ hasText: 'Mamadou Camara' })).toContainText('En attente de prise de poste');

    await page.getByLabel('Chauffeur', { exact: true }).selectOption('c1');
    await page.getByLabel('Alcoolémie').selectOption('non_realise');
    await page.getByLabel('Dépistage de stupéfiants').selectOption('non_requis');
    await page.getByLabel('Décision').selectOption('apte');
    const bouton = page.getByRole('button', { name: 'Enregistrer la prise de poste' });
    await expect(bouton).toBeDisabled();
    await expect(page.getByText('Alcoolémie non réalisée ou positive : le chauffeur est inapte.')).toBeVisible();

    await page.getByLabel('Décision').selectOption('inapte');
    await expect(bouton).toBeDisabled();
    await page.getByLabel("Motif d'inaptitude").fill("Refus du test d'alcoolémie");
    await page.getByLabel('Chauffeur remplaçant').selectOption('c3');
    await bouton.click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_donnees: {
      driver_id: 'c1', date_poste: jour, shift_id: 'q1', alcoolemie: 'non_realise', stupefiants: 'non_requis',
      decision: 'inapte', motif_inaptitude: "Refus du test d'alcoolémie", chauffeur_remplacant: 'c3',
    } });
    expect(appels[0].p_donnees).not.toHaveProperty('motif_correction');
    await expect(page.getByRole('status')).toContainText('chauffeur inapte, refusé par le Dispatch pour ce quart');
  });

  test('correction d\'une prise de poste existante : motif exige, refus du serveur affiche', async ({ page }) => {
    await simulerApi(page, jeu);
    await page.route('**/rest/v1/rpc/aptitudes_chauffeurs', (route) => repondre(route, [{ driver_id: 'c2', aptitude: 'inapte', chauffeur_remplacant: 'c3' }]));
    await page.route('**/rest/v1/rpc/enregistrer_prise_poste_hse', (route) => route.fulfill({
      status: 403, contentType: 'application/json',
      body: JSON.stringify({ code: '42501', message: "Levee d'une inaptitude : par une autre personne habilitee que l'auteur de l'inaptitude" }),
      headers: { 'access-control-allow-origin': '*' },
    }));
    await ouvrir(page);
    await page.getByRole('listitem').filter({ hasText: 'Ibrahima Sow' }).getByRole('button', { name: 'Corriger' }).click();
    await expect(page.getByText('Corriger la prise de poste')).toBeVisible();
    await page.getByLabel('Alcoolémie').selectOption('realise_negatif');
    await page.getByLabel('Dépistage de stupéfiants').selectOption('non_requis');
    await page.getByLabel('Décision').selectOption('apte');
    const bouton = page.getByRole('button', { name: 'Enregistrer la prise de poste' });
    await expect(bouton).toBeDisabled();
    await page.getByLabel('Motif de correction').fill('Test refait, negatif');
    await bouton.click();
    await expect(page.getByRole('alert')).toContainText("par une autre personne habilitee que l'auteur");
  });
});
