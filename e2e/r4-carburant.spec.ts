import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Ecrans R4 (D-280) avec l'API simulee : citernes et aires de distribution,
// derogations HSE de distribution, revenu admis et manque a gagner. Les
// regles sont au serveur (pgTAP 331, 332) ; ici, l'ecran appelle la bonne
// fonction avec les bons arguments et n'invente aucun montant.

const autoriser = async (page: Page) => {
  for (const fonction of ['has_module_view', 'has_module_write', 'is_admin']) {
    await page.route(`**/rest/v1/rpc/${fonction}`, (route) => repondre(route, true));
  }
};
const espionner = async (page: Page, fonctions: string[]) => {
  const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
  for (const fonction of fonctions) {
    await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'x1'); });
  }
  return appels;
};

test.describe('R4 carburant (D-280)', () => {
  test('citerne hors aire, stationnement dans une aire autorisee, autorisation par l\'HSE', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Mine de Sangaredi' }], vehicles: [{ id: 'v1', registration: 'KG-CIT-1' }],
      stockages_carburant: [{ id: 'c1', code: 'CIT-1', libelle: 'Citerne mobile', site_id: SITE_MINE, vehicle_id: 'v1' }],
      positions_citerne: [],
      infrastructures_site: [
        { id: 'a1', site_id: SITE_MINE, code: 'AIRE-1', libelle: 'Aire nord', type: 'station_carburant', statut: 'en_service', aire_distribution: true },
        { id: 'a2', site_id: SITE_MINE, code: 'PARK-2', libelle: 'Parking sud', type: 'parking', statut: 'en_service', aire_distribution: false },
      ],
    });
    await autoriser(page);
    const appels = await espionner(page, ['stationner_citerne', 'definir_aire_distribution']);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/carburant/citernes');
    await expect(page.getByRole('heading', { name: 'Citernes et aires de distribution' })).toBeVisible();
    await expect(page.getByText('Hors aire : distribution refusée')).toBeVisible();

    await page.getByLabel('Citerne à stationner').selectOption('c1');
    // Seule l'aire autorisee en service du site de la citerne est proposee.
    await expect(page.getByLabel('Aire de distribution').locator('option')).toHaveCount(2);
    await page.getByLabel('Aire de distribution').selectOption('a1');
    await page.getByRole('button', { name: 'Stationner', exact: true }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'stationner_citerne').length).toBe(1);
    expect(appels[0].corps).toMatchObject({ p_stockage_id: 'c1', p_aire_id: 'a1' });

    await page.getByLabel('Infrastructure').selectOption('a2');
    await page.getByLabel("Motif de l'autorisation").fill('Aire bétonnée avec bac de rétention');
    await page.getByRole('button', { name: 'Autoriser pour la distribution' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'definir_aire_distribution').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'definir_aire_distribution')?.corps).toMatchObject({ p_infrastructure_id: 'a2', p_autorisee: true });
  });

  test('derogation HSE : accordee avec fenetre et motif, annulee avec motif', async ({ page }) => {
    const debut = new Date(Date.now() - 3600000).toISOString();
    const fin = new Date(Date.now() + 3600000).toISOString();
    await simulerApi(page, {
      profiles: PROFIL, vehicles: [{ id: 'v1', registration: 'KG-101' }, { id: 'v2', registration: 'KG-102' }],
      derogations_distribution_hse: [{ id: 'd1', vehicle_id: 'v1', debut, fin, motif: 'Plein avant remorquage', accordee_par: PROFIL[0].id,
        accordee_le: debut, annulee_le: null, annulee_par: null, motif_annulation: null }],
    });
    await autoriser(page);
    const appels = await espionner(page, ['accorder_derogation_distribution_hse', 'annuler_derogation_distribution_hse']);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/rh-hse/derogations-carburant');
    await expect(page.getByRole('heading', { name: 'Dérogations de distribution carburant' })).toBeVisible();
    await expect(page.getByText('Active', { exact: true })).toBeVisible();

    await page.getByLabel('Camion').selectOption('v2');
    await page.getByLabel('Motif', { exact: true }).fill('Camion chargé immobilisé, plein pour dégager la piste');
    await page.getByRole('button', { name: 'Accorder la dérogation' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'accorder_derogation_distribution_hse').length).toBe(1);
    expect(appels[0].corps).toMatchObject({ p_vehicle_id: 'v2' });
    expect(typeof appels[0].corps.p_fin).toBe('string');

    await page.getByRole('button', { name: 'Annuler', exact: true }).click();
    await page.getByLabel("Motif d'annulation").fill('Camion déchargé');
    await page.getByRole('button', { name: "Confirmer l'annulation" }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'annuler_derogation_distribution_hse').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'annuler_derogation_distribution_hse')?.corps).toMatchObject({ p_id: 'd1', p_motif: 'Camion déchargé' });
  });

  test('revenu admis et manque a gagner : par devise, sans tarif signale, potentiel distingue', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Mine de Sangaredi' }],
      v_revenu_admis: [{ site_id: SITE_MINE, jour: '2026-12-01', shift_id: null, devise: 'USD', voyages: 3, voyages_admis: 2,
        tonnes_admissibles: 80, revenu_admis: 800, voyages_admis_sans_tarif: 1, voyages_admis_tarif_non_lisible: 0, tarif_lisible: true }],
      v_manque_a_gagner: [
        { trip_id: 't1', reference: 'V-001', jour: '2026-12-01', site_id: SITE_MINE, shift_id: null, devise: 'USD', motif: 'ecart_tonnage', motif_decision: null,
          net_cbg_tonnes: 42, tonnes_admissibles: 40, tonnes_non_admises: 2, prix_tonne: 10, potentiel: 420, revenu_admis: 400, manque_a_gagner: 20, tarif_lisible: true },
        { trip_id: 't2', reference: 'V-002', jour: '2026-12-01', site_id: SITE_MINE, shift_id: null, devise: 'USD', motif: 'non_rapproche', motif_decision: null,
          net_cbg_tonnes: 41, tonnes_admissibles: 0, tonnes_non_admises: 41, prix_tonne: null, potentiel: null, revenu_admis: null, manque_a_gagner: null, tarif_lisible: true },
      ],
    });
    await autoriser(page);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/finance/manque-a-gagner');
    await expect(page.getByRole('heading', { name: 'Revenu admis et manque à gagner' })).toBeVisible();
    await expect(page.getByText('Devise : USD')).toBeVisible();
    await expect(page.getByText('1 admis sans tarif')).toBeVisible();
    await expect(page.getByText('Non rapproché (potentiel)')).toBeVisible();
    await expect(page.getByRole('link', { name: /V-001/ })).toBeVisible();
    // Sans tarif : jamais de montant invente.
    await expect(page.getByRole('row', { name: /V-002/ })).toContainText('sans tarif');
    await expect(page.getByRole('row', { name: /V-002/ })).toContainText('—');
  });

  test("tarif non lisible (droits sans le module contrats) : jamais affiche comme « sans tarif »", async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Mine de Sangaredi' }],
      v_revenu_admis: [{ site_id: SITE_MINE, jour: '2026-12-01', shift_id: null, devise: null, voyages: 2, voyages_admis: 2,
        tonnes_admissibles: 80, revenu_admis: null, voyages_admis_sans_tarif: 0, voyages_admis_tarif_non_lisible: 2, tarif_lisible: false }],
      v_manque_a_gagner: [
        { trip_id: 't3', reference: 'V-003', jour: '2026-12-01', site_id: SITE_MINE, shift_id: null, devise: null, motif: 'ecart_tonnage', motif_decision: null,
          net_cbg_tonnes: 42, tonnes_admissibles: 40, tonnes_non_admises: 2, prix_tonne: null, potentiel: null, revenu_admis: null, manque_a_gagner: null, tarif_lisible: false },
      ],
    });
    await autoriser(page);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/finance/manque-a-gagner');
    await expect(page.getByText('2 admis, tarif non lisible')).toBeVisible();
    await expect(page.getByText(/admis sans tarif/)).toHaveCount(0);
    await expect(page.getByRole('row', { name: /V-003/ })).toContainText('non lisible');
    await expect(page.getByRole('row', { name: /V-003/ })).not.toContainText('sans tarif');
  });
});

test('Tarifs et coûts affiche le tarif applicable et conserve les versions précédentes', async ({ page }) => {
  await simulerApi(page, {
    profiles: PROFIL,
    contrats: [{ id: 'c-r4', reference: 'CBG-R4', nature: 'client', contrepartie: 'CBG', devise: 'GNF', statut: 'actif' }],
    contrat_versions: [
      { id: 'v1', contrat_id: 'c-r4', numero: 1, date_effet: '2020-01-01' },
      { id: 'v2', contrat_id: 'c-r4', numero: 2, date_effet: '2021-01-01' },
    ],
    contrat_tarifs: [
      { id: 't1', version_id: 'v1', libelle: 'Ancien tarif', prix: 100, unite: 't', ordre: 1 },
      { id: 't2', version_id: 'v2', libelle: 'Tarif actuel', prix: 125, unite: 't', ordre: 1 },
    ],
  });
  await autoriser(page);
  await page.goto('/finance/tarifs-couts');
  await expect(page.getByRole('heading', { name: 'Tarifs et coûts' })).toBeVisible();
  await expect(page.getByText('125 GNF / t')).toBeVisible();
  await expect(page.getByText('Ancien tarif')).toHaveCount(0);
  await page.getByLabel('Afficher l’historique et les versions à venir').check();
  await expect(page.getByText('Ancien tarif')).toBeVisible();
  await expect(page.getByRole('link', { name: 'Modifier par avenant' })).toHaveCount(1);
});
