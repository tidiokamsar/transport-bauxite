import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { expect, test, type Page } from '@playwright/test';
import { ADMIN, SITE_DEPOT, SITE_MINE, repondre, simulerApi, type Jeu } from './api-simulee';

// Saisies rapides (lot S3, D-262 proposee), API simulee, telephone 375 x 812.
// Droits de chaque compte : matrice role x module extraite de la base
// rejouee (docs/simplification/donnees/matrice-roles.json). On verifie que
// chaque ecran deduit ce qu'il peut (camion, voyage, etapes, moment), que
// les ecritures passent par les fonctions serveur existantes avec les bons
// arguments, et que la photo du justificatif est au premier plan.

interface Droit { role: string; module: string }
const MATRICE = JSON.parse(readFileSync(join(process.cwd(), 'docs', 'simplification', 'donnees', 'matrice-roles.json'), 'utf-8')) as { droits: Droit[] };

const jour = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};
const voyage = (id: string, reference: string, etat: string, vehicule: string) => ({
  id, reference, planned_date: jour(), etat, vehicle_id: vehicule, driver_id: 'c1', departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, etat_modifie_le: null,
});

const jeu = (role: string, extra: Jeu = {}): Jeu => ({
  profiles: [{ id: ADMIN, role, full_name: 'Compte Test', status: 'active', site_id: null }],
  role_permissions: MATRICE.droits.filter((d) => d.role === role),
  notifications: [],
  sites: [{ id: SITE_MINE, name: 'Mine (test)', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt (test)', type: 'depot' }],
  vehicles: [{ id: 'v1', registration: 'RC-1001', site_id: SITE_MINE }, { id: 'v2', registration: 'RC-1002', site_id: SITE_MINE }],
  drivers: [{ id: 'c1', name: 'Mamadou Test' }],
  trips: [voyage('t1', 'VYG-T-001', 'ASSIGNED', 'v1'), voyage('t2', 'VYG-T-002', 'LOADED', 'v2')],
  pieces_jointes: [],
  ...extra,
});

// Les routes posees apres simulerApi priment (Playwright : la derniere route enregistree repond).
const preparer = async (page: Page, role: string, extra: Jeu = {}) => {
  await simulerApi(page, jeu(role, extra));
  await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, []));
};
const aller = async (page: Page, adresse: string) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await page.goto(adresse);
};
const ouvrir = async (page: Page, role: string, adresse: string, extra: Jeu = {}) => {
  await preparer(page, role, extra);
  await aller(page, adresse);
};

const capturer = async (page: Page, fonction: string, reponse: unknown = null) => {
  const appels: Record<string, unknown>[] = [];
  await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push(route.request().postDataJSON()); return repondre(route, reponse); });
  return appels;
};

test.describe('Saisies rapides (S3)', () => {
  test('declarer un chargement : voyage deduit, trois etapes par avancer_voyage, observation sur la derniere', async ({ page }) => {
    await preparer(page, 'operations_manager');
    const appels = await capturer(page, 'avancer_voyage');
    await aller(page, '/saisie-rapide/chargement');
    await expect(page.getByRole('heading', { name: 'Déclarer un chargement', level: 1 })).toBeVisible({ timeout: 60_000 });
    // Seul le camion qui a un voyage affecte a charger est propose.
    const camions = page.getByRole('list', { name: 'Camions' });
    await expect(camions.getByRole('button')).toHaveCount(1);
    await camions.getByRole('button', { name: /RC-1001/ }).click();
    await expect(page.locator('[data-voyage="t1"]')).toContainText('VYG-T-001');
    await expect(page.locator('[data-voyage="t1"]')).toContainText('Mamadou Test');
    // Photo au premier plan : le champ de fichier precede les heures.
    const photo = page.getByRole('region', { name: '3. Photo du justificatif' });
    await expect(photo.getByLabel('Fichier à joindre')).toBeVisible();
    const heures = page.getByRole('region', { name: '4. Heures et observation' });
    for (const l of ['Arrivé au chargement', 'Début du chargement', 'Fin du chargement']) await expect(heures.getByLabel(l)).not.toHaveValue('');
    await heures.getByLabel('Observation (facultatif)').fill('Chargement sans attente');
    // Bouton d'enregistrement fixe en bas de l'ecran, de 48 px au moins.
    const bouton = page.getByRole('button', { name: /Enregistrer le chargement \(3 étapes\)/ });
    expect((await bouton.boundingBox())?.height ?? 0).toBeGreaterThanOrEqual(48);
    await bouton.click();
    await expect.poll(() => appels.length).toBe(3);
    expect(appels.map((a) => a.p_etat)).toEqual(['AT_LOADING', 'LOADING', 'LOADED']);
    expect(appels.every((a) => a.p_trip_id === 't1')).toBe(true);
    expect(appels.map((a) => a.p_note)).toEqual([null, null, 'Chargement sans attente']);
    // Jamais de pesee KOGON : aucune donnee de poids envoyee.
    expect(appels.every((a) => JSON.stringify(a.p_donnees) === '{}')).toBe(true);
    await expect(page.getByRole('status').filter({ hasText: 'Enregistré' })).toBeVisible();
  });

  test('une etape refusee par le serveur arrete la suite et le dit', async ({ page }) => {
    let n = 0;
    await preparer(page, 'operations_manager');
    await page.route('**/rest/v1/rpc/avancer_voyage', (route) => {
      n += 1;
      return n === 2
        ? route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ code: '22023', message: 'Heure anterieure au dernier evenement du voyage' }) })
        : repondre(route, null);
    });
    await aller(page, '/saisie-rapide/chargement?camion=v1');
    await page.getByRole('button', { name: /Enregistrer le chargement/ }).click({ timeout: 60_000 });
    await expect(page.getByRole('status').filter({ hasText: 'Enregistré : Au chargement' })).toBeVisible();
    await expect(page.getByText(/« Début du chargement » refusée/)).toBeVisible();
    expect(n).toBe(2);
  });

  test('declarer un dechargement depuis la fiche d\'un camion charge', async ({ page }) => {
    await preparer(page, 'logistician');
    const appels = await capturer(page, 'avancer_voyage');
    await aller(page, '/saisie-rapide/dechargement?camion=v2');
    await expect(page.locator('[data-camion-choisi="v2"]')).toContainText('RC-1002', { timeout: 60_000 });
    await page.getByRole('button', { name: /Enregistrer le déchargement \(4 étapes\)/ }).click();
    await expect.poll(() => appels.length).toBe(4);
    expect(appels.map((a) => a.p_etat)).toEqual(['IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING', 'DELIVERED']);
  });

  test('releve kilometrique : moment deduit du voyage, compteur au clavier numerique', async ({ page }) => {
    await preparer(page, 'operations_manager', { v_releves_compteur: [] });
    const appels = await capturer(page, 'saisir_releve_compteur', 'r1');
    await page.route('**/rest/v1/rpc/dernier_compteur_engin', (route) => repondre(route, { valeur: 120000, source: 'fiche', releve_le: null }));
    await aller(page, '/saisie-rapide/releve-km?camion=v2');
    await expect(page.getByRole('button', { name: 'Départ chargé' })).toHaveAttribute('aria-pressed', 'true', { timeout: 60_000 });
    const compteur = page.getByLabel('Compteur (km) *');
    await expect(compteur).toHaveAttribute('inputmode', 'numeric');
    await compteur.fill('120 450');
    await page.getByRole('button', { name: 'Enregistrer le relevé' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_vehicle_id: 'v2', p_trip_id: 't2', p_moment: 'depart_charge', p_valeur: 120450, p_source: 'saisie' });
    // Releve recu : la photo du compteur se joint au releve.
    await expect(page.getByRole('region', { name: '3. Photo du compteur' }).getByLabel('Fichier à joindre')).toBeVisible();
  });

  test('FKM versionné : saisie hors ligne et envoi au retour du réseau', async ({ page, context }) => {
    const fonction = 'soumettre_fiche_fkm_voyage';
    await preparer(page, 'operations_manager', { v_releves_compteur: [], sync_operations_autorisees: [{ fonction }] });
    await page.route('**/rest/v1/rpc/versions_fkm_compatibles', (route) => repondre(route, [2, 1]));
    const operations: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/synchroniser_saisies_mobile', (route) => {
      const lot = route.request().postDataJSON().p_operations;
      operations.push(...lot);
      return repondre(route, lot.map((op: { client_id: string }) => ({
        client_id: op.client_id, accuse: 'accepte', resultat: 'r1',
      })));
    });
    await aller(page, '/saisie-rapide/releve-km?camion=v2&fiche=FKM-VOYAGE');
    await expect(page.getByRole('button', { name: 'Départ chargé' })).toHaveAttribute('aria-pressed', 'true', { timeout: 60_000 });
    const compteur = page.getByLabel('Compteur (km) *');
    await compteur.fill('120450');
    await context.setOffline(true);
    await page.getByRole('button', { name: 'Enregistrer le relevé' }).click();
    await expect(page.getByText(/Relevé gardé sur ce poste/)).toBeVisible();
    expect(operations).toHaveLength(0);
    await context.setOffline(false);
    await expect.poll(() => operations.length).toBe(1);
    await page.reload();
    expect(operations).toEqual([expect.objectContaining({
      fonction, args: expect.objectContaining({ p_version: 2, p_client_id: expect.any(String), p_trip_id: 't2', p_valeur: 120450 }),
    })]);
  });

  test('signaler une panne : camion du contexte, categorie et gravite en un toucher, photo ensuite', async ({ page }) => {
    await preparer(page, 'driver');
    const appels = await capturer(page, 'creer_demande_atelier', 'd1');
    await aller(page, '/saisie-rapide/panne?camion=v1');
    await expect(page.locator('[data-camion-choisi="v1"]')).toContainText('RC-1001', { timeout: 60_000 });
    await page.getByRole('button', { name: 'Freinage' }).click();
    await page.getByRole('button', { name: 'Élevée' }).click();
    await page.getByLabel('Ce que vous constatez *').fill('Freins qui chauffent dans la descente');
    await page.getByRole('button', { name: 'Envoyer à l\'atelier' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_vehicle_id: 'v1', p_categorie: 'freinage', p_gravite: 'elevee', p_immobilisant: false });
    await expect(page.getByRole('region', { name: '3. Photo de la panne' }).getByLabel('Fichier à joindre')).toBeVisible();
  });

  test('pleins du poste : la fiche de distribution du jour ouvre sa saisie avec son numero', async ({ page }) => {
    await ouvrir(page, 'logistician', '/saisie-rapide/pleins', {
      fiches_terrain: [{ id: 'f1', numero: 'FC-261129-001', etat: 'remise_agent', date_fiche: jour(), stockage_id: 's1', vehicle_id: null }],
      stockages_carburant: [{ id: 's1', code: 'CUVE-01' }],
    });
    const lien = page.getByRole('link', { name: /FC-261129-001/ });
    await expect(lien).toContainText('cuve CUVE-01', { timeout: 60_000 });
    await expect(lien).toHaveAttribute('href', /\/carburant\/distribution\/fiche\/saisir\?numero=FC-261129-001/);
  });

  test('page Saisies rapides et Mon travail : seules les operations permises au role', async ({ page }) => {
    await ouvrir(page, 'driver', '/saisie-rapide');
    const liste = page.getByRole('region', { name: 'Choisir une opération' });
    await expect(liste.getByRole('link')).toHaveCount(1, { timeout: 60_000 });
    await expect(liste.getByRole('link', { name: /Signaler une panne/ })).toBeVisible();

    await ouvrir(page, 'operations_manager', '/mon-travail');
    const rapides = page.getByRole('region', { name: 'Saisies rapides' });
    await expect(rapides.getByRole('link', { name: /Déclarer un chargement/ })).toBeVisible({ timeout: 60_000 });
    await expect(rapides.getByRole('link', { name: /Signaler une panne/ })).toBeVisible();
    // Sur telephone, seule « À faire maintenant » est depliee a l'arrivee.
    await expect(page.locator('details').filter({ hasText: 'À faire maintenant' }).first()).toHaveAttribute('open', '');
    await expect(page.locator('details').filter({ hasText: 'En cours' }).first()).not.toHaveAttribute('open', '');
  });

  test('fiche du camion : saisies rapides avec le camion deja choisi', async ({ page }) => {
    await ouvrir(page, 'operations_manager', '/flotte/engins/v1', {
      v_vehicules: [{ id: 'v1', registration: 'RC-1001', brand_model: 'Camion de test', vehicle_type: 'tipper', capacity_tonnes: 30, status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE }],
    });
    const bloc = page.getByRole('region', { name: 'Saisies rapides pour cet engin' });
    await expect(bloc.getByRole('link', { name: /Déclarer un chargement/ })).toHaveAttribute('href', /\/saisie-rapide\/chargement\?camion=v1/, { timeout: 60_000 });
  });
});
