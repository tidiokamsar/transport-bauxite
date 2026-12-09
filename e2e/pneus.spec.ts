import { expect, test } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Cycle de vie des pneus (D-052, espaces du module D-091) avec l'API
// simulee : registre sans donnees inventees, montage par la seule fiche FPM
// (D-180), reforme motivee par reformer_pneu. L'ancienne annulation d'une
// operation depuis l'historique n'existe plus : une erreur se corrige par une
// operation tracee (correction motivee) ou se constate sur une fiche FPM.

const base = {
  brand: 'Michelin', model: 'X Works', dimension: '315/80 R22.5', purchase_price: null, retread_count: 0, max_retreads: null, cout_total: null,
  numero_serie: null, sans_numero_serie: false, fournisseur_id: null, purchase_date: null, installation_date: null, last_inspection_date: null,
  notes: null, application: null, construction: null, profondeur_initiale_mm: null, garantie_mois: null, garantie_km: null, configuration_id: null,
};
const jeu = {
  profiles: PROFIL,
  v_pneus: [
    { ...base, id: 'p1', tire_number: 'PN-001', code_sigtb: 'PN-001', status: 'stored', vehicle_id: null, position: null, site_id: 's1', nb_montages: 0, km_parcourus: null, km_incomplet: false, cout_km: null, derniere_profondeur_mm: 16, profondeur_mesuree_le: '2026-11-10T08:00:00Z' },
    { ...base, id: 'p2', tire_number: 'PN-002', code_sigtb: 'PN-002', status: 'active', vehicle_id: 'v1', position: 'AV G', site_id: null, nb_montages: 1, km_parcourus: 12000, km_incomplet: false, cout_km: 150, derniere_profondeur_mm: 4, profondeur_mesuree_le: '2026-11-12T08:00:00Z' },
  ],
  // Aucune annulation de reception : la simulation ne filtre pas les requetes.
  pneus_operations: [], pneus_propositions_immobilisation: [], pneus_interventions: [], v_pneus_positions_engins: [], alerts: [],
  vehicles: [{ id: 'v1', registration: 'CAM-01', brand_model: null, site_id: null, status: 'active' }],
  sites: [{ id: 's1', name: 'Dépôt Nimba' }],
};

test.describe('Pneus', () => {
  test('registre, montage par la fiche FPM et reforme motivee', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['monter_pneu', 'reformer_pneu']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'ok'); });
    }
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/tires?espace=tableau');
    await expect(page.getByRole('heading', { name: 'État des pneus du parc' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Évolution des dépenses de pneus' })).toBeVisible();
    await page.screenshot({ path: 'test-results/pneus-tableau.png', fullPage: true });
    await page.goto('/#/tires?espace=registre');
    await expect(page.getByRole('heading', { name: 'Registre des pneus' })).toBeVisible();
    const monte = page.getByRole('row').filter({ hasText: 'PN-002' });
    await expect(monte).toContainText('Monté');
    await expect(monte).toContainText('CAM-01 · AV G');
    await expect(monte).toContainText('4 mm');
    await expect(page.getByRole('row').filter({ hasText: 'PN-001' })).toContainText('En stock');

    // D-180 : montage par la seule fiche FPM ; l'ancienne page d'action renvoie vers la fiche.
    await page.goto('/#/tires/p1/monter');
    await expect(page.getByRole('form', { name: 'Monter un pneu' })).toHaveCount(0);
    await expect(page.getByRole('heading', { name: 'Monter un pneu' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer une fiche de mouvement de pneu (FPM)' })).toHaveAttribute('href', /\/flotte\/pneus\/fiche\/imprimer\?fiche=fpm/);
    await expect(page.getByRole('link', { name: 'Saisir une fiche' })).toHaveAttribute('href', '/flotte/pneus/fiche/saisir');
    await page.goto('/#/tires/p1');
    await expect(page.getByRole('link', { name: 'Monter', exact: true })).toHaveCount(0);
    expect(appels).toHaveLength(0);

    // Reforme : motif exige, definitive, envoyee a reformer_pneu.
    await page.goto('/#/tires/p1/reformer');
    const r = page.getByRole('form', { name: 'Réformer PN-001' });
    const confirmer = r.getByRole('button', { name: 'Réformer' });
    await expect(confirmer).toBeDisabled();
    await r.getByLabel('Motif *').fill('Carcasse coupée');
    await confirmer.click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fonction: 'reformer_pneu', corps: { p_tire: 'p1', p_motif: 'Carcasse coupée' } });
  });
});
