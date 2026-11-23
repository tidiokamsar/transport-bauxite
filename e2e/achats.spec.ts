import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Circuit achat (D-053) avec l'API simulee : creation d'un brouillon,
// approbation, reception par la fiche FRE du magasin (D-180).

const BON = {
  id: 'po1', po_number: 'BC-2026-00007', po_date: '2026-11-14', supplier_id: 'f1', warehouse_id: 'w1', status: 'approved',
  subtotal: 70000, tax_amount: 0, total_amount: 70000, expected_delivery_date: null, notes: null, requested_by: 'autre', soumis_par: 'autre',
  motif_decision: null, motif_cloture: null, created_at: '2026-11-14T08:00:00Z',
};
const jeu = {
  profiles: PROFIL,
  purchase_orders: [BON],
  purchase_order_items: [
    { id: 'l1', purchase_order_id: 'po1', stock_item_id: 'a1', item_description: 'Filtre à huile', quantity: 10, unit_price: 5000, total_price: 50000, quantity_received: 0 },
    { id: 'l2', purchase_order_id: 'po1', stock_item_id: null, item_description: 'Transport', quantity: 1, unit_price: 20000, total_price: 20000, quantity_received: 0 },
  ],
  suppliers: [{ id: 'f1', company_name: 'Fournisseur pièces' }],
  warehouses: [{ id: 'w1', name: 'Magasin Nimba', code: 'MAG-NIM' }],
  stock_items: [{ id: 'a1', name: 'Filtre à huile', item_code: 'FLT-01' }],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Stocks & Achats', exact: true }).click();
  await page.getByRole('button', { name: 'Achats', exact: true }).click();
};

test.describe('Circuit achat', () => {
  test('brouillon envoye au serveur, reception partielle avec refus motive', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['enregistrer_bon_commande', 'receptionner_bon_commande']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'ok'); });
    }
    await ouvrir(page);
    await page.getByRole('link', { name: 'Nouveau bon de commande' }).click();
    const f = page.getByRole('form', { name: 'Nouveau bon de commande' });
    await f.getByLabel('Fournisseur *').selectOption('f1');
    await f.getByLabel('Dépôt de livraison *').selectOption('w1');
    await f.getByLabel('Article ligne 1').selectOption('a1');
    await f.getByLabel('Quantité ligne 1').fill('4');
    await f.getByLabel('Prix ligne 1').fill('5000');
    await expect(f.getByText('20 000 GNF')).toBeVisible();
    await f.getByRole('button', { name: 'Enregistrer le brouillon' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fonction: 'enregistrer_bon_commande', corps: { p_id: null, p_fournisseur: 'f1', p_depot: 'w1', p_taxes: 0,
      p_lignes: [{ article: 'a1', designation: null, quantite: 4, prix_unitaire: 5000 }] } });

    // Le bon approuve s'ouvre depuis la liste ; D-180 : la reception se saisit
    // par la fiche FRE du magasin (receptionner_bon_commande a la validation).
    await page.goto('/#/purchases');
    await page.getByRole('button', { name: 'Ouvrir BC-2026-00007' }).click();
    await expect(page.getByRole('article', { name: 'Fiche BC-2026-00007' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Réceptionner', exact: true })).toHaveCount(0);
    await page.getByRole('link', { name: 'Imprimer la fiche de réception (FRE)' }).click();
    await expect(page).toHaveURL(/\/achats\/stocks\/fiche\/imprimer\?type=entree_magasin/);
    expect(appels).toHaveLength(1);
  });

  test('rejet motive en page d\'action, refuse au demandeur du bon', async ({ page }) => {
    await simulerApi(page, { ...jeu, purchase_orders: [{ ...BON, status: 'submitted' }], achats_journal: [
      { id: 'j1', purchase_order_id: 'po1', evenement: 'soumission', motif: null, par: 'autre', le: '2026-11-14T09:00:00Z' },
    ] });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/decider_bon_commande', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, null); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/purchases/po1?onglet=historique');
    await expect(page.getByText('Soumis à approbation')).toBeVisible();
    await page.getByRole('link', { name: 'Rejeter' }).click();
    const f = page.getByRole('form', { name: 'Rejeter le bon' });
    await expect(f.getByRole('button', { name: 'Rejeter' })).toBeDisabled();
    await f.getByLabel('Motif *').fill('Prix hors marché');
    await f.getByRole('button', { name: 'Rejeter' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toEqual({ p_id: 'po1', p_approuver: false, p_motif: 'Prix hors marché' });
  });

  test('approbation refusee au demandeur, meme ouverte par son adresse', async ({ page }) => {
    await simulerApi(page, { ...jeu, purchase_orders: [{ ...BON, status: 'submitted', requested_by: PROFIL[0].id }] });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/purchases/po1/approuver');
    await expect(page.getByText('Action impossible')).toBeVisible();
    await expect(page.getByText('L\'approbation revient à une autre personne que le demandeur.')).toBeVisible();
    await expect(page.getByRole('form', { name: 'Approuver le bon' })).toHaveCount(0);
  });
});
