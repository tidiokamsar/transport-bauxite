import { deflateSync } from 'node:zlib';
import { expect, test } from '@playwright/test';
import { ADMIN, PROFIL, SITE_MINE, simulerApi } from './api-simulee';

// Plans de site (D-206 proposee) avec l'API simulee. L'image est une image
// synthetique generee ici (aucun document tiers) ; les coordonnees sont
// synthetiques. Le serveur reste seul juge : on verifie que l'ecran appelle
// les bonnes fonctions avec les bonnes donnees.

const crc = (b: Buffer) => {
  let c = ~0;
  for (const o of b) { c ^= o; for (let k = 0; k < 8; k++) c = (c >>> 1) ^ (0xedb88320 & -(c & 1)); }
  return (~c >>> 0);
};
const bloc = (type: string, donnees: Buffer) => {
  const t = Buffer.concat([Buffer.from(type, 'ascii'), donnees]);
  const l = Buffer.alloc(4); l.writeUInt32BE(donnees.length);
  const c = Buffer.alloc(4); c.writeUInt32BE(crc(t));
  return Buffer.concat([l, t, c]);
};
/** PNG gris uni de largeur x hauteur pixels. */
const pngSynthetique = (largeur: number, hauteur: number) => {
  const ihdr = Buffer.alloc(13);
  ihdr.writeUInt32BE(largeur, 0); ihdr.writeUInt32BE(hauteur, 4); ihdr[8] = 8; ihdr[9] = 0;
  const lignes = Buffer.alloc((largeur + 1) * hauteur, 0x99);
  for (let y = 0; y < hauteur; y++) lignes[y * (largeur + 1)] = 0;
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), bloc('IHDR', ihdr), bloc('IDAT', deflateSync(lignes)), bloc('IEND', Buffer.alloc(0))]);
};

const PLAN = {
  id: 'p1', site_id: SITE_MINE, site_nom: 'Site test', nom: 'Plan de test', source_document: 'Document de test', date_document: null, statut: 'brouillon',
  piece_jointe_id: 'pj1', chemin: 'plan_site/p1/pj1.png', fichier_nom: 'plan.png', type_mime: 'image/png', largeur_px: 200, hauteur_px: 100,
  points_calage: null, transformation: null, residus: null, erreur_max_m: null, erreur_rms_m: null, seuil_applique_m: null, seuil_en_vigueur_m: null,
  opacite_defaut: 0.6, cree_par: 'autre', cree_par_nom: 'Auteur', cree_le: new Date().toISOString(), cale_par: null, cale_par_nom: null, cale_le: null,
  valide_par: null, valide_par_nom: null, valide_le: null, retire_le: null, motif_retrait: null,
};

test.describe('Plans de site', () => {
  test('creation, calage par coordonnees saisies, import de zones', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [{ id: SITE_MINE, name: 'Site test' }], v_plans_site: [PLAN] });
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    await page.route(/\/rest\/v1\/rpc\/(creer_plan_site|enregistrer_calage_plan|importer_zones_a_valider|plans_seuil_calage_m|gps_parametres)/, (route) => {
      const fonction = new URL(route.request().url()).pathname.split('/').pop() ?? '';
      appels.push({ fonction, corps: route.request().postDataJSON() ?? {} });
      const corps = fonction === 'importer_zones_a_valider' ? { lot: 'l1', importees: 2, ignorees: [] } : fonction === 'creer_plan_site' ? 'p2' : null;
      return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(corps) });
    });
    await page.route('**/storage/v1/object/**', (route) => route.fulfill({ status: 200, contentType: 'image/png', body: pngSynthetique(200, 100) }));
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/admin/plans');
    await expect(page.getByRole('heading', { name: 'Plans de site' })).toBeVisible();

    // Creation d'un plan : site, nom, source.
    await page.getByRole('button', { name: 'Nouveau plan' }).click();
    const f = page.getByRole('form', { name: 'Nouveau plan' });
    await f.getByLabel('Site *').selectOption(SITE_MINE);
    await f.getByLabel('Nom du plan *').fill('Plan CBG test');
    await f.getByLabel('Source du document *').fill('Remis par le site');
    await f.getByRole('button', { name: 'Créer' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'creer_plan_site').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'creer_plan_site')?.corps).toMatchObject({ p_site: SITE_MINE, p_nom: 'Plan CBG test', p_source: 'Remis par le site', p_date: null });

    // Calage : 4 paires saisies, apercu de l'erreur, envoi au serveur.
    await page.getByRole('cell', { name: 'Plan de test' }).click();
    await expect(page.getByRole('img', { name: 'Plan Plan de test' })).toBeVisible();
    const paires = [[0, 0, 10, -12], [200, 0, 10, -11.996], [0, 100, 9.998, -12], [200, 100, 9.998, -11.996]];
    for (const [i, [x, y, lat, lng]] of paires.entries()) {
      await page.getByRole('button', { name: 'Ajouter une paire de points' }).click();
      await page.getByLabel(`Point ${i + 1} x`).fill(String(x));
      await page.getByLabel(`Point ${i + 1} y`).fill(String(y));
      await page.getByLabel(`Point ${i + 1} lat`).fill(String(lat));
      await page.getByLabel(`Point ${i + 1} lng`).fill(String(lng));
    }
    await expect(page.getByText('Aperçu : erreur maximale', { exact: false })).toBeVisible();
    await expect(page.getByText('Seuil d’erreur en vigueur : aucun', { exact: false })).toBeVisible();
    await page.getByRole('button', { name: 'Enregistrer le calage' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'enregistrer_calage_plan').length).toBe(1);
    const calage = appels.find((a) => a.fonction === 'enregistrer_calage_plan')?.corps as { p_plan: string; p_points: unknown[] };
    expect(calage.p_plan).toBe('p1');
    expect(calage.p_points).toHaveLength(4);
    expect(calage.p_points[1]).toMatchObject({ x: 200, y: 0, lat: 10, lng: -11.996 });
    // L'auteur du plan est un autre compte : la validation reste possible pour l'administrateur de test.
    expect(ADMIN).not.toBe(PLAN.cree_par);

    // Import de noms de zones a valider.
    await page.getByRole('tab', { name: 'Import de zones' }).click();
    const imp = page.getByRole('form', { name: 'Import de zones' });
    await imp.getByLabel('Site *').selectOption(SITE_MINE);
    await imp.getByLabel('Source de la liste *').fill('Liste de test');
    await imp.getByLabel('Liste des zones').fill('code;type;libelle\nCH-T;point_chargement;Chargement test\nST-T;depot_reception;Stock test\nXX;inconnu;Faux');
    await expect(page.getByText('ligne(s) lisible(s)', { exact: false })).toContainText('2');
    await page.getByRole('button', { name: /Importer 2 zone/ }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'importer_zones_a_valider').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'importer_zones_a_valider')?.corps).toMatchObject({
      p_site: SITE_MINE, p_source: 'Liste de test',
      p_lignes: [{ code: 'CH-T', type: 'point_chargement', libelle: 'Chargement test' }, { code: 'ST-T', type: 'depot_reception', libelle: 'Stock test' }],
    });
  });
});
