import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Fiches (socle D-138, moteur generique D-170 a D-176) avec l'API simulee.
// Plus de module « Fiches terrain » (D-139) : chaque fiche s'imprime et se
// saisit dans son module, au meme gabarit que le papier, et ne compte
// qu'apres validation par une autre personne. Les fiches saisies attendent
// dans « Mes validations ». Restent ici : la preparation d'une FC par
// l'ancienne page (cuve exigee), la saisie au gabarit (FC, FP generique) et
// la boite des fiches a valider.

const SHIFT = '00000000-0000-4000-a000-0000000000d1';
const aujourdhui = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};

const fiche = (id: string, numero: string, type: string, etat: string, extra: Record<string, unknown> = {}) => ({
  id, numero, type, date_fiche: aujourdhui(), site_id: SITE_MINE, shift_id: SHIFT, vehicle_id: type === 'rotations' ? 'v1' : null, driver_id: 'c1',
  stockage_id: type === 'carburant' ? 'cu1' : null, agent: 'Mamadou Pointeur', options: {},
  contenu: [], statut: 'preparee', etat, version: 3, nb_impressions: 1, brouillon: null,
  trip_id: null, prepare_le: new Date().toISOString(), remise_le: null, retournee_le: null, controle_le: null, nb_ecarts: null, ...extra,
});

const JEU = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine Nimba', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt', type: 'depot' }],
  work_shifts: [{ id: SHIFT, name: 'jour', display_name: 'Jour', start_time: '06:00:00', end_time: '18:00:00', shift_order: 1 }],
  vehicles: [
    { id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active', site_id: SITE_MINE },
    { id: 'e1', registration: 'CAT-980L-01', vehicle_type: 'loader', status: 'active', site_id: SITE_MINE },
  ],
  drivers: [{ id: 'c1', name: 'Alpha Test' }],
  stockages_carburant: [{ id: 'cu1', code: 'CUVE-1', libelle: 'Cuve principale', site_id: SITE_MINE }],
  societe: [{ raison_sociale: 'Kogon Mining SARL', rccm: null, nif: null, adresse: 'Conakry' }],
  fiches_terrain: [fiche('f3', 'FC-261117-001', 'carburant', 'remise_agent')],
  fiches_carburant_lignes: [], fiches_rotations_lignes: [], v_fiches_ecarts_courants: [], fiches_journal: [], pieces_jointes: [],
};

// Feuille renvoyee par fiche_feuille (gabarit unique, D-138) : en-tete de la fiche et gabarit.
const feuille = (f: { id: string; numero: string; type: string; module: string; engin?: string; vehicle_id?: string; cuve?: string },
  gabarit: Record<string, unknown>, generique: boolean) => ({
  fiche: {
    id: f.id, numero: f.numero, type: f.type, module: f.module, date_fiche: aujourdhui(), etat: 'imprimee', etat_visible: 'imprimee', version: 1,
    site_id: SITE_MINE, site: 'Mine Nimba', shift_id: SHIFT, shift: 'Jour', shift_debut: '06:00:00', poste_id: null, poste_date: null,
    vehicle_id: f.vehicle_id ?? null, engin: f.engin ?? null, driver_id: null, chauffeur: null, agent: 'Mamadou Pointeur', nb_impressions: 1,
    imprime_le: new Date().toISOString(), note: null, nb_ecarts: null, saisie_le: null, valide_le: null, motif_renvoi: null,
    saisie_par_moi: false, peut_ecrire: true, stockage_id: f.cuve ? 'cu1' : null, cuve: f.cuve ?? null,
  },
  societe: null, gabarit, prevues: [], lignes: [], ecarts: [],
  ...(generique ? { generique: { entete: {}, lignes: [] } } : {}),
});

const capturer = async (page: Page, fonction: string, reponse: unknown = null) => {
  const corps: Record<string, unknown>[] = [];
  await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { corps.push(route.request().postDataJSON()); return repondre(route, reponse); });
  return corps;
};

const aller = async (page: Page, adresse: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto(`/${adresse}`);
};

test.describe('Fiches (socle D-138, moteur generique D-170)', () => {
  test('ancienne liste des fiches : renvoi vers Mes validations, fiche saisie a valider ouverte', async ({ page }) => {
    await simulerApi(page, {
      ...JEU,
      fiches_terrain: [fiche('f1', 'FR-261117-001', 'rotations', 'saisie_terminee')],
      v_fiches_origine: [{ fiche_id: 'f1', numero: 'FR-261117-001', type: 'rotations', module: 'trips', site: 'Mine Nimba', date_fiche: aujourdhui(),
        etat: 'saisie_terminee', saisie_par: null, saisie_par_nom: 'Ibrahima Agent', saisie_le: new Date().toISOString(), engin: 'RC-1001', voyage: null, cuve: null }],
    });
    // Lot T3 : la fiche a valider vient de la file serveur mes_validations
    // (separation des taches appliquee par le serveur), avec son lien.
    await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, [
      { categorie: 'Fiches', objet: 'Fiche à valider', reference: 'FR-261117-001', detail: 'FR', depuis: new Date().toISOString(), ecran: 'fiches',
        objet_id: 'f1', role_attendu: 'Écriture du module trips, autre personne que le saisisseur', lien: '#/fiches/f1', age_heures: 0 },
    ]));
    await aller(page, '#/fiches');
    await expect(page).toHaveURL(/\/validations/);
    await expect(page.getByRole('heading', { name: 'Mes validations' })).toBeVisible();
    await expect(page.getByRole('heading', { name: 'Fiches (1)' })).toBeVisible();
    await page.getByRole('link', { name: 'Traiter Fiche à valider FR-261117-001' }).click();
    await expect(page).toHaveURL(/\/operations\/fiches\/f1/);
    await expect(page.getByRole('article', { name: 'Fiche FR-261117-001' })).toBeVisible();
  });

  test('fiche carburant : cuve exigee, creee par creer_fiche', async ({ page }) => {
    await simulerApi(page, JEU);
    const creees = await capturer(page, 'creer_fiche', 'f3');
    await aller(page, '#/fiches/nouveau');
    const form = page.getByRole('form', { name: 'Préparer des fiches' });
    await form.getByLabel('Type de fiche *').selectOption('carburant');
    await form.getByRole('button', { name: 'Créer la fiche' }).click();
    await expect(form).toContainText('Cuve requise pour une fiche carburant');
    expect(creees.length).toBe(0);
    await form.getByLabel('Cuve *').selectOption({ label: 'CUVE-1 Cuve principale' });
    await form.getByRole('button', { name: 'Créer la fiche' }).click();
    await expect.poll(() => creees.length).toBe(1);
    expect(creees[0]).toMatchObject({ p_type: 'carburant', p_stockage_id: 'cu1', p_site_id: SITE_MINE });
  });

  test('fiche generique FP : impression dans Vehicules et engins, puis saisie au gabarit, rien d\'applique', async ({ page }) => {
    // D-171 : la FP passe au moteur generique ; l'ancienne page de saisie
    // (#/fiches/<id>/saisir-pointage) renvoie a la saisie du module.
    const gabarit = {
      code: 'FP', version: 3, nom: 'Fiche de pointage des engins', orientation: 'paysage', objectif: null,
      sections: [
        { type: 'entete', champs: ['fiche', 'date', 'site', 'poste', 'engin', 'agent'] },
        { type: 'grille', lignes_libres: 2, colonnes: [
          { cle: 'rang', libelle: 'N°', type: 'rang' },
          { cle: 'operateur', libelle: 'Opérateur', type: 'texte' },
          { cle: 'index_debut', libelle: 'Horamètre début', type: 'compteur' },
          { cle: 'index_fin', libelle: 'Horamètre fin', type: 'compteur' },
          { cle: 'cause_arret', libelle: 'Cause de l\'arrêt', type: 'texte', options: [{ valeur: 'panne', libelle: 'Panne' }, { valeur: 'attente', libelle: 'Attente' }] },
        ] },
        { type: 'observations', libelle: 'Observations' },
      ],
    };
    const fp = feuille({ id: 'f2', numero: 'FP-261117-001', type: 'pointage_engins', module: 'maintenance', engin: 'CAT-980L-01', vehicle_id: 'e1' }, gabarit, true);
    await simulerApi(page, { ...JEU, fiches_terrain: [fiche('f2', 'FP-261117-001', 'pointage_engins', 'retournee', { vehicle_id: 'e1' })] });
    const impressions = await capturer(page, 'imprimer_fiche', { fiche_id: 'f2', numero: 'FP-261117-001' });
    await capturer(page, 'fiche_feuille', fp);
    await capturer(page, 'trouver_fiche', 'f2');
    const saisies = await capturer(page, 'saisir_fiche_generique', { ecarts: 0 });
    const pointagesDirects = await capturer(page, 'saisir_pointage_fiche', 'p1');

    // Geste 1 : impression dans le module, engin prerempli, poste exige.
    await aller(page, '#/vehicles/fiche/imprimer?code=FP&engin=e1');
    await expect(page.getByRole('heading', { name: 'Imprimer une fiche de pointage (FP)' })).toBeVisible();
    const imprimer = page.getByRole('button', { name: 'Imprimer la fiche' });
    await page.getByLabel('Site', { exact: true }).selectOption(SITE_MINE);
    await expect(imprimer).toBeDisabled();
    await page.getByLabel('Poste', { exact: true }).selectOption(SHIFT);
    await imprimer.click();
    await expect.poll(() => impressions.length).toBe(1);
    expect(impressions[0]).toMatchObject({ p_type: 'pointage_engins', p_site_id: SITE_MINE, p_shift_id: SHIFT, p_vehicle_id: 'e1', p_objet_type: 'engin', p_objet_id: 'e1' });
    const papier = page.getByRole('article', { name: 'Fiche FP-261117-001' });
    await expect(papier).toContainText('Fiche de pointage des engins');
    await expect(papier).toContainText('CAT-980L-01');
    await expect(papier).toContainText('☐ Panne');

    // Geste 3 : l'ancienne adresse de saisie renvoie a la saisie au gabarit du module.
    await aller(page, '#/fiches/f2/saisir-pointage');
    await expect(page).toHaveURL(/\/flotte\/engins\/fiche\/saisir\?numero=FP-261117-001/);
    await expect(page.getByRole('heading', { name: 'Saisir une fiche' })).toBeVisible();
    await page.getByLabel('Opérateur ligne 1').fill('Sekou Operateur');
    await page.getByLabel('Horamètre début ligne 1').fill('1200');
    await page.getByLabel('Horamètre fin ligne 1').fill('1208,5');
    await page.getByLabel('Cause de l\'arrêt ligne 2').selectOption('panne');
    await page.getByRole('button', { name: 'Enregistrer la saisie' }).click();
    await expect.poll(() => saisies.length).toBe(1);
    // Valeurs telles que lues sur la feuille, sans conversion ni valeur ajoutee.
    expect(saisies[0]).toMatchObject({
      p_fiche_id: 'f2', p_version: 1, p_entete: {}, p_observations: null, p_motif: null,
      p_lignes: [{ rang: 1, operateur: 'Sekou Operateur', index_debut: '1200', index_fin: '1208,5' }, { rang: 2, cause_arret: 'panne' }],
    });
    await expect(page.getByRole('status').filter({ hasText: 'Fiche FP-261117-001 saisie : 0 écart(s) au contrôle.' })).toBeVisible();
    // Rien n'est applique a la saisie : aucun pointage direct (D-138, D-170).
    expect(pointagesDirects).toHaveLength(0);
  });

  test('saisie FC au gabarit : distribution envoyee telle que lue, sans prix', async ({ page }) => {
    // D-140 : la FC se saisit au gabarit unique dans le module Carburant ;
    // l'ancienne page (#/fiches/<id>/saisir-carburant) y renvoie.
    const gabarit = {
      code: 'FC', version: 3, nom: 'Fiche de distribution de carburant', orientation: 'paysage', objectif: null,
      sections: [
        { type: 'releves', titre: 'Index de la pompe', champs: [{ cle: 'index_pompe_debut', libelle: 'Index début' }, { cle: 'index_pompe_fin', libelle: 'Index fin' }] },
        { type: 'grille', lignes_libres: 3, colonnes: [
          { cle: 'rang', libelle: 'N°', type: 'rang' },
          { cle: 'heure', libelle: 'Heure', type: 'heure' },
          { cle: 'engin', libelle: 'Engin', type: 'engin' },
          { cle: 'compteur', libelle: 'Compteur', type: 'compteur' },
          { cle: 'litres', libelle: 'Litres', type: 'litres' },
          { cle: 'signature', libelle: 'Signature', type: 'signature' },
        ] },
      ],
    };
    await simulerApi(page, { ...JEU, fiches_terrain: [fiche('f3', 'FC-261117-001', 'carburant', 'retournee')] });
    await capturer(page, 'trouver_fiche', 'f3');
    await capturer(page, 'fiche_feuille', feuille({ id: 'f3', numero: 'FC-261117-001', type: 'carburant', module: 'fuel', cuve: 'CUVE-1' }, gabarit, false));
    const saisies = await capturer(page, 'saisir_fiche_carburant', { ecarts: 1 });
    const anciennes = await capturer(page, 'saisir_ligne_carburant', 'l1');
    await aller(page, '#/fiches/f3/saisir-carburant');
    await expect(page).toHaveURL(/\/carburant\/distribution\/fiche\/saisir\?numero=FC-261117-001/);
    await page.getByLabel('Index début').fill('5000');
    await page.getByLabel('Index fin').fill('5180');
    await page.getByLabel('Heure ligne 1').fill('08:00');
    await page.getByLabel('Engin ligne 1').fill('CAT-980L-01');
    // D-233 : le compteur de l'engin est exige a chaque distribution.
    await page.getByLabel('Compteur ligne 1').fill('12450');
    await page.getByLabel('Litres ligne 1').fill('180');
    await page.getByLabel('Signature ligne 1').check();
    await page.getByRole('button', { name: 'Enregistrer la saisie' }).click();
    await expect.poll(() => saisies.length).toBe(1);
    expect(saisies[0]).toMatchObject({
      p_fiche_id: 'f3', p_version: 1, p_entete: { index_pompe_debut: '5000', index_pompe_fin: '5180' },
      p_lignes: [{ rang: 1, engin: 'CAT-980L-01', compteur: '12450', litres: '180', signature: true }],
    });
    const ligne = (saisies[0].p_lignes as Record<string, unknown>[])[0];
    expect(String(ligne.heure)).toMatch(/^\d{4}-\d{2}-\d{2}T/);
    expect(Object.keys(ligne).some((k) => /prix|montant|cout/.test(k))).toBe(false);
    expect(anciennes).toHaveLength(0);
  });
});
