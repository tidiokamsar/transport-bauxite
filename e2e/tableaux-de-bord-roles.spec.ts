import { expect, test } from '@playwright/test';
import { PROFIL, repondre, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Tableaux de bord par role (D-223 proposee) avec l'API simulee : cartes J1
// et J2 avec niveau de verite, source, periode et heure ; tendance vs
// periode precedente ; alertes menant a l'ecran de traitement ; filtres
// conserves dans l'adresse ; etats vides qui disent quoi saisir. Donnees
// de test uniquement.

const CAPTURES = 'docs/transformation-directrice-sigtb/livraisons/captures-tdb';
const V1 = '00000000-0000-4000-a000-0000000000c1';
const calc = '2026-11-24T08:30:00Z';
const ligne = (o: Record<string, unknown>) => ({
  domaine: 'Production', detail: null, nature: 'periode', fiabilite: 'mesure', calcule_le: calc, verite: 'calcule', unite: null, source: 'test', ...o,
});
const COURANTS = (debut: string, fin: string) => [
  ligne({ code: 'tonnes_retenues', libelle: 'Tonnes retenues (rapprochement)', valeur: 1240, unite: 't', verite: 'valide', fiabilite: 'partielle', source: 'v_tonnage_voyages : lignes de réconciliation facturables (D-192)', detail: '31 voyage(s) retenu(s) ; 4 voyage(s) encore provisoire(s), non comptés' }),
  ligne({ code: 'tonnes_provisoires', libelle: 'Tonnes provisoires (non rapprochées)', valeur: 160, unite: 't', verite: 'provisoire', source: 'v_tonnage_voyages' }),
  ligne({ code: 'part_retenue', libelle: 'Part des voyages livrés retenus', valeur: 88.6, unite: '%' }),
  ligne({ code: 'objectif', libelle: 'Objectif de production', valeur: 1500, unite: 't' }),
  ligne({ code: 'realisation', libelle: 'Réalisation de l\'objectif', valeur: 93.3, unite: '%', verite: 'provisoire' }),
  ligne({ code: 'rotations_terminees', domaine: 'Opérations', libelle: 'Rotations terminées', valeur: 35, unite: 'rotations' }),
  ligne({ code: 'temps_cycle', domaine: 'Opérations', libelle: 'Temps de cycle moyen', valeur: null, unite: 'min', fiabilite: 'sans_donnees', verite: 'absent', detail: 'Aucune rotation au cycle mesurable sur la période' }),
  ligne({ code: 'livres_sans_ticket', domaine: 'Tickets CBG', libelle: 'Voyages livrés sans ticket CBG', valeur: 3, unite: 'voyages' }),
  ligne({ code: 'ecarts_releve_ouverts', domaine: 'Tickets CBG', libelle: 'Écarts du relevé CBG non décidés', valeur: null, fiabilite: 'sans_donnees', verite: 'absent', detail: 'Aucun relevé CBG importé pour la période' }),
  ligne({ code: 'factures_emises_usd', domaine: 'Facturation', libelle: 'Factures CBG émises (TTC, USD)', valeur: 48000, unite: 'USD', verite: 'officiel', detail: '1 facture(s) émise(s), montant brut avant avoirs' }),
  ligne({ code: 'facturation_nette_usd', domaine: 'Facturation', libelle: 'Facturation CBG nette (TTC, USD, après avoirs)', valeur: 47500, unite: 'USD', verite: 'officiel', detail: 'dont avoirs émis : -500.00 USD (1 avoir(s))' }),
  ligne({ code: 'encaissements', domaine: 'Facturation', libelle: 'Encaissements', valeur: null, fiabilite: 'sans_donnees', verite: 'absent', detail: 'Aucun encaissement saisi sur la période' }),
  ligne({ code: 'factures_en_retard', domaine: 'Facturation', libelle: 'Factures CBG en retard de paiement', valeur: 1, unite: 'factures', nature: 'instantane' }),
  ligne({ code: 'creances_ouvertes_usd', domaine: 'Facturation', libelle: 'Créances clients ouvertes (USD)', valeur: 48000, unite: 'USD', nature: 'instantane' }),
  ligne({ code: 'ecart_neemba_usd', domaine: 'Neemba', libelle: 'Écart des factures Neemba contrôlées (USD)', valeur: 750, unite: 'USD' }),
  ligne({ code: 'cout_par_tonne', domaine: 'Coûts', libelle: 'Coût par tonne', valeur: null, fiabilite: 'sans_donnees', verite: 'absent', detail: 'Aucun coût mesuré par engin sur la période' }),
  ligne({ code: 'litres_par_tonne', domaine: 'Carburant', libelle: 'Litres par tonne livrée', valeur: 1.92, unite: 'L/t', verite: 'provisoire' }),
].map((l) => ({ ...l, periode_debut: debut, periode_fin: fin }));
const PRECEDENTS = (debut: string, fin: string) => [
  ligne({ code: 'tonnes_retenues', libelle: 'Tonnes retenues', valeur: 1000, unite: 't', verite: 'valide' }),
  ligne({ code: 'rotations_terminees', libelle: 'Rotations terminées', valeur: 40, unite: 'rotations' }),
].map((l) => ({ ...l, periode_debut: debut, periode_fin: fin }));

const simuler = async (page: import('@playwright/test').Page, avecDonnees: boolean) => {
  await simulerApi(page, {
    profiles: PROFIL,
    sites: [{ id: SITE_MINE, name: 'Mine Sangaredi', type: 'mine' }, { id: SITE_DEPOT, name: 'Port', type: 'depot' }],
    vehicles: [{ id: V1, registration: 'RC-1001', status: 'active', site_id: SITE_MINE }],
  });
  const appels: Record<string, unknown>[] = [];
  await page.route('**/rest/v1/rpc/tableau_de_bord_indicateurs', (route) => {
    const a = route.request().postDataJSON() as { p_debut: string; p_fin: string };
    appels.push(a);
    if (!avecDonnees) return repondre(route, []);
    // Periode choisie (novembre 2026) : mesures courantes ; periode precedente : deux mesures.
    return repondre(route, a.p_debut >= '2026-11-01' ? COURANTS(a.p_debut, a.p_fin) : PRECEDENTS(a.p_debut, a.p_fin));
  });
  return appels;
};

test.describe('Tableaux de bord par role', () => {
  test('direction generale : cartes qualifiees, tendance, alertes actionnables, filtres dans l\'adresse', async ({ page }) => {
    const appels = await simuler(page, true);
    await page.setViewportSize({ width: 1440, height: 2000 });
    await page.goto(`/tableau-de-bord?vue=dg&du=2026-11-01&au=2026-11-24&site=${SITE_MINE}`);
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Direction générale' })).toBeVisible();
    // Les deux periodes, memes filtres, sont demandees au serveur.
    await expect.poll(() => appels.length).toBeGreaterThanOrEqual(2);
    expect(appels).toEqual(expect.arrayContaining([
      expect.objectContaining({ p_debut: '2026-11-01', p_fin: '2026-11-24', p_site: SITE_MINE, p_vehicule: null }),
      expect.objectContaining({ p_debut: '2026-10-08', p_fin: '2026-10-31', p_site: SITE_MINE }),
    ]));
    const ret = page.getByTestId('carte-tonnes_retenues');
    await expect(ret).toContainText('1 240 t');
    await expect(ret).toContainText('Validé');
    await expect(ret).toContainText('Partiel');
    await expect(ret).toContainText('+240 t (+24 %)');
    await expect(ret).toContainText('Objectif atteint à 82,7 %');
    await expect(ret).toContainText('Source : v_tonnage_voyages');
    await expect(ret).toContainText('Période : 01/11/2026 au 24/11/2026');
    await expect(page.getByTestId('carte-factures_emises_usd')).toContainText('Officiel');
    await expect(page.getByTestId('carte-facturation_nette_usd')).toContainText('dont avoirs émis : -500.00 USD');
    // Carte vide : dit quoi saisir et ouvre l'ecran de saisie.
    const enc = page.getByTestId('carte-encaissements');
    await expect(enc).toContainText('Sans données');
    await expect(enc).toContainText('À saisir');
    await expect(enc.getByRole('link', { name: 'Ouvrir l\'écran de saisie' })).toHaveAttribute('href', '/finance/recouvrement');
    // Alerte actionnable vers l'ecran de traitement.
    const alertes = page.getByRole('region', { name: 'Alertes à traiter' });
    await expect(alertes).toContainText('3 voyage(s) livré(s) sans ticket CBG');
    await expect(alertes.getByRole('link', { name: 'Saisir les tickets' })).toHaveAttribute('href', '/operations/pesee');
    await expect(alertes.getByRole('link', { name: 'Relancer' })).toHaveAttribute('href', '/finance/recouvrement');
    await page.screenshot({ path: `${CAPTURES}/tdb-direction-generale.png`, fullPage: true });

    // Changement de role et d'engin : ecrits dans l'adresse, periode conservee.
    await page.getByRole('button', { name: 'Finances', exact: true }).click();
    await expect(page).toHaveURL(/vue=finances/);
    await expect(page).toHaveURL(/du=2026-11-01/);
    await page.getByLabel('Engin', { exact: true }).selectOption(V1);
    await expect(page).toHaveURL(new RegExp(`engin=${V1}`));
    await expect.poll(() => appels.some((a) => a.p_vehicule === V1)).toBe(true);
    await expect(page.getByText('Filtre engin : un indicateur sans dimension engin')).toBeVisible();
    await page.screenshot({ path: `${CAPTURES}/tdb-finances-engin.png`, fullPage: true });

    // L'adresse se rouvre telle quelle (favori, lien partage).
    await page.reload();
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Finances' })).toBeVisible();
    await expect(page.getByLabel('Engin', { exact: true })).toHaveValue(V1);
  });

  test('base vide : chaque carte dit pourquoi et quoi saisir, aucun chiffre invente', async ({ page }) => {
    await simuler(page, false);
    await page.setViewportSize({ width: 1440, height: 2000 });
    await page.goto('/tableau-de-bord?vue=exploitation&du=2026-11-24&au=2026-11-24');
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Exploitation' })).toBeVisible();
    const cycle = page.getByTestId('carte-temps_cycle');
    await expect(cycle).toContainText('Sans données');
    await expect(cycle).toContainText('Indicateur indisponible');
    await expect(cycle.getByRole('link', { name: 'Ouvrir l\'écran de saisie' })).toBeVisible();
    await expect(page.getByText('Aucune alerte sur la période')).toBeVisible();
    await expect(page.getByText('Aucun voyage enregistré.')).toBeVisible();
    await page.screenshot({ path: `${CAPTURES}/tdb-exploitation-vide.png`, fullPage: true });
  });

  test('lecture en echec : ni « aucune alerte » ni carte vide trompeuse', async ({ page }) => {
    await simuler(page, true);
    await page.route('**/rest/v1/rpc/tableau_de_bord_indicateurs', (route) =>
      route.fulfill({ status: 500, contentType: 'application/json', body: JSON.stringify({ message: 'panne simulee' }), headers: { 'access-control-allow-origin': '*' } }));
    await page.route('**/rest/v1/trips**', (route) =>
      route.fulfill({ status: 500, contentType: 'application/json', body: JSON.stringify({ message: 'panne simulee' }), headers: { 'access-control-allow-origin': '*' } }));
    await page.goto('/tableau-de-bord?vue=dg&du=2026-11-01&au=2026-11-24');
    await expect(page.getByText('Indicateurs indisponibles', { exact: true })).toBeVisible();
    await expect(page.getByText('Alertes indisponibles', { exact: true })).toBeVisible();
    await expect(page.getByText('Aucune alerte sur la période')).toHaveCount(0);
    await expect(page.getByText('Voyages indisponibles', { exact: true })).toBeVisible();
    await expect(page.getByText('Aucun voyage enregistré.')).toHaveCount(0);
  });

  test('chef de parc : vue choisie par l\'adresse', async ({ page }) => {
    await simuler(page, true);
    await page.setViewportSize({ width: 1440, height: 1600 });
    await page.goto('/tableau-de-bord?vue=parc&du=2026-11-01&au=2026-11-24');
    await expect(page.getByRole('heading', { name: 'Tableau de bord : Chef de parc' })).toBeVisible();
    await expect(page.getByTestId('carte-litres_par_tonne')).toContainText('Provisoire');
    await page.screenshot({ path: `${CAPTURES}/tdb-chef-de-parc.png`, fullPage: true });
  });
});

test.describe('Centre de pilotage : filtres dans l\'adresse', () => {
  test('periode et site lus dans l\'adresse puis reecrits', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Mine Sangaredi' }] });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/indicateurs_pilotage', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, []); });
    await page.goto(`/pilotage/commandement?du=2026-10-01&au=2026-10-31&site=${SITE_MINE}`);
    await expect.poll(() => appels.some((a) => a.p_debut === '2026-10-01' && a.p_fin === '2026-10-31' && a.p_site === SITE_MINE)).toBe(true);
    await page.getByLabel('Début de période').fill('2026-10-05');
    await expect(page).toHaveURL(/du=2026-10-05/);
    await expect(page).toHaveURL(new RegExp(`site=${SITE_MINE}`));
  });
});
