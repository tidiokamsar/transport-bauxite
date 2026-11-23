import { expect, test, type Page } from '@playwright/test';
import { PROFIL, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Fenetres modales (composant commun ui/Fenetre) avec l'API simulee : sur
// ecran portable (1366x768) et sur telephone (375x667), le bouton principal
// du pied reste dans l'ecran, la fenetre ne depasse pas la hauteur visible et
// seul son contenu defile. Defaut d'origine : « Definir un objectif » dont
// les boutons Enregistrer et Annuler sortaient de l'ecran. Chauffeur, engin
// et site ne s'ouvrent plus en fenetre mais en page (D-090, e2e/pages-standard) ;
// la saisie d'un plein non plus (D-090, complement J2, e2e/analyses).

const JEU = {
  profiles: PROFIL,
  sites: [
    { id: SITE_MINE, name: 'Mine Nimba', type: 'mine' },
    { id: SITE_DEPOT, name: 'Dépôt', type: 'depot' },
  ],
  work_shifts: [{ id: 's1', name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  vehicles: [{ id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active', site_id: SITE_MINE }],
  drivers: [],
  fuel_transactions: [],
  stockages_carburant: [],
};

const ECRANS = [
  { largeur: 1366, hauteur: 768, nom: 'portable' },
  { largeur: 375, hauteur: 667, nom: 'téléphone' },
];

/** Navigation sur grand ecran (menu lateral visible), puis taille cible avant l'ouverture. */
const aller = async (page: Page, groupe: string | null, vue: string, largeur: number, hauteur: number) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Paramètres', exact: true }).waitFor();
  const cible = page.getByRole('button', { name: vue, exact: true }).first();
  await cible.click();
  await page.setViewportSize({ width: largeur, height: hauteur });
};

/** Page dediee : titre h1, aucune fenetre superposee, bouton principal atteignable. */
const verifierPage = async (page: Page, principal: string) => {
  await expect(page.getByRole('heading', { level: 1 }).last()).toBeVisible();
  await expect(page.getByRole('dialog')).toHaveCount(0);
  const bouton = page.getByRole('button', { name: principal, exact: true });
  await bouton.scrollIntoViewIfNeeded();
  await expect(bouton).toBeInViewport();
  // PageFormulaire (lot T4 restes) : Annuler ramene a la liste, garde de sortie.
  await expect(page.getByRole('button', { name: 'Annuler' })).toBeVisible();
};

for (const { largeur, hauteur, nom } of ECRANS) {
  test.describe(`Fenêtres sur ${nom} (${largeur}x${hauteur})`, () => {
    test.beforeEach(async ({ page }) => { await simulerApi(page, JEU); });

    // Lot T4 : creation de voyage et compte utilisateur sont des pages dediees
    // (adresse propre, aucune superposition), plus des fenetres.
    test('nouveau voyage en page', async ({ page }) => {
      await aller(page, null, 'Voyages & Rotations', largeur, hauteur);
      await page.getByRole('button', { name: 'Nouveau voyage' }).click();
      await expect(page).toHaveURL(/\/operations\/voyages\/nouveau/);
      await verifierPage(page, 'Créer le voyage');
    });

    test('utilisateur en page', async ({ page }) => {
      await aller(page, null, 'Paramètres', largeur, hauteur);
      await page.getByRole('button', { name: 'Ajouter utilisateur' }).click();
      await expect(page).toHaveURL(/\/admin\/utilisateurs\/nouveau/);
      await verifierPage(page, 'Créer');
    });
  });
}
