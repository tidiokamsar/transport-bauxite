import { expect, test, type Page } from '@playwright/test';
import { ADMIN, PROFIL, repondre, simulerApi, menuLateral } from './api-simulee';

// Interventions du loueur (D-049) avec l'API simulee, aux pages standard
// (D-090) : retard signale, remise en service par la fiche FRET (D-143),
// demande par la seule fiche FM (D-180), refus de la decision par
// la personne qui a saisi la fin.

const ilYa = (h: number) => new Date(Date.now() - h * 3600_000).toISOString();
const INTERVENTION = {
  id: 'i1', numero: 'INT-2026-00001', immobilisation_id: 'm2', vehicle_id: 'v2', statut: 'terminee', demande_le: ilYa(11), canal: 'courriel',
  reference_demande: 'KM/MNT/001', description: 'Moteur', delai_contractuel_heures: 4, technicien: 'Technicien Neemba',
  prise_en_charge_le: ilYa(5), fin_le: ilYa(1), rapport: 'Injecteur remplacé', remise_validee_le: null, demande_par: null, fin_saisie_par: null, valide_par: null,
  delai_heures: 6, en_retard: true, duree_intervention_heures: 4,
};
const jeu = {
  profiles: PROFIL,
  immobilisations: [
    { id: 'm1', vehicle_id: 'v1', debut: ilYa(10), cause: 'panne', imputation: 'loueur', description: 'Fuite hydraulique', statut: 'ouverte' },
    { id: 'm2', vehicle_id: 'v2', debut: ilYa(12), cause: 'panne', imputation: 'loueur', description: 'Moteur', statut: 'ouverte' },
  ],
  v_interventions_loueur: [INTERVENTION],
  interventions_pieces: [{ id: 'p1', intervention_id: 'i1', designation: 'Injecteur', reference: 'INJ-7', quantite: 1, fournie_par: 'loueur' }],
  interventions_journal: [{ id: 1, intervention_id: 'i1', action: 'demande', etat_avant: null, etat_apres: 'demandee', motif: null, auteur: null, cree_le: ilYa(11) }],
  vehicles: [{ id: 'v1', registration: 'CHG-01' }, { id: 'v2', registration: 'PEL-01' }],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await menuLateral(page, 'Interventions Neemba');
};

test.describe('Interventions du loueur', () => {
  test('retard signale, remise en service par la fiche FRET, demande depuis une immobilisation', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['demander_intervention_loueur', 'valider_remise_en_service']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, 'ok'); });
    }
    await ouvrir(page);
    await expect(page.getByRole('table').getByText('Délai contractuel dépassé')).toBeVisible();
    await page.getByRole('button', { name: 'Fiche INT-2026-00001' }).click();
    await expect(page).toHaveURL(/\/maintenance\/interventions\/i1$/);
    const fiche = page.getByRole('article', { name: 'Fiche INT-2026-00001 · PEL-01' });
    await expect(fiche.getByText('Injecteur remplacé')).toBeVisible();
    await fiche.getByRole('tab', { name: /Pièces remplacées/ }).click();
    await expect(fiche.getByText('INJ-7')).toBeVisible();

    // D-143 : la remise en service se valide par la fiche FRET (une seule porte),
    // imprimee depuis l'immobilisation d'origine ; rien n'est decide ici.
    await fiche.getByRole('link', { name: 'Imprimer / Saisir la fiche de remise en service' }).click();
    await expect(page).toHaveURL(/\/maintenance\/immobilisations\/m2\/remise-service$/);
    expect(appels).toHaveLength(0);

    // D-180 : la demande se saisit par la seule fiche FM, imprimee depuis l'immobilisation.
    await page.goto('/#/interventions-loueur');
    await expect(page.getByRole('link', { name: 'Demander l\'intervention CHG-01' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer la demande d\'intervention à Neemba CHG-01' })).toHaveAttribute('href', '/maintenance/immobilisations/m1/demande-neemba');
    await expect(page.getByRole('note').filter({ hasText: "se saisissent par la demande d'intervention à Neemba (FM)" })).toBeVisible();
    await page.goto('/#/interventions-loueur/nouveau?immobilisation=m1');
    await expect(page.getByRole('form', { name: 'Demande d\'intervention' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer la demande d\'intervention à Neemba (FM)' })).toHaveAttribute('href', '/maintenance/immobilisations/m1/demande-neemba');
    expect(appels).toHaveLength(0);
  });

  test('D-278 : arret partage propose a la demande, arret CBG ou exploitant exclu', async ({ page }) => {
    const filtres: (string | null)[] = [];
    page.on('request', (r) => {
      const u = new URL(r.url());
      if (u.pathname.endsWith('/rest/v1/immobilisations')) filtres.push(u.searchParams.get('imputation'));
    });
    await simulerApi(page, {
      ...jeu,
      immobilisations: [
        { id: 'm3', vehicle_id: 'v3', debut: ilYa(6), cause: 'panne', imputation: 'partagee', description: 'Panne contestée', statut: 'ouverte' },
        { id: 'm4', vehicle_id: 'v4', debut: ilYa(5), cause: 'autre', imputation: 'cbg', description: 'Attente CBG', statut: 'ouverte' },
        { id: 'm5', vehicle_id: 'v1', debut: ilYa(4), cause: 'pneumatique', imputation: 'exploitant', description: 'Crevaison', statut: 'ouverte' },
      ],
      vehicles: [...jeu.vehicles, { id: 'v3', registration: 'CHG-03' }, { id: 'v4', registration: 'CHG-04' }],
    });
    await ouvrir(page);
    await expect(page.getByRole('link', { name: 'Imprimer la demande d\'intervention à Neemba CHG-03' })).toHaveAttribute('href', '/maintenance/immobilisations/m3/demande-neemba');
    await expect(page.getByText('Imputation partagée (part à arbitrer au rapprochement)')).toBeVisible();
    await expect(page.getByRole('link', { name: 'Imprimer la demande d\'intervention à Neemba CHG-04' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Imprimer la demande d\'intervention à Neemba CHG-01' })).toHaveCount(0);
    // La requete porte la meme regle que le serveur.
    expect(filtres).toContain('in.(loueur,partagee,a_determiner)');
  });

  test('refus motive exige ; decision refusee a la personne qui a saisi la fin', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/valider_remise_en_service', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, 'prise_en_charge'); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/interventions-loueur/i1/refuser');
    const refus = page.getByRole('form', { name: 'Refuser la remise en service' });
    const bouton = refus.getByRole('button', { name: 'Refuser la remise en service' });
    await expect(bouton).toBeDisabled();
    await refus.getByLabel('Motif *').fill('Fuite persistante');
    await bouton.click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ p_id: 'i1', p_valider: false, p_motif: 'Fuite persistante' });
  });

  test('la personne qui a saisi la fin ne decide pas de la remise en service', async ({ page }) => {
    // Seule decision encore prise ici : le refus (la validation passe par la FRET,
    // dont la validation exige aussi une autre personne que le saisisseur).
    await simulerApi(page, { ...jeu, v_interventions_loueur: [{ ...INTERVENTION, fin_saisie_par: ADMIN }] });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/#/interventions-loueur/i1/refuser');
    await expect(page.getByText('Action impossible')).toBeVisible();
    await expect(page.getByText(/autre personne que celle qui a saisi la fin/)).toBeVisible();
  });
});
