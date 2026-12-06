import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi, menuLateral } from './api-simulee';

// Ecrans remis a niveau (D-030) avec l'API simulee : analyse et anomalies
// carburant, fiabilite des engins, saisie d'un plein au prix saisi.

const ENGINS = [
  { id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active', year: 2021, current_km: 84500 },
  { id: 'v2', registration: 'RC-1002', vehicle_type: 'tipper', status: 'immobilized', year: 2020, current_km: 91000 },
];

const aller = async (page: Page, groupe: string, ecran: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await menuLateral(page, ecran);
};
const rpc = (page: Page, fonction: string, corps: unknown) =>
  page.route(`**/rest/v1/rpc/${fonction}`, (route) => repondre(route, corps));

test.describe('Écrans remis à niveau', () => {
  test('analyse carburant : litres par tonne, non calculable sans tonnage', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS });
    await rpc(page, 'consommation_carburant', [
      { vehicle_id: 'v1', litres: 300, cout: 3750000, pleins: 2, tonnes: 80, voyages: 2, heures_marche: null, litres_par_tonne: 3.75, litres_par_heure: null },
      { vehicle_id: 'v2', litres: 50, cout: 625000, pleins: 1, tonnes: null, voyages: 0, heures_marche: null, litres_par_tonne: null, litres_par_heure: null },
    ]);
    await aller(page, 'Carburant', 'Analyse carburant');
    await expect(page.getByText('3,750').first()).toBeVisible();
    await expect(page.getByText('80,0 t')).toBeVisible();
    await expect(page.getByText('8500')).toHaveCount(0);
  });

  test('anomalies carburant : regles affichees, seuil a saisir', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS });
    await rpc(page, 'anomalies_carburant', [{ type: 'pleins_meme_jour', vehicle_id: 'v1', jour: '2026-11-05', reference: 'FC-261105-001-01, FC-261105-001-02', litres: 300, detail: '2 pleins le meme jour' }]);
    await aller(page, 'Carburant', 'Anomalies');
    await expect(page.getByText('Plusieurs pleins le même jour · RC-1001')).toBeVisible();
    await expect(page.getByPlaceholder('non appliqué')).toBeVisible();
  });

  test('disponibilite des engins : DM et DO sur les heures des postes, cause non classee comptee', async ({ page }) => {
    const base = { categorie: 'tipper', postes: 1, heures_arret_non_technique: 0, heures_arret_non_classees: 0, indisponibilite_loueur_pct: 0,
      causes_non_classees: [], periode: '01/11/2026 au 30/11/2026', source: 'postes', calcule_le: '2026-11-23T08:00:00Z' };
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS, v_classes_causes_arret: [
      { cause: 'panne', classe: 'technique', version: 1, motif: 'Avis maintenance', defini_le: '2026-11-20T08:00:00Z' }] });
    await rpc(page, 'disponibilite_engins', [
      { ...base, vehicle_id: 'v2', registration: 'RC-1002', heures_requises: 12, heures_arret_technique: 2, heures_arret_total: 3, heures_arret_loueur: 2,
        arrets_non_classes: 1, dm_pct: 83.3, do_pct: 75, pointages: 1, heures_marche: 8, utilisation_pct: 88.9, pannes: 2, mtbf_heures: 4,
        arrets_techniques_clos: 2, mttr_heures: 1.5, fiabilite: 'partielle', raison: '1 arret(s) de cause non classee (pneumatique) exclu(s) de la DM',
        heures_arret_cbg: 1, heures_arret_partagee: 0.5 },
      { ...base, vehicle_id: 'v1', registration: 'RC-1001', heures_requises: null, heures_arret_technique: null, heures_arret_total: null, heures_arret_loueur: null,
        arrets_non_classes: 0, dm_pct: null, do_pct: null, pointages: 0, heures_marche: null, utilisation_pct: null, pannes: 0, mtbf_heures: null,
        arrets_techniques_clos: 0, mttr_heures: null, fiabilite: 'sans_donnees', raison: 'aucun poste sur le site de l\'engin dans la periode' },
    ]);
    // Les trois analyses de la flotte forment un seul ecran a onglets (D-139).
    await aller(page, 'Reporting & Analyse', 'Analyses de la flotte');
    await page.getByRole('tab', { name: 'Fiabilité des engins' }).click();
    await expect(page.getByText('83,3 %').first()).toBeVisible();
    await expect(page.getByText('1,5 h').first()).toBeVisible();
    await expect(page.getByText('1 arrêt(s) de cause non classée exclu(s) de la DM')).toBeVisible();
    await expect(page.getByText('1 engin(s) sans poste sur leur site', { exact: false })).toBeVisible();
    await expect(page.getByText('1 exclu(s) de la DM')).toBeVisible();
    await expect(page.getByText('100,0 %')).toHaveCount(0);
    await expect(page.getByRole('row', { name: /^Panne Technique/ })).toBeVisible();
    await expect(page.getByRole('row', { name: /^Pneumatique Non classée/ })).toBeVisible();
    // D-278 : arrets CBG et partages a part ; colonnes absentes (RC-1001) : sans donnees, jamais 0.
    await expect(page.getByText('Sur la période : 1,0 h d\'arrêt imputable à CBG ; 0,5 h d\'arrêt partagé (part à arbitrer au rapprochement). Comptés dans la DO, jamais comme heures du loueur.')).toBeVisible();
    await expect(page.getByRole('columnheader', { name: 'Arrêt partagé (à arbitrer)' }).first()).toBeVisible();
    await expect(page.getByRole('row', { name: /^RC-1002/ })).toContainText('0,5 h');
    await page.screenshot({ path: 'test-results/disponibilite.png', fullPage: true });
  });

  test('cout par engin : postes par devise, total non publie si un poste est inconnu', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS });
    const c = (p: Record<string, unknown>) => ({ vehicle_id: 'v1', registration: 'RC-1001', nature: 'reel', statut: 'sans_objet', montant: 0, devise: null, base: null,
      quantite: null, unite: null, raison: 'aucun mouvement', source: 's', ...p });
    await rpc(page, 'couts_engin', [
      c({ poste: 'location', statut: 'mesure', montant: 1000, devise: 'USD', base: 'HT', raison: null }),
      c({ poste: 'location', nature: 'contractuel', statut: 'mesure', montant: 900, devise: 'USD', base: 'HT', raison: null }),
      c({ poste: 'carburant', statut: 'non_calculable', montant: null, quantite: 250, raison: 'methode de valorisation du carburant distribue non decidee' }),
      c({ poste: 'pneus' }), c({ poste: 'maintenance' }), c({ poste: 'couts_directs', statut: 'mesure', montant: 200, devise: 'USD', base: 'TTC', raison: null }),
      c({ poste: 'budget', nature: 'budgete', statut: 'non_calculable', montant: null, raison: 'aucun budget par engin' }),
      { vehicle_id: null, registration: null, poste: 'location', nature: 'reel', statut: 'non_calculable', montant: null, devise: 'USD', base: 'HT', quantite: 1, unite: 'lignes',
        raison: 'ligne(s) de facture du loueur sans engin pour 50.00 USD HT : aucune cle de repartition decidee', source: 's' },
    ]);
    await rpc(page, 'ratios_couts_engin', [{ vehicle_id: 'v1', registration: 'RC-1001', devise: 'USD', total_reel: null, postes_non_calculables: 1,
      raison_total: 'carburant : methode de valorisation du carburant distribue non decidee', km: null, heures_productives: null, rotations: 2, tonnes: null,
      cout_km: null, cout_heure_productive: null, cout_rotation: null, cout_tonne: null, raison_km: 'total non publie', raison_heure: 'total non publie',
      raison_tonne: 'total non publie', fiabilite: 'sans_donnees', periode: '01/11/2026 au 30/11/2026', calcule_le: '2026-11-23T08:00:00Z' }]);
    await aller(page, 'Reporting & Analyse', 'Coût par engin');
    const ligne = page.getByRole('row').filter({ hasText: 'RC-1001' }).first();
    await expect(ligne).toContainText(/1\s000 USD HT/);
    await expect(ligne).toContainText('Non calculable');
    await expect(ligne).toContainText('200 USD TTC');
    await expect(page.getByText('Non publié', { exact: true })).toBeVisible();
    await expect(page.getByText('ligne(s) de facture du loueur sans engin pour 50.00 USD HT : aucune cle de repartition decidee')).toBeVisible();
    await expect(page.getByText(/1\s200/)).toHaveCount(0);
  });

  test('distribution aux engins : prix jamais invente, saisie directe retiree au profit de la fiche FC', async ({ page }) => {
    // D-140 : la saisie directe d'un plein (saisir_plein) est retiree ; chaque
    // plein vient d'une fiche de distribution FC validee. Le prix n'est jamais
    // saisi ni invente sur un plein : sans prix, la liste affiche un tiret.
    const mois = new Date().toISOString().slice(0, 7);
    await simulerApi(page, {
      profiles: PROFIL, vehicles: ENGINS, drivers: [], stockages_carburant: [], fiches_carburant_lignes: [],
      fuel_transactions: [{ id: 'p1', transaction_date: `${mois}-01`, reference: 'PL-001', vehicle_id: 'v1', driver_id: null, volume_liters: 250, unit_price: null, total_cost: null,
        transaction_type: 'refuel', supplier: null, site_id: null, odometer_reading: null, notes: null, created_at: `${mois}-01T08:00:00Z`, created_by: null }],
    });
    const envois: unknown[] = [];
    await page.route('**/rest/v1/rpc/saisir_plein', (route) => { envois.push(route.request().postDataJSON()); return repondre(route, 'p1'); });
    await aller(page, 'Carburant', 'Distribution aux engins');
    const ligne = page.getByRole('row').filter({ hasText: 'PL-001' });
    await expect(ligne).toContainText('RC-1001');
    await expect(ligne).toContainText('—');
    await expect(page.getByRole('link', { name: 'Saisir un plein' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer une fiche de distribution' })).toHaveAttribute('href', '/carburant/distribution/fiche/imprimer');
    await page.goto('/#/fuel/nouveau');
    await expect(page.getByText("Saisie directe d'un plein retirée")).toBeVisible();
    expect(envois).toHaveLength(0);
  });
});
