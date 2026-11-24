import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_DEPOT, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Captures avant / apres de l'ergonomie web (D-252), en 1440 px, dans
// docs/transformation-directrice-sigtb/livraisons/captures-ergonomie/.
// Jeu de test fictif de l'API simulee (aucune donnee reelle). Ne s'execute
// que si CAPTURES_ERGONOMIE vaut « avant » ou « apres » : le passage e2e
// complet ne reecrit pas les images.

const PHASE = process.env.CAPTURES_ERGONOMIE ?? '';
const DOSSIER = 'docs/transformation-directrice-sigtb/livraisons/captures-ergonomie';

const site = (id: string, name: string, type: string, actif: boolean) => ({
  id, name, type, organisation_id: null, address: null, city: 'Ville de test', country: 'Guinée', latitude: null, longitude: null,
  contact_name: null, contact_phone: null, contact_email: null, capacity: null, is_active: actif, responsable_id: null, notes: null,
});
const jour = new Date().toISOString().slice(0, 10);
const VOYAGES = [
  { id: 't1', reference: 'V-TEST-1', planned_date: jour, etat: 'DELIVERED', vehicle_id: 'v1', departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT },
  { id: 't2', reference: 'V-TEST-2', planned_date: jour, etat: 'DELIVERED', vehicle_id: 'v1', departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT },
];
const JEU = {
  profiles: PROFIL,
  sites: [site(SITE_MINE, 'Mine (site de test)', 'mine', true), site(SITE_DEPOT, 'Dépôt (site de test)', 'depot', true), site('s3', 'Port (site de test)', 'port', false)],
  affectations_sites: [], journal_affectations_sites: [], trips: [], drivers: [],
  vehicles: [{ id: 'v1', registration: 'TEST-01' }],
  v_releves_compteur: [
    { id: 'r1', trip_id: 't1', moment: 'depart_charge', valeur_km: 10000, releve_le: `${jour}T06:00:00Z`, saisi_par: 'autre' },
    { id: 'r2', trip_id: 't1', moment: 'arrivee_depot', valeur_km: 10052, releve_le: `${jour}T08:00:00Z`, saisi_par: 'autre' },
  ],
  v_distances_voyage: [],
  distances_reference: [{ id: 'd1', site_depart_id: SITE_MINE, site_arrivee_id: SITE_DEPOT, distance_km: 52, source: 'Relevé de test' }],
  carbon_emissions: [], sustainability_kpis: [], environmental_incidents: [], waste_management: [],
};

const ECRANS: { nom: string; adresse: string; attendu: (p: Page) => ReturnType<Page['getByRole']>; sombre?: boolean }[] = [
  { nom: 'liste-sites', adresse: '/admin/sites', attendu: (p) => p.getByRole('button', { name: 'Fiche Mine (site de test)' }) },
  { nom: 'kilometrage', adresse: '/operations/kilometrage', attendu: (p) => p.getByText('V-TEST-1').first() },
  { nom: 'actions-rapides', adresse: '/actions-rapides', attendu: (p) => p.getByRole('heading', { name: /Actions rapides/ }) },
  { nom: 'environnement', adresse: '/non-repris/environnement', attendu: (p) => p.getByText('Écran non repris') },
  { nom: 'liste-sites-sombre', adresse: '/admin/sites', attendu: (p) => p.getByRole('button', { name: 'Fiche Mine (site de test)' }), sombre: true },
];

test.describe('Captures de l\'ergonomie web', () => {
  test.skip(PHASE !== 'avant' && PHASE !== 'apres', 'CAPTURES_ERGONOMIE=avant|apres pour produire les captures');
  for (const e of ECRANS) {
    test(`${e.nom}`, async ({ page }) => {
      test.skip(Boolean(e.sombre) && PHASE === 'avant', 'mode sombre absent avant D-252');
      await page.setViewportSize({ width: 1440, height: 900 });
      await page.emulateMedia({ colorScheme: e.sombre ? 'dark' : 'light' });
      await simulerApi(page, JEU);
      await page.route('**/rest/v1/trips*', (route) =>
        route.request().url().includes('planned_date=gte') ? repondre(route, VOYAGES, '0-1/2') : route.fallback());
      await page.goto(e.adresse);
      await expect(e.attendu(page)).toBeVisible();
      await page.waitForTimeout(500);
      await page.screenshot({ path: `${DOSSIER}/${PHASE}-${e.nom}-1440.png` });
    });
  }
});
