import { expect, test } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Mes validations et notifications (D-056) avec l'API simulee : elements
// calcules par le serveur, compteur dans la barre, ouverture de l'ecran
// cible, notification marquee lue.

const ELEMENTS = [
  { categorie: 'Achats', objet: 'Bon de commande à approuver', reference: 'BC-2026-00009', detail: '70000 GNF', depuis: '2026-11-14T08:00:00Z', ecran: 'purchases' },
  { categorie: 'Paiements', objet: 'Paiement à contrôler a posteriori', reference: 'PAY-2026-00002', detail: 'Neemba · 300 USD', depuis: '2026-11-14T09:00:00Z', ecran: 'paiements' },
];

test.describe('Mes validations', () => {
  test('boite calculee, compteur, ouverture de l\'ecran cible, notification lue', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      notifications: [{ id: 'n1', notification_type: 'achat', title: 'Bon de commande BC-2026-00008 approuvé', message: 'Le bon peut être réceptionné.', read: false, created_at: '2026-11-14T10:00:00Z' }],
      purchase_orders: [],
    });
    const lues: unknown[] = [];
    await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, ELEMENTS));
    await page.route('**/rest/v1/rpc/marquer_notifications_lues', (route) => { lues.push(route.request().postDataJSON()); return repondre(route, 1); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    await page.getByRole('button', { name: '2 validations en attente' }).click();
    await expect(page.getByText('Bon de commande à approuver')).toBeVisible();
    await expect(page.getByText('Paiement à contrôler a posteriori')).toBeVisible();
    await page.getByRole('button', { name: 'Marquer comme lu Bon de commande BC-2026-00008 approuvé' }).click();
    await expect.poll(() => lues.length).toBe(1);
    expect(lues[0]).toMatchObject({ p_ids: ['n1'] });
    await page.getByRole('button', { name: 'Traiter Bon de commande à approuver BC-2026-00009' }).click();
    await expect(page.getByRole('heading', { name: 'Achats', exact: true })).toBeVisible();
  });
});

// Lot T3 : categories ajoutees (fiches, documents, pesee, kilometrage,
// reconciliation, ecarts FER, rotations a cloturer), role attendu, anciennete
// et lien vers la page d'action fournis par le serveur.
const ELEMENTS_T3 = [
  { categorie: 'Fiches', objet: 'Fiche à valider', reference: 'FR-T3-001', detail: 'FR · saisie le 20/11/2026 08:00', depuis: '2026-11-20T08:00:00Z',
    ecran: 'fiches', objet_id: 'f1', role_attendu: 'Écriture du module trips, autre personne que le saisisseur', lien: '#/fiches/f1', age_heures: 5 },
  { categorie: 'Documents', objet: 'Document à signer', reference: 'FACT-CBG-2026-00001', detail: 'Facture CBG · Signature du DG', depuis: '2026-11-19T08:00:00Z',
    ecran: 'reports', objet_id: 'd1', role_attendu: 'director', lien: '#/reports/d1', age_heures: 60 },
  { categorie: 'Pesée', objet: 'Tare de référence à valider', reference: 'RC-1001', detail: '20 t', depuis: '2026-11-18T08:00:00Z',
    ecran: 'vehicles', objet_id: 't1', role_attendu: 'Administrateur KOGON, autre personne que le proposant', lien: '#/vehicles/v1?onglet=tare', age_heures: 100 },
  { categorie: 'Facturation', objet: 'Rotations à clôturer (facture émise)', reference: 'FT-2026-0001', detail: '3 voyage(s) accepté(s) à clôturer',
    depuis: '2026-11-21T08:00:00Z', ecran: 'invoices', objet_id: 'fa1', role_attendu: 'Écriture de la facturation', lien: '#/invoices/fa1', age_heures: 2 },
];

test.describe('Mes validations, categories du lot T3', () => {
  test('combine recherche, ancienneté et catégorie', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [] });
    await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, ELEMENTS_T3));
    await page.goto('/#/mes-validations');
    const recherche = page.getByRole('searchbox', { name: 'Rechercher une validation' });
    await recherche.fill(' rc-1001 ');
    await expect(page.getByText('1 sur 4 à traiter')).toBeVisible();
    await expect(page.getByRole('row', { name: /RC-1001/ })).toBeVisible();
    await page.getByRole('checkbox', { name: 'Plus de 48 h uniquement' }).check();
    await page.getByRole('button', { name: 'Fiches (1)' }).click();
    await expect(page.getByText('Aucune validation ne correspond aux filtres.')).toBeVisible();
    await recherche.clear();
    await expect(page.getByText('0 sur 4 à traiter')).toBeVisible();
    await page.getByRole('checkbox', { name: 'Plus de 48 h uniquement' }).uncheck();
    await expect(page.getByRole('row', { name: /FR-T3-001/ })).toBeVisible();
  });
  test('categories, role attendu, anciennete et lien vers la page d\'action', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [] });
    await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, ELEMENTS_T3));
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/mes-validations');
    await expect(page.getByRole('heading', { name: 'À traiter (4)' })).toBeVisible();
    const categories = page.getByRole('navigation', { name: 'Catégories à traiter' });
    await expect(categories.getByText('Fiches (1)')).toBeVisible();
    await expect(categories.getByText('Pesée (1)')).toBeVisible();
    const tare = page.getByRole('row', { name: /Tare de référence à valider.*RC-1001/ });
    await expect(tare.getByRole('cell', { name: 'Administrateur KOGON, autre personne que le proposant', exact: true })).toBeVisible();
    await expect(page.getByText('4 j')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Traiter Document à signer FACT-CBG-2026-00001' })).toHaveAttribute('href', '/pilotage/rapports/d1');
    await expect(page.getByRole('button', { name: '4 validations en attente' })).toHaveAttribute('title', /Fiches 1/);
    await page.getByRole('link', { name: 'Traiter Rotations à clôturer (facture émise) FT-2026-0001' }).click();
    await expect(page).toHaveURL(/\/finance\/factures\/fa1/);
  });
});
