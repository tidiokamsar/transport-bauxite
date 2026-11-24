import { expect, test, type Page } from '@playwright/test';
import { aujourdhuiA, ilYa, PROFIL, repondre, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Etapes de rotation declarees par la tablette (D-213) avec l'API simulee : file
// du bureau dans Mes validations et sur la fiche du voyage, confirmation en un
// clic (confirmer_etape_voyage), rejet avec motif (rejeter_etape_voyage),
// ecarts signales, refus du serveur rendu tel quel. Le voyage n'avance que par
// le serveur ; l'ecran n'ecrit rien d'autre.

const JOUR = aujourdhuiA(6).slice(0, 10);

const etape = (id: string, etapeCode: string, extra: Record<string, unknown> = {}) => ({
  id, trip_id: 't1', trip_reference: 'VYG-TAB-001', etat_voyage: 'ASSIGNED', etape: etapeCode, etat_depuis: 'ASSIGNED',
  confirmable: true, precedentes_en_attente: 0, vehicle_id: 'v1', immatriculation: 'RC-2001', driver_id: 'c1', chauffeur_nom: 'Mamadou Test',
  chauffeur_voyage_id: 'c1', capture_le: ilYa(20), recu_le: ilYa(19), latitude: 10.12345, longitude: -13.54321, precision_m: 8,
  position_capture_le: ilYa(20), position_fournie: true, description: null, incoherences: [], appareil_identifiant: 'TAB-01', site_nom: 'Mine',
  ...extra,
});

const ETAPES = [
  etape('e1', 'AT_LOADING'),
  etape('e2', 'LOADING', { etat_depuis: 'AT_LOADING', confirmable: false, precedentes_en_attente: 1, capture_le: ilYa(120), recu_le: ilYa(10),
    position_fournie: false, latitude: null, longitude: null, precision_m: null, position_capture_le: null }),
];

const capturer = async (page: Page, fonction: string, reponse: unknown = null) => {
  const corps: Record<string, unknown>[] = [];
  await page.route(`**/rest/v1/rpc/${fonction}`, (route) => {
    corps.push(route.request().postDataJSON());
    return repondre(route, reponse);
  });
  return corps;
};

const aller = async (page: Page, adresse: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto(`/${adresse}`);
};

test.describe('Etapes declarees par la tablette (D-213)', () => {
  test('mes validations : file, ecarts, confirmation en un clic', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [], v_etapes_voyage_a_confirmer: ETAPES });
    await capturer(page, 'mes_validations', []);
    const confirmes = await capturer(page, 'confirmer_etape_voyage', 'te-1');
    await aller(page, '#/mes-validations');
    const file = page.getByRole('list', { name: 'Étapes déclarées à confirmer' });
    await expect(page.getByRole('heading', { name: /Étapes déclarées par le chauffeur \(2\)/ })).toBeVisible();
    await expect(file).toContainText('Arrivé au chargement');
    await expect(file).toContainText('Camion RC-2001');
    await expect(file).toContainText('10.12345, -13.54321 ± 8 m');
    // Ecarts : ordre, envoi tardif, absence de position.
    const ecarts = page.getByRole('list', { name: 'Écarts Début du chargement' });
    await expect(ecarts).toContainText("Confirmer ou rejeter d'abord 1 étape(s) précédente(s)");
    await expect(ecarts).toContainText('min après la déclaration (envoi hors ligne)');
    await expect(ecarts).toContainText('Sans position de la tablette');
    await expect(page.getByRole('button', { name: 'Confirmer Début du chargement VYG-TAB-001' })).toBeDisabled();
    await page.getByRole('button', { name: 'Confirmer Arrivé au chargement VYG-TAB-001' }).click();
    await expect.poll(() => confirmes.length).toBe(1);
    expect(confirmes[0]).toEqual({ p_id: 'e1' });
    await expect(page.getByRole('status').filter({ hasText: 'confirmée pour VYG-TAB-001' })).toBeVisible();
    await expect(file.getByRole('link', { name: 'VYG-TAB-001' }).first()).toHaveAttribute('href', /t1/);
  });

  test('rejet avec motif obligatoire ; refus du serveur affiche', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [], v_etapes_voyage_a_confirmer: ETAPES });
    await capturer(page, 'mes_validations', []);
    const rejets = await capturer(page, 'rejeter_etape_voyage');
    await page.route('**/rest/v1/rpc/confirmer_etape_voyage', (route) => route.fulfill({ status: 400, contentType: 'application/json',
      body: JSON.stringify({ code: '22023', message: "Le voyage est a l'etat AT_LOADING : l'etape AT_LOADING ne peut pas etre confirmee" }) }));
    await aller(page, '#/mes-validations');
    await page.getByRole('button', { name: 'Confirmer Arrivé au chargement VYG-TAB-001' }).click();
    await expect(page.getByRole('alert').filter({ hasText: 'Confirmation refusée' })).toContainText("ne peut pas etre confirmee");

    await page.getByRole('button', { name: 'Rejeter Début du chargement VYG-TAB-001' }).click();
    const motif = page.getByRole('textbox', { name: 'Motif du rejet Début du chargement' });
    const valider = page.getByRole('button', { name: 'Confirmer le rejet' });
    await motif.fill('non');
    await expect(valider).toBeDisabled();
    await motif.fill('Chargeuse en panne, pas encore chargé');
    await valider.click();
    await expect.poll(() => rejets.length).toBe(1);
    expect(rejets[0]).toEqual({ p_id: 'e2', p_motif: 'Chargeuse en panne, pas encore chargé' });
    await expect(page.getByRole('status').filter({ hasText: 'rejetée ; le voyage ne change pas' })).toBeVisible();
  });

  test('fiche du voyage : etapes declarees du seul voyage, confirmation', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      sites: [{ id: SITE_MINE, name: 'Mine Nimba', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt CBG', type: 'depot' }],
      vehicles: [{ id: 'v1', registration: 'RC-2001', vehicle_type: 'tipper', status: 'active' }],
      drivers: [{ id: 'c1', name: 'Mamadou Test', status: 'active' }],
      trips: [{ id: 't1', reference: 'VYG-TAB-001', planned_date: JOUR, vehicle_id: 'v1', driver_id: 'c1', loader_vehicle_id: null,
        departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, shift_id: null, etat: 'ASSIGNED', etat_modifie_le: aujourdhuiA(6),
        net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null, actual_departure_time: null,
        actual_arrival_time: null, notes: null, shift_sequence: 1, estimated_distance_km: 40 }],
      v_journal_voyage: [],
      v_etapes_voyage_a_confirmer: [...ETAPES, etape('e9', 'AT_LOADING', { trip_id: 't9', trip_reference: 'VYG-AUTRE' })],
    });
    await capturer(page, 'controles_voyage', []);
    const confirmes = await capturer(page, 'confirmer_etape_voyage', 'te-1');
    await aller(page, '#/trips/t1');
    const file = page.getByRole('list', { name: 'Étapes déclarées à confirmer' });
    await expect(file).toBeVisible();
    await expect(file).not.toContainText('VYG-AUTRE');
    await expect(file.getByRole('listitem').filter({ hasText: 'Arrivé au chargement' }).first()).toBeVisible();
    await page.getByRole('button', { name: 'Confirmer Arrivé au chargement VYG-TAB-001' }).click();
    await expect.poll(() => confirmes.length).toBe(1);
    expect(confirmes[0]).toEqual({ p_id: 'e1' });
  });
});
