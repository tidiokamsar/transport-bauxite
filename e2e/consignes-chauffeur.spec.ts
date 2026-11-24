import { expect, test, type Page } from '@playwright/test';
import { aujourdhuiA, ilYa, PROFIL, repondre, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Consignes du dispatch au chauffeur (D-215) avec l'API simulee : encart de la
// fiche du voyage, envoi par envoyer_consigne_chauffeur, historique lu / non lu
// avec l'heure de lecture, annulation motivee, refus du serveur rendu tel quel.
// L'ecran n'ecrit rien d'autre que par ces fonctions.

const JOUR = aujourdhuiA(6).slice(0, 10);

const consigne = (id: string, extra: Record<string, unknown> = {}) => ({
  id, groupe_id: `g-${id}`, cible: 'voyage', vehicle_id: 'v1', immatriculation: 'RC-2001', trip_id: 't1', trip_reference: 'VYG-CSG-001',
  poste_id: null, site_nom: 'Mine', categorie: 'itineraire', texte: 'Passer par la piste nord', emise_par_nom: 'Pointeur Test',
  emise_le: ilYa(60), expire_le: aujourdhuiA(20), expiree: false, annulee_le: null, annulee_par_nom: null, motif_annulation: null,
  lu_le: null, lu_recu_le: null, lu_par_chauffeur_nom: null, ...extra,
});

const CONSIGNES = [
  consigne('k1'),
  consigne('k2', { categorie: 'securite', texte: 'Pluie : 30 km/h', lu_le: ilYa(30), lu_recu_le: ilYa(29), lu_par_chauffeur_nom: 'Mamadou Test' }),
  consigne('k9', { trip_id: 't9', trip_reference: 'VYG-AUTRE', texte: 'Consigne d\'un autre voyage' }),
];

const capturer = async (page: Page, fonction: string, reponse: unknown = null) => {
  const corps: Record<string, unknown>[] = [];
  await page.route(`**/rest/v1/rpc/${fonction}`, (route) => {
    corps.push(route.request().postDataJSON());
    return repondre(route, reponse);
  });
  return corps;
};

const ouvrirFiche = async (page: Page) => {
  await simulerApi(page, {
    profiles: PROFIL,
    sites: [{ id: SITE_MINE, name: 'Mine Nimba', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt CBG', type: 'depot' }],
    vehicles: [{ id: 'v1', registration: 'RC-2001', vehicle_type: 'tipper', status: 'active' }],
    drivers: [{ id: 'c1', name: 'Mamadou Test', status: 'active' }],
    trips: [{ id: 't1', reference: 'VYG-CSG-001', planned_date: JOUR, vehicle_id: 'v1', driver_id: 'c1', loader_vehicle_id: null,
      departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, shift_id: null, etat: 'ASSIGNED', etat_modifie_le: aujourdhuiA(6),
      net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null, actual_departure_time: null,
      actual_arrival_time: null, notes: null, shift_sequence: 1, estimated_distance_km: 40 }],
    v_journal_voyage: [],
    v_etapes_voyage_a_confirmer: [],
    v_consignes_chauffeur: CONSIGNES,
  });
  await capturer(page, 'controles_voyage', []);
};

test.describe('Consignes au chauffeur (D-215)', () => {
  test('fiche du voyage : historique du seul voyage, lu avec l\'heure, non lu', async ({ page }) => {
    await ouvrirFiche(page);
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/trips/t1');
    const liste = page.getByRole('list', { name: 'Historique des consignes' });
    await expect(liste).toBeVisible();
    await expect(liste).not.toContainText('VYG-AUTRE');
    const nonLue = liste.getByRole('listitem').filter({ hasText: 'Passer par la piste nord' });
    await expect(nonLue).toContainText('Non lue');
    await expect(nonLue).toContainText('camion RC-2001 (voyage VYG-CSG-001)');
    const lue = liste.getByRole('listitem').filter({ hasText: 'Pluie : 30 km/h' });
    await expect(lue).toContainText(/Lue le .* par Mamadou Test/);
  });

  test('envoi : texte obligatoire, motif et duree transmis au serveur', async ({ page }) => {
    await ouvrirFiche(page);
    const envois = await capturer(page, 'envoyer_consigne_chauffeur', { groupe_id: 'g', cible: 'voyage', camions: 1 });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/trips/t1');
    const envoyer = page.getByRole('button', { name: 'Envoyer', exact: true });
    await expect(envoyer).toBeDisabled();
    await page.getByRole('combobox', { name: 'Motif de la consigne' }).selectOption('attente');
    await page.getByRole('combobox', { name: 'Durée de validité' }).selectOption('6');
    await page.getByRole('textbox', { name: 'Texte de la consigne' }).fill('  Attendre au parc avant le chargement ');
    await envoyer.click();
    await expect.poll(() => envois.length).toBe(1);
    expect(envois[0]).toEqual({ p_categorie: 'attente', p_texte: 'Attendre au parc avant le chargement', p_duree_heures: 6, p_trip_id: 't1' });
    await expect(page.getByRole('status').filter({ hasText: 'Consigne envoyée à 1 camion(s)' })).toBeVisible();
  });

  test('refus du serveur affiche ; annulation avec motif obligatoire', async ({ page }) => {
    await ouvrirFiche(page);
    await page.route('**/rest/v1/rpc/envoyer_consigne_chauffeur', (route) => route.fulfill({ status: 400, contentType: 'application/json',
      body: JSON.stringify({ code: 'P0002', message: 'Voyage introuvable' }) }));
    const annulations = await capturer(page, 'annuler_consigne_chauffeur');
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/trips/t1');
    await page.getByRole('textbox', { name: 'Texte de la consigne' }).fill('Consigne hors perimetre');
    await page.getByRole('button', { name: 'Envoyer', exact: true }).click();
    await expect(page.getByRole('alert').filter({ hasText: 'Envoi refusé' })).toContainText('Voyage introuvable');

    await page.getByRole('button', { name: 'Annuler la consigne Passer par la piste nord' }).click();
    const motif = page.getByRole('textbox', { name: 'Motif d\'annulation Passer par la piste nord' });
    const valider = page.getByRole('button', { name: 'Confirmer l\'annulation' });
    await motif.fill('non');
    await expect(valider).toBeDisabled();
    await motif.fill('Pont rouvert, piste normale');
    await valider.click();
    await expect.poll(() => annulations.length).toBe(1);
    expect(annulations[0]).toEqual({ p_id: 'k1', p_motif: 'Pont rouvert, piste normale' });
  });
});
