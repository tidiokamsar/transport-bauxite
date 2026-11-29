import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Registre carburant (D-041) avec l'API simulee, au standard des pages
// (D-090) : stock calcule (ou « sans donnees »), decision sur un mouvement
// a valider depuis sa fiche, rejet motive, reception d'une livraison CBG
// par la seule fiche FCL (D-180).

const STOCKS = [
  { id: 's1', code: 'CUVE-01', libelle: 'Cuve principale', type: 'cuve_fixe', site_id: SITE_MINE, capacite_litres: 30000, seuil_alerte_litres: 5000,
    actif: true, solde_litres: 3950, en_attente_litres: -300, mouvements_en_attente: 1, dernier_mouvement: null, dernier_inventaire: '2026-11-14T06:00:00Z', dernier_ecart_inventaire: -50 },
  { id: 's2', code: 'CIT-01', libelle: 'Citerne mobile', type: 'citerne_mobile', site_id: SITE_MINE, capacite_litres: 5000, seuil_alerte_litres: null,
    actif: true, solde_litres: null, en_attente_litres: 0, mouvements_en_attente: 0, dernier_mouvement: null, dernier_inventaire: null, dernier_ecart_inventaire: null },
];
const MOUVEMENTS = [
  { id: 'm2', numero: 2, stockage_id: 's1', type: 'distribution', variation: -300, date_mouvement: '2026-11-14T08:00:00Z', reference_piece: 'FC-141126-001-01',
    statut: 'a_valider', note: null, motif_decision: null, transfert_id: null, annule_mouvement_id: null },
  { id: 'm1', numero: 1, stockage_id: 's1', type: 'reception', variation: 4950, date_mouvement: '2026-11-13T08:00:00Z', reference_piece: 'LIV-CBG-12',
    statut: 'valide', note: null, motif_decision: null, transfert_id: null, annule_mouvement_id: null },
];
const jeu = {
  profiles: PROFIL, v_stocks_carburant: STOCKS, mouvements_carburant: MOUVEMENTS, inventaires_carburant: [],
  livraisons_carburant_cbg: [{ id: 'l1', reference: 'LIV-CBG-13', date_livraison: '2026-11-14', site_id: SITE_MINE, volume_litres: 5000 }],
  stockages_carburant: STOCKS, receptions_carburant: [], sites: [{ id: SITE_MINE, name: 'Mine de Nimba' }],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Réceptions, cuves et inventaires', exact: true }).click();
};

test.describe('Registre carburant', () => {
  test('stock calcule, sans donnees avant inventaire, validation d\'un mouvement depuis sa fiche', async ({ page }) => {
    await simulerApi(page, jeu);
    const decisions: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/decider_mouvement_carburant', (route) => { decisions.push(route.request().postDataJSON()); return repondre(route, 1); });
    await ouvrir(page);
    await expect(page.getByText('3 950 L').first()).toBeVisible();
    await expect(page.getByText('sans données').first()).toBeVisible();
    await expect(page.getByText('Inventaire d\'ouverture requis')).toBeVisible();
    await page.getByRole('region', { name: 'À valider' }).getByRole('link', { name: /n° 2 · Distribution/ }).click();
    await expect(page).toHaveURL(/\/carburant\/cuves\/mouvement-m2$/);
    const fiche = page.getByRole('article', { name: 'Fiche Mouvement n° 2' });
    await expect(fiche.getByRole('link', { name: 'Annuler' })).toHaveCount(0);
    await fiche.getByRole('link', { name: 'Valider' }).click();
    await page.getByRole('form', { name: 'Valider le mouvement n° 2' }).getByRole('button', { name: 'Valider' }).click();
    await expect.poll(() => decisions.length).toBe(1);
    expect(decisions[0]).toEqual({ p_id: 'm2', p_valider: true, p_motif: null });
    await expect(page).toHaveURL(/\/carburant\/cuves\/mouvement-m2$/);
    await expect(page.getByRole('status').filter({ hasText: 'Mouvement validé.' })).toBeVisible();

    // Mouvement valide : annulation proposee, decision impossible.
    await page.goto('/#/fuel-stocks/mouvement-m1');
    const valide = page.getByRole('article', { name: 'Fiche Mouvement n° 1' });
    await expect(valide.getByRole('link', { name: 'Annuler' })).toBeVisible();
    await expect(valide.getByRole('link', { name: 'Valider' })).toHaveCount(0);
    await page.goto('/#/fuel-stocks/mouvement-m1/valider');
    await expect(page.getByText('Mouvement déjà décidé.')).toBeVisible();
    await page.screenshot({ path: 'test-results/registre-carburant.png', fullPage: true });
  });

  test('rejet motive : motif exige par le serveur', async ({ page }) => {
    await simulerApi(page, jeu);
    const decisions: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/decider_mouvement_carburant', (route) => { decisions.push(route.request().postDataJSON()); return repondre(route, 1); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/fuel-stocks/mouvement-m2/rejeter');
    const f = page.getByRole('form', { name: 'Rejeter le mouvement n° 2' });
    await expect(f.getByRole('button', { name: 'Rejeter' })).toBeDisabled();
    await f.getByLabel('Motif *').fill('Fiche en double');
    await f.getByRole('button', { name: 'Rejeter' }).click();
    await expect.poll(() => decisions.length).toBe(1);
    expect(decisions[0]).toEqual({ p_id: 'm2', p_valider: false, p_motif: 'Fiche en double' });
  });

  test('reception d\'une livraison CBG par la seule fiche FCL (D-180)', async ({ page }) => {
    await simulerApi(page, jeu);
    const receptions: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/receptionner_livraison_cbg', (route) => { receptions.push(route.request().postDataJSON()); return repondre(route, 'r1'); });
    await ouvrir(page);
    await expect(page.getByRole('link', { name: 'Réception CBG', exact: true })).toHaveCount(0);
    await expect(page.getByRole('note').filter({ hasText: "se saisissent par les fiches de réception en cuve (FCL), de transfert entre cuves (FTC) et d'inventaire de cuve (FJC)" })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer une fiche de réception CBG' })).toHaveAttribute('href', '/carburant/cuves/fiche/imprimer?type=FCL');
    // Ancienne adresse de la saisie directe : renvoi vers la fiche, sans formulaire.
    await page.goto('/#/fuel-stocks/nouveau?objet=reception&stockage=s1');
    await expect(page.getByRole('form', { name: 'Réception d\'une livraison CBG' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer une fiche de réception CBG (FCL)' })).toHaveAttribute('href', '/carburant/cuves/fiche/imprimer?type=FCL&cuve=s1');
    await expect(page.getByRole('link', { name: 'Saisir une fiche' })).toHaveAttribute('href', '/carburant/cuves/fiche/saisir');
    expect(receptions).toHaveLength(0);
  });
});
