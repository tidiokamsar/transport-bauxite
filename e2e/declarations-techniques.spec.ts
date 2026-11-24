import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// « Declarer un probleme » (D-216) avec l'API simulee : un compte connecte
// declare un probleme technique sur un camion par declarer_evenement_compte
// (evenement a qualifier) ; identifiant client fixe par formulaire, saisie
// controlee, refus du serveur rendu tel quel. L'ecran n'ecrit rien d'autre.

const CAMIONS = [{ id: 'v1', registration: 'RC-2001' }, { id: 'v2', registration: 'RC-2002' }];

const capturer = async (page: Page, reponse: (n: number) => unknown) => {
  const corps: Record<string, unknown>[] = [];
  await page.route('**/rest/v1/rpc/declarer_evenement_compte', (route) => {
    corps.push(route.request().postDataJSON());
    const r = reponse(corps.length);
    if (r instanceof Error) {
      return route.fulfill({ status: 400, contentType: 'application/json', body: JSON.stringify({ code: 'P0002', message: r.message }) });
    }
    return repondre(route, r);
  });
  return corps;
};

const aller = async (page: Page, adresse: string) => {
  await page.setViewportSize({ width: 1280, height: 1000 });
  await page.goto(`/${adresse}`);
};

test.describe('Declarer un probleme (D-216)', () => {
  test('la liste des evenements propose la declaration', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [], v_evenements_operationnels: [], evenements_types: [] });
    await aller(page, '#/evenements-terrain');
    await page.getByRole('link', { name: 'Déclarer un problème' }).click();
    await expect(page.getByRole('heading', { name: 'Déclarer un problème' })).toBeVisible();
  });

  test('declaration technique envoyee au serveur, evenement a qualifier', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [], vehicles: CAMIONS, v_evenements_operationnels: [] });
    const envois = await capturer(page, () => 'ev-1');
    await aller(page, '#/evenements-terrain/nouveau');
    const formulaire = page.getByRole('form', { name: 'Déclarer un problème' });
    await expect(formulaire.getByRole('combobox', { name: 'Camion *' })).toContainText('RC-2002');
    await formulaire.getByRole('combobox', { name: 'Type de problème *' }).selectOption({ label: 'Autre anomalie' });
    await formulaire.getByRole('combobox', { name: 'Camion *' }).selectOption({ label: 'RC-2001' });
    await formulaire.getByRole('button', { name: 'Envoyer la déclaration' }).click();
    // Autre anomalie : description exigee avant tout envoi.
    await expect(page.getByRole('alert').filter({ hasText: 'Saisie à compléter' })).toContainText('Décrire le problème');
    expect(envois).toHaveLength(0);

    await formulaire.getByRole('combobox', { name: 'Type de problème *' }).selectOption({ label: 'Problème de pneumatique' });
    await formulaire.getByRole('textbox', { name: 'Description' }).fill('Pneu arrière droit crevé');
    await formulaire.getByRole('button', { name: 'Envoyer la déclaration' }).click();
    await expect.poll(() => envois.length).toBe(1);
    expect(envois[0]).toMatchObject({ p_type: 'probleme_pneumatique', p_vehicle_id: 'v1', p_description: 'Pneu arrière droit crevé' });
    expect(String(envois[0].p_client_id)).toMatch(/^[0-9a-f-]{36}$/);
    expect(Number.isNaN(Date.parse(String(envois[0].p_capture_le)))).toBe(false);
    await expect(page).toHaveURL(/operations\/evenements\/ev-1\?onglet=photos/);
  });

  test('refus du serveur affiche, meme identifiant client au renvoi', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, notifications: [], vehicles: CAMIONS });
    const envois = await capturer(page, (n) => (n === 1 ? new Error('Camion introuvable dans votre perimetre') : 'ev-2'));
    await aller(page, '#/evenements-terrain/nouveau');
    const formulaire = page.getByRole('form', { name: 'Déclarer un problème' });
    await formulaire.getByRole('combobox', { name: 'Type de problème *' }).selectOption({ label: 'Problème de freinage' });
    await formulaire.getByRole('combobox', { name: 'Camion *' }).selectOption({ label: 'RC-2002' });
    await formulaire.getByRole('button', { name: 'Envoyer la déclaration' }).click();
    await expect(page.getByRole('alert').filter({ hasText: 'Enregistrement refusé par le serveur' })).toContainText('Camion introuvable');
    await formulaire.getByRole('button', { name: 'Envoyer la déclaration' }).click();
    await expect.poll(() => envois.length).toBe(2);
    expect(envois[1].p_client_id).toBe(envois[0].p_client_id);
    await expect(page).toHaveURL(/operations\/evenements\/ev-2/);
  });
});
