import { expect, test, type Page } from '@playwright/test';
import { aujourdhuiA, PROFIL, repondre, simulerApi, SITE_DEPOT, SITE_MINE, menuLateral } from './api-simulee';

// Voyages & Rotations (CDC 12) avec l'API simulee : liste du jour par phase,
// fiche du voyage, transition par la fonction serveur avancer_voyage (sans
// pesee au depart, D-142) et
// creation par creer_voyage. Le serveur reste juge ; ici on verifie que
// l'ecran envoie ce qui a ete saisi, sans valeur ajoutee.

const ouvrirVoyages = async (page: Page) => {
  await page.goto('/');
  await menuLateral(page, 'Voyages & Rotations');
  await expect(page.getByRole('heading', { name: 'Voyages & Rotations' })).toBeVisible();
};

const REFERENTIEL = {
  profiles: PROFIL,
  sites: [
    { id: SITE_MINE, name: 'Mine Nimba', type: 'mine' },
    { id: SITE_DEPOT, name: 'Dépôt', type: 'depot' },
  ],
  vehicles: [
    { id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active' },
    { id: 'v2', registration: 'RC-1002', vehicle_type: 'tipper', status: 'active' },
    { id: 'l1', registration: 'CAT-980L-01', vehicle_type: 'loader', status: 'active' },
  ],
  drivers: [
    { id: 'c1', name: 'Mamadou Test', status: 'active' },
    { id: 'c2', name: 'Fatou Test', status: 'active' },
  ],
  work_shifts: [{ id: 's1', name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
};

const voyage = (id: string, reference: string, etat: string, extra: Record<string, unknown> = {}) => ({
  id,
  reference,
  planned_date: aujourdhuiA(6).slice(0, 10),
  vehicle_id: 'v1',
  driver_id: 'c1',
  loader_vehicle_id: 'l1',
  departure_site_id: SITE_MINE,
  arrival_site_id: SITE_DEPOT,
  shift_id: 's1',
  etat,
  etat_modifie_le: aujourdhuiA(7),
  net_weight: null,
  load_weight: null,
  net_weight_reception: null,
  accepted_tonnage: null,
  actual_departure_time: null,
  actual_arrival_time: null,
  notes: null,
  ...extra,
});

test.describe('Voyages & Rotations', () => {
  test('statut administratif calcule (lot T3) : colonne, motifs et filtre porte par l\'adresse', async ({ page }) => {
    await simulerApi(page, {
      ...REFERENTIEL,
      trips: [
        voyage('t1', 'VYG-T3-001', 'DELIVERED'),
        voyage('t2', 'VYG-T3-002', 'ACCEPTED', { vehicle_id: 'v2', driver_id: 'c2', accepted_tonnage: 40 }),
      ],
      v_rotations_statut: [
        { trip_id: 't1', statut_administratif: 'incomplete', pieces_manquantes: ['FR non validée', 'Ticket CBG absent'], controles_ouverts: [], cloture_possible: false },
        { trip_id: 't2', statut_administratif: 'validee', pieces_manquantes: [], controles_ouverts: [], cloture_possible: false },
      ],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await ouvrirVoyages(page);
    // R7-2 : le registre complet est l'onglet « Voyages » du centre de suivi.
    await page.getByRole('tab', { name: 'Voyages', exact: true }).click();
    await expect(page.getByRole('cell', { name: /Incomplète/ })).toContainText('FR non validée · Ticket CBG absent');
    await page.getByLabel('Statut administratif').selectOption('validee');
    await expect(page).toHaveURL(/statut=validee/);
    await expect(page.getByText('VYG-T3-002')).toBeVisible();
    await expect(page.getByText('VYG-T3-001')).toHaveCount(0);
  });

  test('aucun voyage : message explicite, aucun chiffre invente', async ({ page }) => {
    await simulerApi(page, REFERENTIEL);
    await ouvrirVoyages(page);
    await expect(page.getByText('Aucun voyage prévu à cette date pour ce périmètre.')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Exporter' })).toBeDisabled();
  });

  test('liste par phase, fiche, et depart envoye au serveur sans pesee KOGON', async ({ page }) => {
    await simulerApi(page, {
      ...REFERENTIEL,
      trips: [
        voyage('t1', 'VYG-261110-001', 'LOADED'),
        voyage('t2', 'VYG-261110-002', 'ACCEPTED', { vehicle_id: 'v2', driver_id: 'c2', net_weight: 40.7, accepted_tonnage: 40 }),
        // D-148 : le tonnage affiche est l'accepte, sinon le recu CBG ; jamais le poids KOGON.
        voyage('t3', 'VYG-261110-003', 'IN_TRANSIT', { net_weight: 39, net_weight_reception: 41.2 }),
      ],
      trip_events: [
        { id: 'e1', etat_avant: null, etat_apres: 'ASSIGNED', survenu_le: aujourdhuiA(5), enregistre_le: aujourdhuiA(5), origine: 'declare', note: null, donnees: {} },
        { id: 'e2', etat_avant: 'LOADING', etat_apres: 'LOADED', survenu_le: aujourdhuiA(6), enregistre_le: aujourdhuiA(6), origine: 'declare', note: null, donnees: {} },
      ],
    });
    let corps: Record<string, unknown> | null = null;
    await page.route('**/rest/v1/rpc/avancer_voyage', (route) => {
      corps = route.request().postDataJSON();
      return repondre(route, null);
    });

    await page.setViewportSize({ width: 1600, height: 1100 });
    await ouvrirVoyages(page);
    await expect(page.getByText('VYG-261110-001')).toBeVisible();
    await expect(page.getByText('40 t')).toBeVisible();
    await expect(page.getByText('41,2 t')).toBeVisible();
    await page.screenshot({ path: 'test-results/voyages-liste.png', fullPage: true });

    await page.getByText('VYG-261110-001').click();
    const fiche = page.getByRole('article', { name: 'Fiche VYG-261110-001' });
    await expect(fiche).toContainText('Mine Nimba → Dépôt');
    await expect(fiche).toContainText('CAT-980L-01');
    await fiche.getByRole('tab', { name: /^Chronologie/ }).click();
    await expect(fiche.getByRole('region', { name: 'Événements' })).toBeVisible();
    await fiche.getByRole('tab', { name: /^Synthèse/ }).click();
    // D-142 : la pesee au depart est retiree (KOGON ne pese pas) ; l'etape suivante est le depart.
    const etape = fiche.getByRole('region', { name: 'Étape suivante' });
    await expect(etape.getByRole('link', { name: 'Pesée au départ' })).toHaveCount(0);
    await etape.getByRole('link', { name: 'Départ' }).click();
    const form = page.getByRole('form', { name: /Départ/ });
    await expect(form).toContainText('non pesé');
    await expect(form.getByLabel('Poids brut (t)')).toHaveCount(0);
    await page.screenshot({ path: 'test-results/voyages-fiche.png' });
    await form.getByRole('button', { name: /Enregistrer : En route/ }).click();

    await expect.poll(() => corps).not.toBeNull();
    expect(corps).toMatchObject({ p_trip_id: 't1', p_etat: 'IN_TRANSIT', p_donnees: {}, p_note: null });
  });

  test('un refus du serveur est affiche tel quel', async ({ page }) => {
    await simulerApi(page, { ...REFERENTIEL, trips: [voyage('t1', 'VYG-261110-001', 'DELIVERED')] });
    await page.route('**/rest/v1/rpc/avancer_voyage', (route) =>
      route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ code: 'P0001', message: 'Motif obligatoire pour ce changement d\'état.' }) }),
    );
    await ouvrirVoyages(page);
    await page.getByText('VYG-261110-001').click();
    await page.getByRole('link', { name: 'Contester' }).click();
    const form = page.getByRole('form', { name: /Contester/ });
    await expect(form.getByRole('button', { name: /Enregistrer : En litige/ })).toBeDisabled();
    await form.getByLabel('Motif *').fill('Tonnage contesté par CBG');
    await form.getByRole('button', { name: /Enregistrer : En litige/ }).click();
    await expect(form.getByText(/Motif obligatoire pour ce changement/)).toBeVisible();
  });

  test('creation d\'un voyage par creer_voyage', async ({ page }) => {
    await simulerApi(page, REFERENTIEL);
    let corps: Record<string, unknown> | null = null;
    await page.route('**/rest/v1/rpc/creer_voyage', (route) => {
      corps = route.request().postDataJSON();
      return repondre(route, 'nouveau-voyage');
    });
    await ouvrirVoyages(page);
    await page.getByRole('button', { name: 'Nouveau voyage' }).click();
    // Page dediee du lot T4, formulaire PageFormulaire (lot T4 restes).
    await expect(page).toHaveURL(/\/operations\/voyages\/nouveau/);
    const fenetre = page.getByRole('form', { name: 'Nouveau voyage' });
    await fenetre.getByLabel('Origine *').selectOption({ label: 'Mine Nimba' });
    await fenetre.getByLabel('Destination *').selectOption({ label: 'Dépôt' });
    await fenetre.getByLabel('Camion').selectOption({ label: 'RC-1002' });
    await fenetre.getByLabel('Chauffeur').selectOption({ label: 'Fatou Test' });
    await expect(fenetre.getByLabel('Chargeuse ou pelle').locator('option')).toHaveText(['Non précisée', 'CAT-980L-01']);
    await fenetre.getByRole('button', { name: 'Créer le voyage' }).click();
    await expect.poll(() => corps).not.toBeNull();
    expect(corps).toMatchObject({
      p_departure_site_id: SITE_MINE,
      p_arrival_site_id: SITE_DEPOT,
      p_vehicle_id: 'v2',
      p_driver_id: 'c2',
      p_loader_vehicle_id: null,
      p_shift_id: null,
    });
  });

  test('centre de suivi (R7-2) : vue d\'ensemble, chaine des tonnages separee, onglets rotations, tickets et controles', async ({ page }) => {
    await simulerApi(page, {
      ...REFERENTIEL,
      trips: [
        voyage('t1', 'VYG-R72-001', 'ACCEPTED', { shift_sequence: 1, accepted_tonnage: 40.5 }),
        voyage('t2', 'VYG-R72-002', 'DELIVERED', { shift_sequence: 2, etat_modifie_le: aujourdhuiA(8) }),
        voyage('t3', 'VYG-R72-003', 'IN_TRANSIT', { vehicle_id: 'v2', driver_id: 'c2', shift_sequence: 1 }),
        voyage('t4', 'VYG-R72-004', 'INTERRUPTED', { vehicle_id: 'v2', driver_id: 'c2', shift_sequence: 2, notes: 'Panne moteur' }),
        // Livre, releve CBG pas encore recu : seul le ticket saisi par l'agent KOGON existe.
        voyage('t5', 'VYG-R72-005', 'DELIVERED', { vehicle_id: 'v2', driver_id: 'c2', shift_sequence: 3 }),
      ],
      v_tickets_pesee_cbg_effectifs: [{ trip_id: 't5', ticket: 'K-5', net: 38, cree_le: aujourdhuiA(9) }],
      v_rotations_statut: [
        { trip_id: 't1', statut_administratif: 'validee', pieces_manquantes: [], controles_ouverts: [], cloture_possible: false },
        { trip_id: 't2', statut_administratif: 'a_controler', pieces_manquantes: [], controles_ouverts: ['Anomalie de pesée ouverte'], cloture_possible: false },
      ],
      v_releves_terrain_kogon_effectifs: [
        { id: 'k1', trip_id: 't1', net: 41, brut: null, tare: null, saisi_le: aujourdhuiA(7) },
        { id: 'k2', trip_id: 't2', net: 39, brut: null, tare: null, saisi_le: aujourdhuiA(7) },
      ],
      v_rapprochements_pesee_courants: [
        { id: 'r1', trip_id: 't1', releve_id: 'R1', ligne_id: 'L1', ticket: 'CBG-1', net_cbg: 40.5, classes: ['concordant'], passe_le: aujourdhuiA(8) },
        { id: 'r2', trip_id: 't2', releve_id: 'R1', ligne_id: 'L2', ticket: 'CBG-2', net_cbg: 36, classes: ['ecart_poids'], passe_le: aujourdhuiA(8) },
      ],
      releves_cbg: [{ id: 'R1', statut: 'importe' }],
      v_tonnage_voyages: [
        { trip_id: 't1', tonnes_retenues: 40.5, tonnes_provisoires: null, source_tonnage: 'retenu : ligne de reconciliation facturable', retenu_lisible: true },
        { trip_id: 't2', tonnes_retenues: null, tonnes_provisoires: 36, source_tonnage: 'provisoire : releve officiel CBG rapproche, non reconcilie', retenu_lisible: true },
      ],
    });
    await page.setViewportSize({ width: 1600, height: 1400 });
    await ouvrirVoyages(page);
    await expect(page.getByRole('tab', { name: 'Vue d\'ensemble' })).toHaveAttribute('aria-selected', 'true');
    // Quatre tonnages distincts, chacun avec sa couverture ; jamais additionnes.
    await expect(page.getByTestId('chaine-declare')).toContainText('80');
    await expect(page.getByTestId('chaine-declare')).toContainText('2 voyages sur 3');
    // Net officiel : lignes du releve CBG seulement ; le ticket saisi par KOGON reste a part, provisoire.
    await expect(page.getByTestId('chaine-net-cbg')).toContainText('76,5');
    await expect(page.getByTestId('chaine-net-cbg')).toContainText('2 voyages sur 3');
    await expect(page.getByTestId('chaine-net-cbg')).toContainText('relevé CBG non reçu pour 1 voyage : 38 t au ticket saisi par KOGON, provisoire, non compté');
    await expect(page.getByTestId('chaine-rapproche')).toContainText('40,5');
    await expect(page.getByTestId('chaine-rapproche')).toContainText('1 voyage sur 3');
    await expect(page.getByTestId('chaine-admissible')).toContainText('40,5');
    await expect(page.getByTestId('chaine-non-rapproches')).toContainText('2');
    // Exceptions et controles ouverts ; aucune position inventee sans GPS.
    const alertes = page.getByRole('list', { name: 'Alertes et exceptions' });
    await expect(alertes).toContainText('VYG-R72-004');
    await expect(alertes).toContainText('Anomalie de pesée ouverte');
    await expect(page.getByText('Aucune position GPS récente lisible')).toBeVisible();
    await page.screenshot({ path: 'test-results/voyages-vue-ensemble.png', fullPage: true });

    await page.getByRole('tab', { name: 'Rotations' }).click();
    await expect(page).toHaveURL(/onglet=rotations/);
    const rc1001 = page.getByRole('region', { name: 'Rotations de RC-1001' });
    await expect(rc1001).toContainText('2 rotation(s), 2 livrée(s)');
    await expect(rc1001.getByRole('row').nth(1)).toContainText('VYG-R72-001');

    await page.getByRole('tab', { name: 'Tickets CBG' }).click();
    const tickets = page.getByRole('table', { name: 'Tickets CBG des voyages livrés' });
    await expect(tickets.getByRole('row', { name: /VYG-R72-002/ })).toContainText('Écart de poids');
    await expect(tickets.getByRole('row', { name: /VYG-R72-001/ })).toContainText('CBG-1');
    const t5 = tickets.getByRole('row', { name: /VYG-R72-005/ });
    await expect(t5).toContainText('K-5');
    await expect(t5).toContainText('Relevé CBG non reçu');
    await expect(t5).toContainText('ticket saisi : 38 t, provisoire');
    // Ligne ouvrable au clavier.
    await tickets.getByRole('row', { name: /VYG-R72-001/ }).focus();
    await page.keyboard.press('Enter');
    await expect(page).toHaveURL(/\/operations\/voyages\/t1/);
    await page.goBack();
    await expect(page).toHaveURL(/onglet=tickets/);

    await page.getByRole('tab', { name: 'Écarts et contrôles' }).click();
    const controles = page.getByRole('table', { name: 'Rotations à contrôler' });
    await expect(controles.getByRole('link', { name: 'Anomalies de pesée' })).toHaveAttribute('href', '/operations/pesee/anomalies');
    await expect(page.getByRole('table', { name: 'Exceptions du jour' })).toContainText('Panne moteur');
    await page.screenshot({ path: 'test-results/voyages-controles.png', fullPage: true });

    // Un filtre porte par l'adresse ouvre la liste des voyages.
    await page.goto('/operations/voyages?statut=validee');
    await expect(page.getByRole('tab', { name: 'Voyages', exact: true })).toHaveAttribute('aria-selected', 'true');
    await expect(page.getByLabel('Statut administratif')).toHaveValue('validee');
    // Effacer le filtre garde la liste (onglet Voyages), pas la vue d'ensemble.
    await page.getByLabel('Statut administratif').selectOption('');
    await expect(page.getByRole('tab', { name: 'Voyages', exact: true })).toHaveAttribute('aria-selected', 'true');
    // Onglets au clavier.
    await page.getByRole('tab', { name: 'Voyages', exact: true }).focus();
    await page.keyboard.press('ArrowRight');
    await expect(page.getByRole('tab', { name: 'Rotations' })).toHaveAttribute('aria-selected', 'true');
  });

  test('centre de suivi (R7-2) : une lecture en echec est signalee, jamais affichee comme zero voyage', async ({ page }) => {
    await simulerApi(page, { ...REFERENTIEL, trips: [] });
    await page.route('**/rest/v1/trips?*', (route) => route.fulfill({ status: 500, contentType: 'application/json', body: JSON.stringify({ message: 'panne simulee' }) }));
    await ouvrirVoyages(page);
    await expect(page.getByRole('alert').filter({ hasText: 'Voyages indisponibles' })).toBeVisible();
    await expect(page.getByText('Aucun voyage', { exact: true })).toHaveCount(0);
    await expect(page.getByText('Aucune exception ni rotation à contrôler')).toHaveCount(0);
  });
});
