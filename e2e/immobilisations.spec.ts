import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi, menuLateral } from './api-simulee';

// Immobilisations des engins loues (D-022, D-025) avec l'API simulee, aux
// pages standard (D-090) : liste du mois et synthese par imputation,
// declaration par la seule fiche FIMM (D-180), fiche et annulation motivee
// en page d'action, cloture directe remplacee par la fiche de remise en
// service FRET (D-143).

const ilYa = (heures: number) => new Date(Date.now() - heures * 3_600_000).toISOString();

const ENGINS = [
  { id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'immobilized', site_id: null },
  { id: 'v2', registration: 'RC-1002', vehicle_type: 'tipper', status: 'active', site_id: null },
  { id: 'l1', registration: 'CAT-980L-01', vehicle_type: 'loader', status: 'active', site_id: null },
];
const OUVERTE = { id: 'i1', vehicle_id: 'v1', debut: ilYa(0.5), fin: null, cause: 'panne', imputation: 'loueur', description: 'Fuite hydraulique', reference_loueur: 'NM-4521', statut: 'ouverte', declare_le: ilYa(0.4), declare_par: null, cloture_le: null, cloture_par: null };

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await menuLateral(page, 'Immobilisations');
  await expect(page.getByRole('heading', { name: 'Immobilisations', exact: true })).toBeVisible();
};

test.describe('Immobilisations', () => {
  test('aucun arret : sans donnees', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS });
    await ouvrir(page);
    await expect(page.getByRole('region', { name: 'Synthèse du mois' })).toContainText('0 / 3');
    await expect(page.getByRole('heading', { name: 'Répartition des heures déclarées' })).toBeVisible();
    await expect(page.getByText('Aucun arrêt ce mois-ci')).toBeVisible();
  });

  test('arrets du mois, heures par imputation, fiche et annulation motivee', async ({ page }) => {
    const debutClos = new Date(ilYa(4));
    await simulerApi(page, {
      profiles: PROFIL,
      vehicles: ENGINS,
      immobilisations: [
        OUVERTE,
        { id: 'i2', vehicle_id: 'v2', debut: debutClos.toISOString(), fin: new Date(debutClos.getTime() + 3 * 3_600_000).toISOString(), cause: 'pneumatique', imputation: 'exploitant', description: 'Crevaison', reference_loueur: null, statut: 'cloturee' },
      ],
      immobilisations_journal: [{ id: 'j1', immobilisation_id: 'i1', action: 'declaration', motif: null, auteur: null, le: ilYa(0.4) }],
      v_interventions_loueur: [],
    });
    await page.route('**/rest/v1/immobilisations?*', (route) => {
      const filtres = new URL(route.request().url()).searchParams;
      return filtres.get('statut') === 'eq.ouverte'
        ? repondre(route, [{ vehicle_id: OUVERTE.vehicle_id }])
        : route.fallback();
    });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/annuler_immobilisation', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, null); });
    await ouvrir(page);
    const synthese = page.getByRole('region', { name: 'Synthèse du mois' });
    await expect(synthese).toContainText('1 / 3');
    await expect(synthese).toContainText('3,0 h');
    await expect(page.getByText('Fuite hydraulique · réf. NM-4521')).toBeVisible();
    await expect(page.getByText(/restent à imputer/)).toHaveCount(0);
    await page.screenshot({ path: 'test-results/immobilisations.png', fullPage: true });

    await page.getByRole('button', { name: /^Fiche RC-1001 du/ }).click();
    await expect(page).toHaveURL(/\/maintenance\/immobilisations\/i1$/);
    const fiche = page.getByRole('article', { name: /^Fiche RC-1001 · Panne/ });
    // D-143 : la remise en service passe par la fiche FRET (une seule porte).
    await expect(fiche.getByRole('link', { name: 'Imprimer / Saisir la fiche de remise en service' })).toBeVisible();
    // D-180 : la demande au loueur passe par la fiche FM seulement.
    await expect(fiche.getByRole('link', { name: 'Demander l\'intervention du loueur' })).toHaveCount(0);
    await expect(fiche.getByRole('link', { name: 'Imprimer la demande d\'intervention Neemba (FM)' })).toBeVisible();
    await fiche.getByRole('tab', { name: 'Historique' }).click();
    await expect(fiche.getByText('Immobilisation déclarée')).toBeVisible();

    await fiche.getByRole('link', { name: 'Annuler', exact: true }).click();
    const form = page.getByRole('form', { name: 'Annuler l\'immobilisation' });
    const confirmer = form.getByRole('button', { name: 'Annuler l\'immobilisation' });
    await expect(confirmer).toBeDisabled();
    await form.getByLabel('Motif *').fill('Saisie en double');
    await confirmer.click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_id: 'i1', p_motif: 'Saisie en double' });
    await expect(page.getByRole('status').filter({ hasText: 'Immobilisation annulée' })).toBeVisible();
  });

  test('imputations CBG et partagee (D-278) : heures a part, demande Neemba selon l\'imputation', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      vehicles: ENGINS,
      immobilisations: [
        { ...OUVERTE, id: 'i3', imputation: 'cbg', description: 'Attente au chargement CBG', reference_loueur: null },
        { ...OUVERTE, id: 'i4', vehicle_id: 'v2', imputation: 'partagee', description: 'Panne contestée', reference_loueur: null },
      ],
      immobilisations_journal: [],
      v_interventions_loueur: [],
    });
    await ouvrir(page);
    const synthese = page.getByRole('region', { name: 'Synthèse du mois' });
    await expect(synthese).toContainText('Heures imputables à CBG');
    await expect(synthese).toContainText('Heures partagées (part à arbitrer au rapprochement)');
    await expect(page.getByText(/h d'arrêt à imputation partagée : jamais comptées au loueur/)).toBeVisible();
    await expect(page.getByRole('columnheader', { name: 'Partagée', exact: true })).toBeVisible();
    await expect(page.getByRole('columnheader', { name: 'CBG', exact: true })).toBeVisible();

    // Arret CBG : pas de demande au loueur (comme pour l'exploitant).
    await page.goto('/#/immobilisations/i3');
    const ficheCbg = page.getByRole('article', { name: /^Fiche RC-1001 · Panne/ });
    await expect(ficheCbg.getByText('CBG (client)')).toBeVisible();
    await expect(ficheCbg.getByRole('link', { name: 'Imprimer la demande d\'intervention Neemba (FM)' })).toHaveCount(0);

    // Arret partage : demande au loueur admise, repartition au rapprochement.
    await page.goto('/#/immobilisations/i4');
    const fichePartagee = page.getByRole('article', { name: /^Fiche RC-1002 · Panne/ });
    await expect(fichePartagee.getByText('Partagée (part à arbitrer au rapprochement)')).toBeVisible();
    await expect(fichePartagee.getByRole('link', { name: 'Imprimer la demande d\'intervention Neemba (FM)' })).toBeVisible();
  });

  test('demande Neemba (FM) refusee pour un arret impute a CBG (D-278)', async ({ page }) => {
    // Une seule ligne par table : la lecture maybeSingle de l'API simulee ne filtre pas.
    await simulerApi(page, {
      profiles: PROFIL,
      vehicles: [ENGINS[0]],
      immobilisations: [{ ...OUVERTE, id: 'i3', imputation: 'cbg', description: 'Attente au chargement CBG', reference_loueur: null }],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/immobilisations/i3/demande-neemba');
    await expect(page.getByText('imputation CBG (client)', { exact: false })).toBeVisible();
    await expect(page.getByText('Immobilisation imputée à CBG : pas d\'intervention Neemba.')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Imprimer la fiche' })).toBeDisabled();
  });

  test('declaration directe retiree (D-180) : la fiche FIMM est la seule saisie', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, vehicles: ENGINS });
    const corps: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/declarer_immobilisation', (route) => {
      corps.push(route.request().postDataJSON());
      return repondre(route, 'nouvelle');
    });
    await ouvrir(page);
    await expect(page.getByRole('link', { name: 'Déclarer une immobilisation' })).toHaveCount(0);
    await expect(page.getByRole('note').filter({ hasText: 'se déclarent par la fiche d\'immobilisation (FIMM)' })).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer une fiche d\'immobilisation' })).toHaveAttribute('href', '/maintenance/immobilisations/fiche/imprimer');
    // L'ancienne adresse de la declaration renvoie vers la fiche, sans formulaire.
    await page.goto('/#/immobilisations/nouveau');
    await expect(page.getByRole('heading', { name: 'Déclarer une immobilisation' })).toBeVisible({ timeout: 20_000 });
    await expect(page.getByRole('link', { name: 'Imprimer une fiche d\'immobilisation (FIMM)' })).toHaveAttribute('href', '/maintenance/immobilisations/fiche/imprimer');
    await expect(page.getByRole('link', { name: 'Saisir une fiche' })).toHaveAttribute('href', /\/maintenance\/immobilisations\/fiche\/saisir/);
    await expect(page.getByRole('form', { name: 'Déclarer une immobilisation' })).toHaveCount(0);
    expect(corps).toHaveLength(0);
  });

  test('cloture directe retiree : son adresse renvoie a la fiche de remise en service', async ({ page }) => {
    // D-143 : l'immobilisation n'est cloturee qu'a la validation de la fiche
    // FRET ; l'ancienne adresse de cloture n'offre plus de bouton Cloturer.
    await simulerApi(page, {
      profiles: PROFIL, vehicles: ENGINS, immobilisations: [OUVERTE],
      v_interventions_loueur: [{ id: 'x1', immobilisation_id: 'i1', statut: 'prise_en_charge' }],
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/immobilisations/i1/cloturer');
    await expect(page.getByRole('heading', { name: 'Remettre en service' })).toBeVisible();
    await expect(page.getByText(/La remise en service passe par la fiche de remise en service \(FRET\)/)).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer la fiche de remise en service' })).toHaveAttribute('href', '/maintenance/immobilisations/i1/remise-service');
    await expect(page.getByRole('button', { name: 'Clôturer' })).toHaveCount(0);
  });
});
