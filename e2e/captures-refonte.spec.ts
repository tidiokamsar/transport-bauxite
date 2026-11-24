import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi } from './api-simulee';

// Captures avant / apres de la refonte visuelle (D-222 proposee), en 1440 et
// 768 px, dans docs/transformation-directrice-sigtb/livraisons/captures-refonte/.
// Jeu de test fictif de l'API simulee (aucune donnee reelle). Ne s'execute
// que si CAPTURES_REFONTE vaut « avant » ou « apres » : le passage e2e
// complet ne reecrit pas les images.

const PHASE = process.env.CAPTURES_REFONTE ?? '';
const DOSSIER = 'docs/transformation-directrice-sigtb/livraisons/captures-refonte';

const SITES = [
  { id: 's1', name: 'Mine (site de test)', type: 'mine', organisation_id: null, address: null, city: 'Ville de test', country: 'Guinée', latitude: null, longitude: null,
    contact_name: null, contact_phone: null, contact_email: null, capacity: null, is_active: true, responsable_id: null, notes: null },
  { id: 's2', name: 'Port (site de test)', type: 'port', organisation_id: null, address: null, city: 'Ville de test', country: 'Guinée', latitude: null, longitude: null,
    contact_name: null, contact_phone: null, contact_email: null, capacity: null, is_active: false, responsable_id: null, notes: null },
];
const base = {
  brand_model: 'Modèle de test', year: 2022, vehicle_type: 'tipper', capacity_tonnes: 40, chassis_number: null, site_id: null,
  insurance_expiry: null, technical_inspection_expiry: null, exploitant: null, transporteur: null, statut_admin: null,
  statut_admin_depuis: null, statut_admin_motif: null, voyage_en_cours: null, propriete: null, proprietaire: null, contrat_id: null, contrat_reference: null,
};
const VEHICULES = Array.from({ length: 8 }, (_, i) => ({
  ...base, id: `v${i + 1}`, registration: `TEST-0${i + 1}`, status: i === 2 ? 'immobilized' : 'active',
  statut_operationnel: i === 2 ? 'suspendu' : 'disponible',
}));
const JEU = { profiles: PROFIL, sites: SITES, affectations_sites: [], journal_affectations_sites: [], vehicles: [], trips: [], v_vehicules: VEHICULES };

const FORMATS = [
  { nom: '1440', largeur: 1440, hauteur: 900 },
  { nom: '768', largeur: 768, hauteur: 1024 },
];

const ECRANS: { nom: string; adresse: string; attendu: (p: Page) => ReturnType<Page['getByRole']>; menu?: boolean; connecte?: boolean }[] = [
  { nom: 'connexion', adresse: '/', attendu: (p) => p.getByRole('button', { name: /Se connecter/ }).first(), connecte: false },
  { nom: 'tableau-de-bord', adresse: '/', attendu: (p) => p.getByRole('heading', { name: 'Bonjour, Aminata' }) },
  { nom: 'liste-sites', adresse: '/#/sites', attendu: (p) => p.getByRole('heading', { name: 'Sites', level: 1 }) },
  { nom: 'liste-camions', adresse: '/flotte/camions', attendu: (p) => p.getByText('TEST-01').first() },
  { nom: 'fiche-site', adresse: '/#/sites/s1', attendu: (p) => p.getByRole('tab', { name: /Informations/ }) },
  { nom: 'formulaire-site', adresse: '/#/sites/nouveau', attendu: (p) => p.getByRole('button', { name: /Enregistrer|Créer/ }).last() },
  { nom: 'menu-ouvert', adresse: '/#/sites', attendu: (p) => p.getByRole('heading', { name: 'Sites', level: 1 }), menu: true },
];

test.describe('Captures de la refonte visuelle', () => {
  test.skip(PHASE !== 'avant' && PHASE !== 'apres', 'CAPTURES_REFONTE=avant|apres pour produire les captures');
  for (const f of FORMATS) {
    for (const e of ECRANS) {
      if (e.menu && f.largeur >= 1024) continue;
      test(`${e.nom} en ${f.largeur} px`, async ({ page }) => {
        await page.setViewportSize({ width: f.largeur, height: f.hauteur });
        if (e.connecte === false) {
          await page.route('**/auth/v1/**', (r) => r.fulfill({ status: 401, contentType: 'application/json', body: '{}' }));
          await page.route('**/rest/v1/**', (r) => r.fulfill({ status: 200, contentType: 'application/json', body: '[]' }));
        } else {
          await simulerApi(page, JEU);
        }
        await page.goto(e.adresse);
        await expect(e.attendu(page)).toBeVisible();
        if (e.menu) {
          await page.getByRole('button', { name: /Ouvrir le menu/ }).click();
          await page.waitForTimeout(400);
        }
        await page.waitForTimeout(600);
        await page.screenshot({ path: `${DOSSIER}/${PHASE}-${e.nom}-${f.nom}.png` });
      });
    }
  }
});
