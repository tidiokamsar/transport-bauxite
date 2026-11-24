import { expect, test } from '@playwright/test';
import { PROFIL, repondre, simulerApi, SITE_MINE } from './api-simulee';

// Tableaux de bord par metier (D-251 proposee) avec l'API simulee : la vue
// metier lit tableau_de_bord_metiers (periode choisie et precedente) en plus
// de tableau_de_bord_indicateurs ; cartes qualifiees, alertes limitees a la
// vue et menant a l'ecran de traitement, cartes vides qui disent quoi
// saisir ; une vue D-223 ne lit pas la fonction metier. Donnees de test.

const CAPTURES = 'docs/transformation-directrice-sigtb/livraisons/captures-tdb';
const calc = '2026-11-24T08:30:00Z';
const ligne = (o: Record<string, unknown>) => ({
  domaine: 'Stocks', detail: null, nature: 'instantane', fiabilite: 'mesure', calcule_le: calc, verite: 'calcule', unite: null, source: 'test', ...o,
});
const METIERS = (debut: string, fin: string) => [
  ligne({ code: 'stock_articles_en_rupture', libelle: 'Articles en rupture', valeur: 2, unite: 'articles', source: 'v_stock_disponibilite : quantité libre ≤ 0' }),
  ligne({ code: 'stock_articles_sous_seuil', libelle: 'Articles sous le seuil minimal', valeur: 0, unite: 'articles', detail: 'Un article sans seuil minimal saisi n\'est jamais compté' }),
  ligne({ code: 'stock_valeur', libelle: 'Valeur du stock (CMP)', valeur: null, unite: 'GNF', fiabilite: 'sans_donnees', verite: 'absent', detail: 'Aucune quantité en stock dans le périmètre' }),
  ligne({ code: 'stock_sorties', libelle: 'Sorties de stock', valeur: 12, unite: 'mouvements', nature: 'periode' }),
  ligne({ code: 'pneus_a_surveiller', domaine: 'Pneumatiques', libelle: 'Pneus à surveiller', valeur: 4, unite: 'pneus' }),
].map((l) => ({ ...l, periode_debut: debut, periode_fin: fin }));
const PRECEDENTS = (debut: string, fin: string) => [
  ligne({ code: 'stock_sorties', libelle: 'Sorties de stock', valeur: 8, unite: 'mouvements', nature: 'periode' }),
].map((l) => ({ ...l, periode_debut: debut, periode_fin: fin }));

const simuler = async (page: import('@playwright/test').Page, panneMetiers = false) => {
  await simulerApi(page, { profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Mine Sangaredi', type: 'mine' }] });
  const appels: Record<string, unknown>[] = [];
  // Indicateurs D-223 : une facture en retard (alerte d'un autre metier, absente de la vue Stocks).
  await page.route('**/rest/v1/rpc/tableau_de_bord_indicateurs', (route) => {
    const a = route.request().postDataJSON() as { p_debut: string; p_fin: string };
    return repondre(route, [{ ...ligne({ code: 'factures_en_retard', domaine: 'Facturation', libelle: 'Factures CBG en retard de paiement', valeur: 1, unite: 'factures' }), periode_debut: a.p_debut, periode_fin: a.p_fin }]);
  });
  await page.route('**/rest/v1/rpc/tableau_de_bord_metiers', (route) => {
    const a = route.request().postDataJSON() as { p_debut: string; p_fin: string };
    appels.push(a);
    if (panneMetiers) return route.fulfill({ status: 500, contentType: 'application/json', body: JSON.stringify({ message: 'panne simulee' }), headers: { 'access-control-allow-origin': '*' } });
    return repondre(route, a.p_debut >= '2026-11-01' ? METIERS(a.p_debut, a.p_fin) : PRECEDENTS(a.p_debut, a.p_fin));
  });
  return appels;
};

test.describe('Tableaux de bord par metier', () => {
  test('stocks : cartes qualifiees, alertes de la vue seulement, carte vide qui dit quoi saisir', async ({ page }) => {
    const appels = await simuler(page);
    await page.setViewportSize({ width: 1440, height: 1800 });
    await page.goto(`/tableau-de-bord?vue=stocks&du=2026-11-01&au=2026-11-24&site=${SITE_MINE}`);
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Stocks' })).toBeVisible();
    await expect.poll(() => appels.length).toBeGreaterThanOrEqual(2);
    expect(appels).toEqual(expect.arrayContaining([
      expect.objectContaining({ p_debut: '2026-11-01', p_fin: '2026-11-24', p_site: SITE_MINE, p_vehicule: null }),
      expect.objectContaining({ p_debut: '2026-10-08', p_fin: '2026-10-31', p_site: SITE_MINE }),
    ]));
    const rupture = page.getByTestId('carte-stock_articles_en_rupture');
    await expect(rupture).toContainText('2 articles');
    await expect(rupture).toContainText('Source : v_stock_disponibilite');
    await expect(rupture).toContainText('Valeur à l\'heure du calcul, sans période de comparaison');
    // Zero mesure (population non vide) : affiche 0, pas « Sans donnees ».
    await expect(page.getByTestId('carte-stock_articles_sous_seuil')).toContainText('0 articles');
    await expect(page.getByTestId('carte-stock_sorties')).toContainText('+4 mouvements (+50 %)');
    const valeur = page.getByTestId('carte-stock_valeur');
    await expect(valeur).toContainText('Sans données');
    await expect(valeur).toContainText('Aucune quantité en stock dans le périmètre');
    await expect(valeur.getByRole('link', { name: 'Ouvrir l\'écran de saisie' })).toHaveAttribute('href', '/achats/stocks');
    const alertes = page.getByRole('region', { name: 'Alertes à traiter' });
    await expect(alertes).toContainText('2 article(s) en rupture');
    await expect(alertes.getByRole('link', { name: 'Réapprovisionner' })).toHaveAttribute('href', '/achats/stocks');
    // Alertes d'autres metiers (facture en retard, pneus) absentes de la vue Stocks.
    await expect(alertes).not.toContainText('facture(s) CBG en retard');
    await expect(alertes).not.toContainText('pneu(s) à surveiller');
    await page.screenshot({ path: `${CAPTURES}/tdb-metier-stocks.png`, fullPage: true });

    // Changement de vue metier : ecrit dans l'adresse, periode conservee ; alerte pneus visible dans sa vue.
    await page.getByRole('button', { name: 'Pneumatiques', exact: true }).click();
    await expect(page).toHaveURL(/vue=pneus/);
    await expect(page).toHaveURL(/du=2026-11-01/);
    await expect(page.getByRole('region', { name: 'Alertes à traiter' }).getByRole('link', { name: 'Inspecter' })).toHaveAttribute('href', '/flotte/pneus');
    await expect(page.getByTestId('carte-pneus_montes')).toContainText('Indicateur indisponible');
  });

  test('vue de direction : la fonction metier n\'est pas appelee', async ({ page }) => {
    const appels = await simuler(page);
    await page.goto('/tableau-de-bord?vue=dg&du=2026-11-01&au=2026-11-24');
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Direction générale' })).toBeVisible();
    await expect(page.getByRole('region', { name: 'Alertes à traiter' })).toContainText('facture(s) CBG en retard');
    expect(appels).toHaveLength(0);
  });

  test('lecture metier en echec : ni chiffre ni « aucune alerte »', async ({ page }) => {
    await simuler(page, true);
    await page.goto('/tableau-de-bord?vue=supervision&du=2026-11-01&au=2026-11-24');
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Supervision (chef de poste)' })).toBeVisible();
    await expect(page.getByText('Indicateurs indisponibles', { exact: true })).toBeVisible();
    await expect(page.getByText('Alertes indisponibles', { exact: true })).toBeVisible();
    await expect(page.getByText(/Indicateurs métier indisponibles/)).toBeVisible();
    await expect(page.getByText('Aucune alerte sur la période')).toHaveCount(0);
  });
});
