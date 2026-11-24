import { expect, test } from '@playwright/test';
import { PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Reenregistrement d'un appareil (D-220, API simulee) : depuis la fiche d'un
// appareil revoque, l'invitation est liee a l'appareil (p_appareil) et
// pre-remplie ; un appareil suspendu ou remplace n'offre pas l'action et
// explique pourquoi ; l'invitation d'un nouvel appareil renvoie vers la
// liste des appareils revoques.

const ID_REVOQUE = '11111111-1111-4111-8111-111111111111';
const ID_SUSPENDU = '22222222-2222-4222-8222-222222222222';
const ID_REMPLACE = '33333333-3333-4333-8333-333333333333';

const appareil = (id: string, identifiant: string, statut: string) => ({
  id, identifiant_materiel: identifiant, type_appareil: 'tablette', device_type: null, manufacturer: null, model: 'Samsung SM-A155F',
  numero_serie: null, version_android: '14', version_application: '1.0.0', site_id: SITE_MINE, site_nom: 'Mine', statut,
  motif_statut: statut === 'revoque' ? 'Telephone perdu puis retrouve' : null, derniere_communication: null, niveau_batterie: null,
  derniere_erreur: null, derniere_erreur_le: null, jeton_emis_le: null, jeton_expire_le: null,
  revoque_le: statut === 'revoque' ? '2026-11-23T10:00:00Z' : null, vehicle_id: null, immatriculation: null,
  association_id: null, associe_depuis: null, created_at: '2026-11-20T10:00:00Z',
});

const jeu = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine' }],
  v_appareils: [
    appareil(ID_REVOQUE, 'a1b2c3d4e5f60718', 'revoque'),
    appareil(ID_SUSPENDU, 'ffeeddccbbaa0011', 'suspendu'),
    appareil(ID_REMPLACE, '0011223344556677', 'remplace'),
  ],
  appareils_invitations: [{ libelle: 'Tidiane portable' }],
  appareils_associations: [],
  appareils_evenements: [],
};

test.describe('Reenregistrement d\'un appareil (D-220)', () => {
  test('appareil revoque : action de la fiche, invitation pre-remplie liee a l\'appareil, code affiche', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/appareil_creer_invitation', (route) => {
      appels.push(route.request().postDataJSON() as Record<string, unknown>);
      return repondre(route, [{ invitation_id: 'i1', code: 'ABCD-EFGH-JKLM', expire_le: '2026-11-24T12:00:00Z' }]);
    });

    await page.goto(`/flotte/appareils/${ID_REVOQUE}`);
    await expect(page.getByText('Possible : action « Réenregistrer (nouveau code) »', { exact: false })).toBeVisible();
    await page.getByRole('link', { name: 'Réenregistrer (nouveau code)' }).click();

    await expect(page).toHaveURL(new RegExp(`/flotte/appareils/${ID_REVOQUE}/reenregistrer$`));
    await expect(page.getByRole('heading', { name: 'Réenregistrer un appareil' })).toBeVisible();
    const form = page.getByRole('form', { name: 'Réenregistrer un appareil' });
    await expect(page.getByLabel('Type d\'appareil *')).toHaveValue('tablette');
    await expect(page.getByLabel('Type d\'appareil *')).toBeDisabled();
    await expect(form.getByLabel('Site')).toHaveValue(SITE_MINE);
    await expect(form.getByLabel('Libellé')).toHaveValue('Tidiane portable');
    await page.getByRole('button', { name: 'Créer le code de réenregistrement' }).click();

    await expect(page.getByText('ABCD-EFGH-JKLM')).toBeVisible();
    await expect(page.getByText(/Usage unique, valable jusqu'au/)).toBeVisible();
    await expect(page.getByText(/bouton « Reenregistrer avec un nouveau code » de l'application/)).toBeVisible();
    expect(appels).toEqual([{
      p_type: 'tablette', p_site: SITE_MINE, p_libelle: 'Tidiane portable', p_duree_minutes: null, p_appareil: ID_REVOQUE,
    }]);
  });

  test('appareil suspendu ou remplace : action absente, explication et marche a suivre', async ({ page }) => {
    await simulerApi(page, jeu);
    await page.goto(`/flotte/appareils/${ID_SUSPENDU}`);
    await expect(page.getByText(/Réactivez-le d'abord/)).toBeVisible();
    await expect(page.getByRole('link', { name: 'Réenregistrer (nouveau code)' })).toHaveCount(0);
    await expect(page.getByRole('link', { name: 'Réactiver' })).toBeVisible();

    await page.goto(`/flotte/appareils/${ID_REMPLACE}`);
    await expect(page.getByText(/retrait définitif/)).toBeVisible();
    await expect(page.getByRole('link', { name: 'Réenregistrer (nouveau code)' })).toHaveCount(0);

    // Adresse saisie a la main : l'ecran refuse sans appeler le serveur.
    let appele = false;
    await page.route('**/rest/v1/rpc/appareil_creer_invitation', (route) => { appele = true; return repondre(route, []); });
    await page.goto(`/flotte/appareils/${ID_SUSPENDU}/reenregistrer`);
    await expect(page.getByRole('alert')).toContainText('Réactivez-le d\'abord');
    await expect(page.getByRole('button', { name: 'Créer le code de réenregistrement' })).toHaveCount(0);
    expect(appele).toBe(false);
  });

  test('invitation d\'un nouvel appareil : sans p_appareil, encadre vers les appareils revoques', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/appareil_creer_invitation', (route) => {
      appels.push(route.request().postDataJSON() as Record<string, unknown>);
      return repondre(route, [{ invitation_id: 'i2', code: 'NNNN-PPPP-QQQQ', expire_le: '2026-11-24T12:00:00Z' }]);
    });
    await page.goto('/flotte/appareils/nouveau');
    await expect(page.getByText(/Ce téléphone a déjà été enregistré/)).toBeVisible();
    await page.getByRole('button', { name: 'Créer l\'invitation' }).click();
    await expect(page.getByText('NNNN-PPPP-QQQQ')).toBeVisible();
    expect(appels).toHaveLength(1);
    expect(appels[0]).not.toHaveProperty('p_appareil');

    await page.goto('/flotte/appareils/nouveau');
    await page.getByRole('link', { name: 'Voir les appareils révoqués' }).click();
    await expect(page).toHaveURL(/\/flotte\/appareils\?f\.statut=revoque$/);
  });
});
