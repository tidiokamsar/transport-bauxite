import { expect, test } from '@playwright/test';
import { ADMIN, PROFIL, SITE_DEPOT, SITE_MINE, aujourdhuiA, repondre, simulerApi } from './api-simulee';

// Lot T3, restes (D-196) avec l'API simulee : statut administratif dans
// l'en-tete de la fiche du voyage (pieces manquantes et lien vers l'action),
// page des delais des fiches (administrateur, motif obligatoire, journal,
// aucune valeur par defaut). Le serveur reste juge.

const voyage = {
  id: 't1', reference: 'VYG-T3R-001', planned_date: aujourdhuiA(6).slice(0, 10), vehicle_id: 'v1', driver_id: 'c1',
  loader_vehicle_id: null, departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, shift_id: 's1', etat: 'DELIVERED',
  etat_modifie_le: aujourdhuiA(7), net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null,
  actual_departure_time: null, actual_arrival_time: null, notes: null,
};

test.describe('Lot T3 : statut administratif et delais', () => {
  test('en-tete du voyage : statut, pieces manquantes et lien vers l\'action', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      sites: [{ id: SITE_MINE, name: 'Mine' }, { id: SITE_DEPOT, name: 'Port' }],
      vehicles: [{ id: 'v1', registration: 'RC-1001' }],
      drivers: [{ id: 'c1', name: 'Chauffeur Test' }],
      trips: [voyage],
      v_voyages_fiches: [{ trip_id: 't1', fiche_id: 'f1', numero: 'FR-261123-001', etat: 'a_controler' }],
      v_rotations_statut: [{ trip_id: 't1', statut_administratif: 'incomplete', pieces_manquantes: ['FR non validée', 'Distance non validée'],
        controles_ouverts: ['FR saisie à valider'], cloture_possible: false }],
    });
    await page.setViewportSize({ width: 1280, height: 1000 });
    await page.goto('/operations/voyages/t1');
    const fiche = page.getByRole('article', { name: 'Fiche VYG-T3R-001' });
    const statut = fiche.getByLabel('Statut administratif');
    await expect(statut).toContainText('Incomplète');
    await expect(statut).toContainText('FR non validée');
    await expect(statut).toContainText('Distance non validée');
    await expect(statut.getByRole('link', { name: 'Valider la distance' })).toHaveAttribute('href', '/operations/kilometrage');
    await expect(statut.getByRole('link', { name: 'Ouvrir la fiche de rotation (FR)' })).toHaveAttribute('href', /f1/);
  });

  test('delais : aucune valeur par defaut, motif obligatoire, ecriture serveur, journal visible', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL,
      v_delais_fiches: [
        { code: 'fr', nom: 'Fiche de rotation', module: 'trips', etape: 'retour', rang: 1, cle: 'delai_fiche_fr_retour_h', delai_heures: null, modifie_le: null },
        { code: 'fr', nom: 'Fiche de rotation', module: 'trips', etape: 'saisie', rang: 2, cle: 'delai_fiche_fr_saisie_h', delai_heures: 24, modifie_le: null },
        { code: 'fr', nom: 'Fiche de rotation', module: 'trips', etape: 'validation', rang: 3, cle: 'delai_fiche_fr_validation_h', delai_heures: null, modifie_le: null },
      ],
      journal_delais_fiches: [{ id: 1, cle: 'delai_fiche_fr_saisie_h', avant: null, apres: 24, motif: 'Consigne du chef d\'exploitation', auteur: ADMIN, le: aujourdhuiA(8) }],
    });
    let corps: Record<string, unknown> | null = null;
    await page.route('**/rest/v1/rpc/definir_delai_fiche', (route) => { corps = route.request().postDataJSON(); return repondre(route, null); });
    await page.setViewportSize({ width: 1280, height: 1000 });
    await page.goto('/admin/delais');
    await expect(page.getByRole('heading', { name: 'Délais des fiches' })).toBeVisible();
    await expect(page.getByRole('cell', { name: /^24 h/ })).toBeVisible();
    await expect(page.getByText('Consigne du chef d\'exploitation')).toBeVisible();

    await page.getByRole('button', { name: 'Modifier le délai de retour FR' }).click();
    const f = page.getByRole('form', { name: 'Saisie du délai' });
    // Aucune valeur pre-remplie.
    await expect(f.getByLabel(/Délai en heures/)).toHaveValue('');
    await f.getByLabel(/Délai en heures/).fill('12');
    await expect(page.getByRole('button', { name: 'Enregistrer' })).toBeDisabled();
    await f.getByLabel(/Motif/).fill('Retour des fiches le jour même');
    await page.getByRole('button', { name: 'Enregistrer' }).click();
    await expect.poll(() => corps).toEqual({ p_code: 'fr', p_etape: 'retour', p_heures: 12, p_motif: 'Retour des fiches le jour même' });
  });
});
