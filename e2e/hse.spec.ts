import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// HSE (D-054) avec l'API simulee : controle avant depart (consultation ;
// saisie par la fiche FAV, D-180), incident et action corrective.

const jeu = {
  profiles: PROFIL,
  points_controle_depart: [
    { id: 'pt1', libelle: 'Freins', categorie: 'freinage', bloquant: true, ordre: 1, actif: true },
    { id: 'pt2', libelle: 'Rétroviseurs', categorie: 'securite', bloquant: false, ordre: 2, actif: true },
  ],
  controles_depart: [],
  vehicles: [{ id: 'v1', registration: 'CAM-01' }],
  drivers: [{ id: 'c1', name: 'Mamadou Camara' }],
  sites: [{ id: 's1', name: 'Mine Nimba' }],
  incidents: [{ id: 'i1', numero: 'INC-2026-00003', type: 'presque_accident', severity: 'moderate', description: 'Freinage tardif', incident_time: '2026-11-14T08:00:00Z',
    vehicle_id: 'v1', driver_id: null, trip_id: null, site_id: null, lieu: null, estimated_cost: null, statut: 'en_analyse', cause: 'Plaquettes usées', conclusion: null }],
  actions_correctives: [{ id: 'a1', incident_id: 'i1', libelle: 'Remplacer les plaquettes', responsable: 'Atelier', echeance: '2026-11-10', statut: 'ouverte', preuve: null, motif_annulation: null }],
  v_actions_correctives_en_retard: [{ id: 'a1', numero: 'INC-2026-00003', libelle: 'Remplacer les plaquettes', responsable: 'Atelier', echeance: '2026-11-10', jours_de_retard: 5 }],
};

const ouvrir = async (page: Page, ecran: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'RH & Sécurité', exact: true }).click();
  await page.getByRole('button', { name: ecran, exact: true }).click();
};

test.describe('HSE', () => {
  test('controle avant depart : saisie par la fiche FAV seulement (D-180), points et controles consultables', async ({ page }) => {
    await simulerApi(page, { ...jeu, controles_depart: [{ id: 'k1', vehicle_id: 'v1', driver_id: 'c1', effectue_le: new Date().toISOString(), resultat: 'non_conforme', compteur_km: null, note: 'Fiche FAV-261122-001' }] });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/enregistrer_controle_depart', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, 'ok'); });
    await ouvrir(page, 'Contrôles avant départ');
    await expect(page.getByRole('button', { name: 'Contrôle', exact: true })).toHaveCount(0);
    await expect(page.getByRole('note').filter({ hasText: 'se saisissent par la fiche FAV' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer une fiche FAV' })).toHaveAttribute('href', '#/vehicles/fiche/imprimer?code=FAV');
    await expect(page.getByRole('link', { name: 'Saisir une fiche' })).toHaveAttribute('href', '#/vehicles/fiche/saisir');
    await expect(page.getByText('Fiche FAV-261122-001')).toBeVisible();
    await expect(page.getByText('1. Freins')).toBeVisible();
    expect(appels).toHaveLength(0);
  });

  test('incident : action en retard signalee, realisation avec preuve', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/solder_action_corrective', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, 'ok'); });
    await ouvrir(page, 'Incidents');
    await expect(page.getByText('5 j de retard')).toBeVisible();
    await page.getByRole('button', { name: 'Ouvrir INC-2026-00003' }).click();
    page.once('dialog', (d) => d.accept('OT-2026-0042'));
    await page.getByRole('button', { name: 'Réaliser Remplacer les plaquettes' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_action: 'a1', p_realisee: true, p_texte: 'OT-2026-0042' });
  });
});
