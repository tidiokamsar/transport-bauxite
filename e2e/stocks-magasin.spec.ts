import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Registre des stocks magasin (D-044) avec l'API simulee : quantite calculee
// par depot, sortie par la fiche FST (D-180), annulation d'un mouvement.

const jeu = {
  profiles: PROFIL,
  stock_items: [{ id: 'a1', item_code: 'FLT-001', name: 'Filtre à huile', unit_of_measure: 'piece', unit_price: 15000, minimum_threshold: 5, quantity_in_stock: 4, active: true, category_id: null }],
  warehouses: [{ id: 'd1', code: 'MAG-A', name: 'Magasin', warehouse_type: 'main', site_id: null, active: true },
    { id: 'd2', code: 'ATL-A', name: 'Atelier', warehouse_type: 'garage', site_id: null, active: true }],
  v_stock_disponibilite: [{ stock_item_id: 'a1', warehouse_id: 'd1', quantite: 3, reserve: 0, libre: 3 }, { stock_item_id: 'a1', warehouse_id: 'd2', quantite: 1, reserve: 0, libre: 1 }],
  stock_movements: [{ id: 'm1', movement_number: 'MVT-2026-000001', movement_date: '2026-11-14T08:00:00Z', movement_type: 'entry', stock_item_id: 'a1', quantity: 4,
    from_warehouse_id: null, to_warehouse_id: 'd1', reference_piece: 'BL-001', motif: null, notes: null, annule_mouvement_id: null }],
  sites: [],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Stocks', exact: true }).click();
};

test.describe('Stocks magasin', () => {
  test('quantites par depot, alerte de seuil, sortie par la fiche FST, annulation par le serveur', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['mouvement_stock', 'annuler_mouvement_stock']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'x'); });
    }
    await ouvrir(page);
    await expect(page.getByText('MAG-A 3 · ATL-A 1')).toBeVisible();
    await expect(page.getByRole('table').getByText('Sous le seuil')).toBeVisible();

    // D-180 : entree, sortie, transfert, retour et inventaire par les fiches du magasin.
    await expect(page.getByRole('link', { name: 'Sortie', exact: true })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Entrée', exact: true })).toHaveCount(0);
    await expect(page.getByRole('note').filter({ hasText: "se saisissent par les fiches de réception (FRE), de sortie (FST), de transfert (FTR), de retour en stock (FRS) et d'inventaire (FINV)" })).toBeVisible();
    await page.goto('/#/stock/nouveau?objet=exit');
    await expect(page.getByRole('form', { name: 'Sortie de stock' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer une fiche de sortie de stock (FST)' })).toHaveAttribute('href', /fiche\/imprimer\?type=sortie_magasin/);
    expect(appels).toHaveLength(0);

    // Annulation : fiche du mouvement, puis page d'action avec motif obligatoire.
    await page.goto('/#/stock');
    await page.getByRole('tab', { name: 'Mouvements' }).click();
    await page.getByRole('button', { name: 'Fiche MVT-2026-000001' }).click();
    await expect(page.getByRole('article', { name: 'Fiche MVT-2026-000001' })).toBeVisible();
    await page.getByRole('link', { name: 'Annuler le mouvement' }).click();
    const a = page.getByRole('form', { name: 'Annuler le mouvement MVT-2026-000001' });
    await expect(a.getByRole('button', { name: 'Annuler le mouvement' })).toBeDisabled();
    await a.getByLabel('Motif *').fill('Saisie sur le mauvais article');
    await a.getByRole('button', { name: 'Annuler le mouvement' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fonction: 'annuler_mouvement_stock', corps: { p_id: 'm1', p_motif: 'Saisie sur le mauvais article' } });
  });

  test('fiche article : stock par depot, mouvements et historique', async ({ page }) => {
    await simulerApi(page, jeu);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/stock/article-a1?onglet=historique');
    await expect(page.getByRole('article', { name: 'Fiche FLT-001' })).toBeVisible();
    await expect(page.getByText('Entrée MVT-2026-000001')).toBeVisible();
    await page.getByRole('tab', { name: /Stock et mouvements/ }).click();
    await expect(page.getByRole('region', { name: 'Par dépôt' }).getByText('ATL-A')).toBeVisible();
    await page.getByRole('tab', { name: 'Pièces jointes' }).click();
    await expect(page.getByText('Pièces jointes non prises en charge pour un article du magasin')).toBeVisible();
  });
});
