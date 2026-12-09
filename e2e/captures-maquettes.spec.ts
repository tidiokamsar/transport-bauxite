import { test } from '@playwright/test';
import { aujourdhuiA, PROFIL, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Captures de comparaison avec les maquettes du proprietaire (D-286). Jeu de
// test fictif de l'API simulee (aucune donnee reelle). Ne s'execute que si
// CAPTURES_MAQUETTES designe un dossier de sortie ; ECRANS_MAQUETTES
// (adresses separees par des virgules) restreint la liste.

const DOSSIER = process.env.CAPTURES_MAQUETTES ?? '';

const voyage = (id: string, reference: string, etat: string, extra: Record<string, unknown> = {}) => ({
  id, reference, planned_date: aujourdhuiA(6).slice(0, 10), vehicle_id: 'v1', driver_id: 'c1', loader_vehicle_id: 'l1',
  departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, shift_id: 's1', etat, etat_modifie_le: aujourdhuiA(7),
  net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null,
  actual_departure_time: null, actual_arrival_time: null, notes: null, ...extra,
});

const JEU = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine (test)', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt (test)', type: 'depot' }],
  vehicles: [
    { id: 'v1', registration: 'TEST-1001', vehicle_type: 'tipper', status: 'active' },
    { id: 'v2', registration: 'TEST-1002', vehicle_type: 'tipper', status: 'active' },
    { id: 'l1', registration: 'TEST-CH-01', vehicle_type: 'loader', status: 'active' },
  ],
  drivers: [{ id: 'c1', name: 'Agent Test 1', status: 'active' }, { id: 'c2', name: 'Agent Test 2', status: 'active' }],
  work_shifts: [{ id: 's1', name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  trips: [
    voyage('t1', 'VYG-TEST-001', 'ACCEPTED', { accepted_tonnage: 40.5 }),
    voyage('t2', 'VYG-TEST-002', 'DELIVERED'),
    voyage('t3', 'VYG-TEST-003', 'IN_TRANSIT', { vehicle_id: 'v2', driver_id: 'c2' }),
    voyage('t4', 'VYG-TEST-004', 'LOADING', { vehicle_id: 'v2', driver_id: 'c2' }),
  ],
};

const DEFAUT = [
  '/', '/#/centre-pilotage', '/#/trips', '/#/dispatch', '/#/planification', '/#/postes', '/#/kilometrage', '/#/tickets-cbg',
  '/#/cycles', '/#/reports', '/#/tco-analysis', '/#/mes-validations', '/#/costs', '/#/immobilisations', '/#/tires', '/#/fuel',
  '/#/reconciliation', '/#/invoices', '/#/vehicles',
];
const ECRANS = (process.env.ECRANS_MAQUETTES ? process.env.ECRANS_MAQUETTES.split(',') : DEFAUT).map((s) => s.trim()).filter(Boolean);

test.describe('Captures de comparaison aux maquettes', () => {
  test.skip(!DOSSIER, 'CAPTURES_MAQUETTES=<dossier> pour produire les captures');
  for (const adresse of ECRANS) {
    test(`capture ${adresse}`, async ({ page }) => {
      await page.setViewportSize({ width: 1600, height: 1000 });
      await simulerApi(page, JEU);
      await page.goto(adresse);
      await page.waitForTimeout(2500);
      const nom = adresse.replace(/[^a-z0-9-]+/gi, '_').replace(/^_+|_+$/g, '') || 'accueil';
      await page.screenshot({ path: `${DOSSIER}/${nom}.png`, fullPage: false });
    });
  }
});
