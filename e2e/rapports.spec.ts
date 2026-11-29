import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_MINE, repondre, simulerApi } from './api-simulee';

// Rapports (D-058) et couts directs avec l'API simulee : rapport calcule
// par le serveur, valeur absente signalee, export CSV et impression reels,
// rapport fige, saisie d'une depense par fonction serveur.

const L = (rang: number, section: string, indicateur: string, valeur: number | null, unite: string | null, manquants: number | null, remarque: string | null) =>
  ({ rang, section, indicateur, valeur, unite, manquants, source: 'trips', remarque });

const journalier = [
  L(20, 'Voyages', 'Voyages du périmètre', 4, 'voyages', null, null),
  L(23, 'Voyages', 'Livrés', 2, 'voyages', null, null),
  L(31, 'Tonnages', 'Tonnes reçues (pesée arrivée)', 39, 't', 1, null),
  L(50, 'Carburant', 'Gasoil distribué (pleins)', null, 'L', null, 'Non visible avec vos droits de lecture'),
];
const sansDonnees = [L(20, 'Voyages', 'Voyages du périmètre', 0, 'voyages', null, null), L(30, 'Tonnages', 'Tonnes chargées (pesée départ)', null, 't', 0, 'Sans données')];

const jeu = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine de Nimba' }],
  work_shifts: [],
  rapports_figes: [{ id: 'r1', numero: 'RAP-2026-00001', type: 'journalier', periode_debut: '2026-11-10', periode_fin: '2026-11-10', site_id: SITE_MINE,
    lignes: journalier, note: 'Remis au directeur', fige_le: '2026-11-11T07:00:00Z' }],
  costs: [{ id: 'c1', numero: 'CST-2026-00001', date: '2026-11-03', description: 'Location groupe électrogène', amount: 1500000, devise: 'GNF', reference: 'FAC-12',
    payment_method: null, notes: null, statut: 'enregistre', motif_annulation: null, site_id: SITE_MINE,
    cost_categories: { name: 'Énergie', category_type: 'operational' }, vehicles: null, sites: { name: 'Mine de Nimba' } }],
  cost_categories: [{ id: 'k1', name: 'Énergie' }],
  vehicles: [],
};

const surveillerImpression = async (page: Page) => {
  await page.addInitScript(() => {
    const w = window as unknown as { __impressions: string[]; open: unknown };
    w.__impressions = [];
    w.open = () => ({ document: { write: (h: string) => w.__impressions.push(h), close: () => undefined }, print: () => undefined, focus: () => undefined });
  });
};

const ouvrirRapports = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await page.getByRole('button', { name: 'Rapports', exact: true }).click();
};

test.describe('Rapports', () => {
  test('rapport journalier calcule, valeur absente signalee, export CSV et impression', async ({ page }) => {
    await simulerApi(page, jeu);
    await surveillerImpression(page);
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/rapport_periodique', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, journalier); });
    await ouvrirRapports(page);
    const f = page.getByRole('form', { name: 'Paramètres du rapport' });
    await f.getByLabel('Jour', { exact: true }).fill('2026-11-10');
    await f.getByRole('combobox', { name: /^Site/ }).selectOption(SITE_MINE);
    await expect(page.getByRole('heading', { name: 'Rapport journalier du 10/11/2026 · Mine de Nimba' })).toBeVisible();
    await expect.poll(() => appels.at(-1)).toEqual({ p_debut: '2026-11-10', p_fin: '2026-11-10', p_site: SITE_MINE, p_portee: 'exploitation' });
    await expect(page.getByText('39 t')).toBeVisible();
    await expect(page.getByText('1 sans mesure')).toBeVisible();
    await expect(page.getByText('Non visible avec vos droits de lecture')).toBeVisible();

    const [telechargement] = await Promise.all([page.waitForEvent('download'), page.getByRole('button', { name: 'Export CSV' }).click()]);
    expect(telechargement.suggestedFilename()).toMatch(/^rapport_journalier_du_10_11_2026_mine_de_nimba_\d{4}-\d{2}-\d{2}\.csv$/);
    const chemin = await telechargement.path();
    const contenu = (await import('node:fs')).readFileSync(chemin, 'utf-8');
    expect(contenu).toContain('Tonnages,Tonnes reçues (pesée arrivée),39,t,1,,trips');
    expect(contenu).toContain('Carburant,Gasoil distribué (pleins),,L,,Non visible avec vos droits de lecture,trips');

    await page.getByRole('button', { name: 'Imprimer', exact: true }).click();
    const impressions = await page.evaluate(() => (window as unknown as { __impressions: string[] }).__impressions);
    expect(impressions.at(-1)).toContain('Rapport journalier du 10/11/2026 · Mine de Nimba');
    expect(impressions.at(-1)).toContain('Tonnes reçues (pesée arrivée)');
    expect(impressions.at(-1)).toContain('Période : du 10/11/2026 au 10/11/2026');
    expect(impressions.at(-1)).toContain('size:A4');
  });

  test('sans donnees : rien a exporter ni a figer', async ({ page }) => {
    await simulerApi(page, jeu);
    await page.route('**/rest/v1/rpc/rapport_periodique', (route) => repondre(route, sansDonnees));
    await ouvrirRapports(page);
    await expect(page.getByText('Aucun enregistrement pour ces paramètres dans vos sites autorisés.')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Export CSV' })).toBeDisabled();
    await expect(page.getByRole('button', { name: 'Figer' })).toBeDisabled();
  });

  test('rapport client sur une periode et rapport fige', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    await page.route('**/rest/v1/rpc/rapport_periodique', (route) => repondre(route, journalier));
    for (const fonction of ['rapport_client', 'figer_rapport']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => {
        appels.push({ fonction, corps: route.request().postDataJSON() });
        return repondre(route, fonction === 'figer_rapport' ? 'r2' : [L(13, 'Livraisons', 'Tonnes acceptées', 38, 't', 0, null)]);
      });
    }
    page.on('dialog', (d) => d.accept('Pour le comité'));
    await ouvrirRapports(page);
    await expect(page.getByText('RAP-2026-00001 · Rapport journalier · 10/11/2026')).toBeVisible();
    const f = page.getByRole('form', { name: 'Paramètres du rapport' });
    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('client');
    await f.getByLabel('Du', { exact: true }).fill('2026-11-01');
    await f.getByLabel('Au', { exact: true }).fill('2026-11-30');
    await expect(page.getByText('38 t')).toBeVisible();
    expect(appels.filter((a) => a.fonction === 'rapport_client').at(-1)?.corps).toEqual({ p_debut: '2026-11-01', p_fin: '2026-11-30', p_site: null });
    await page.getByRole('button', { name: 'Figer' }).click();
    await expect.poll(() => appels.filter((a) => a.fonction === 'figer_rapport').length).toBe(1);
    expect(appels.find((a) => a.fonction === 'figer_rapport')?.corps).toEqual({
      p_type: 'client', p_debut: '2026-11-01', p_fin: '2026-11-30', p_site: null, p_poste: null, p_note: 'Pour le comité' });
    await expect(page.getByRole('status')).toHaveText('Rapport figé.');
  });
});

test.describe('Rapports manquants (T5)', () => {
  test('tickets non rapproches, disponibilite et cout par engin : periode, raison affichee, jamais figes', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    await page.route('**/rest/v1/rpc/rapport_periodique', (route) => repondre(route, journalier));
    const reponses: Record<string, unknown[]> = {
      rapport_tickets_non_rapproches: [
        L(10, 'Voyages livrés sans ticket CBG', 'Voyages livrés sans ticket', 2, 'voyages', null, 'Plus ancien : 03/11/2026 (20 jours)'),
        L(21, 'Relevé CBG : écarts non décidés', 'Tickets CBG sans rotation SIGTB', 1, 'écarts', null, '1 en litige'),
      ],
      rapport_disponibilite: [
        L(13, 'Synthèse', 'Disponibilité mécanique (DM)', 83.3, '%', 1, '1 arrêt(s) de cause non classée exclu(s) de la DM'),
        L(101, 'Engin RC-1001', 'Disponibilité mécanique (DM)', null, '%', null, 'aucun poste sur le site de l\'engin dans la periode'),
      ],
      rapport_couts_engin: [
        L(1011, 'Engin RC-1001', 'Location (loueur) HT (USD)', 1000, 'USD', null, null),
        L(1100, 'Engin RC-1001', 'Coût total réel (USD)', null, 'USD', 1, 'carburant : methode de valorisation du carburant distribue non decidee'),
      ],
    };
    for (const fonction of Object.keys(reponses)) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => {
        appels.push({ fonction, corps: route.request().postDataJSON() });
        return repondre(route, reponses[fonction]);
      });
    }
    await ouvrirRapports(page);
    const f = page.getByRole('form', { name: 'Paramètres du rapport' });
    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('tickets');
    await f.getByLabel('Du', { exact: true }).fill('2026-11-01');
    await f.getByLabel('Au', { exact: true }).fill('2026-11-30');
    await expect(page.getByRole('heading', { name: 'Tickets non rapprochés du 01/11/2026 au 30/11/2026 · tous les sites du périmètre' })).toBeVisible();
    await expect(page.getByText('Plus ancien : 03/11/2026 (20 jours)')).toBeVisible();
    expect(appels.filter((a) => a.fonction === 'rapport_tickets_non_rapproches').at(-1)?.corps).toEqual({ p_debut: '2026-11-01', p_fin: '2026-11-30', p_site: null });
    await expect(page.getByRole('button', { name: 'Figer' })).toHaveCount(0);

    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('disponibilite');
    await expect(page.getByText('83,3 %')).toBeVisible();
    await expect(page.getByText('aucun poste sur le site de l\'engin dans la periode')).toBeVisible();

    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('couts');
    await expect(page.getByText(/^1\s000 USD$/)).toBeVisible();
    await expect(page.getByText('carburant : methode de valorisation du carburant distribue non decidee')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Export CSV' })).toBeEnabled();
  });
});

test.describe('Rapports periodiques (D-253)', () => {
  test('rapport mensuel de direction : Neemba reserve, export et impression A4', async ({ page }) => {
    await simulerApi(page, jeu);
    await surveillerImpression(page);
    const appels: Record<string, unknown>[] = [];
    const direction = [
      L(15, 'Production', 'Tonnes retenues (rapprochement)', 40, 't', null, '1 voyage(s) retenu(s)'),
      L(26, 'Voyages', 'Temps de cycle moyen', null, 'min', null, 'Aucune rotation au cycle mesurable sur la période'),
      L(57, 'Carburant', "Écarts d'inventaire validés", -15, 'L', 1, '1 inventaire(s) validé(s) ; négatif : manquant en cuve'),
      L(201, 'Facturation CBG', 'Factures CBG émises (TTC, USD)', 1000, 'USD', null, '1 facture(s) émise(s)'),
      L(301, 'Neemba (loueur)', 'Factures Neemba et écarts de contrôle', null, null, null,
        'Réservée aux comptes sans site : les factures Neemba ne sont lisibles que par les profils globaux'),
    ];
    await page.route('**/rest/v1/rpc/rapport_periodique', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, direction); });
    await ouvrirRapports(page);
    const f = page.getByRole('form', { name: 'Paramètres du rapport' });
    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('direction');
    await f.getByLabel('Mois', { exact: true }).fill('2026-10');
    await expect(page.getByRole('heading', { name: 'Rapport mensuel de direction 10/2026 · tous les sites du périmètre' })).toBeVisible();
    await expect.poll(() => appels.at(-1)).toEqual({ p_debut: '2026-10-01', p_fin: '2026-10-31', p_site: null, p_portee: 'direction' });
    await expect(page.getByText('Réservée aux comptes sans site', { exact: false })).toBeVisible();
    await expect(page.getByText('-15 L')).toBeVisible();
    await expect(page.getByRole('button', { name: 'Figer' })).toHaveCount(0);
    await page.getByRole('button', { name: 'Imprimer', exact: true }).click();
    const impressions = await page.evaluate(() => (window as unknown as { __impressions: string[] }).__impressions);
    expect(impressions.at(-1)).toContain('Période : du 01/10/2026 au 31/10/2026');
    expect(impressions.at(-1)).toContain('Calculé le');

    await f.getByRole('combobox', { name: /^Rapport/ }).selectOption('hebdomadaire');
    await f.getByLabel('Semaine', { exact: true }).fill('2026-W45');
    await expect.poll(() => appels.at(-1)).toEqual({ p_debut: '2026-11-02', p_fin: '2026-11-08', p_site: null, p_portee: 'exploitation' });
  });

  test('rapports a produire : etats du serveur, lien vers le document', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: Record<string, unknown>[] = [];
    const plan = [
      { rang: 2, famille: 'journalier', code: 'RAPPORT-JOUR', libelle: 'Rapport journalier de production', site_id: SITE_MINE, site: 'Mine de Nimba',
        periode_debut: '2026-11-02', periode_fin: '2026-11-02', etat: 'genere', reference: 'RAPPORT-JOUR-2026-00001', document_id: 'd1',
        statut_document: 'en_signature', detail: null, calcule_le: '2026-11-24T07:00:00Z' },
      { rang: 2, famille: 'journalier', code: 'RAPPORT-JOUR', libelle: 'Rapport journalier de production', site_id: SITE_MINE, site: 'Mine de Nimba',
        periode_debut: '2026-11-03', periode_fin: '2026-11-03', etat: 'a_generer', reference: null, document_id: null,
        statut_document: null, detail: '3 rotation(s) validée(s) ; 0 pointage(s) de fiche validée', calcule_le: '2026-11-24T07:00:00Z' },
      { rang: 4, famille: 'neemba', code: 'ETAT-NEEMBA', libelle: 'État contradictoire Neemba', site_id: null, site: null,
        periode_debut: '2026-11-01', periode_fin: '2026-11-30', etat: 'reserve', reference: null, document_id: null,
        statut_document: null, detail: 'Réservée aux comptes sans site, tous sites (factures Neemba)', calcule_le: '2026-11-24T07:00:00Z' },
    ];
    await page.route('**/rest/v1/rpc/rapports_a_produire', (route) => { appels.push(route.request().postDataJSON()); return repondre(route, plan); });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/pilotage/rapports');
    await page.getByRole('tab', { name: 'Rapports à produire' }).click();
    await page.getByRole('form', { name: 'Paramètres des rapports à produire' }).getByLabel('Mois', { exact: true }).fill('2026-11');
    await expect.poll(() => appels.at(-1)).toEqual({ p_debut: '2026-11-01', p_fin: '2026-11-30', p_site: null });
    await expect(page.getByRole('link', { name: 'RAPPORT-JOUR-2026-00001' })).toHaveAttribute('href', '/pilotage/rapports/d1');
    const synthese = page.getByRole('list', { name: 'Synthèse des états' });
    await expect(synthese).toContainText('À générer : 1');
    await expect(synthese).toContainText('Généré : 1');
    await expect(page.getByText('Réservée aux comptes sans site, tous sites (factures Neemba)')).toBeVisible();
  });
});

test.describe('Coûts directs', () => {
  test('nouvelle depense par fonction serveur, devise exigee, annulation motivee', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['enregistrer_cout', 'annuler_cout']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { appels.push({ fonction, corps: route.request().postDataJSON() }); return repondre(route, null); });
    }
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    await page.getByRole('button', { name: 'Coûts', exact: true }).click();
    await expect(page.getByText('1 dépense(s)', { exact: false })).toBeVisible();

    await page.getByRole('link', { name: 'Nouvelle dépense' }).click();
    const f = page.getByRole('form', { name: 'Nouvelle dépense' });
    await f.getByLabel('Date *').fill('2026-11-05');
    await f.getByLabel('Description *').fill('Réparation pompe');
    await f.getByLabel('Montant TTC *').fill('250000');
    await f.getByLabel('Site').selectOption(SITE_MINE);
    await f.getByRole('button', { name: 'Enregistrer', exact: true }).click();
    await expect(f.getByRole('alert')).toContainText('Devise requise.');
    expect(appels).toHaveLength(0);
    await f.getByLabel('Devise *').selectOption('GNF');
    await f.getByRole('button', { name: 'Enregistrer', exact: true }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fonction: 'enregistrer_cout', corps: {
      p_date: '2026-11-05', p_description: 'Réparation pompe', p_montant: 250000, p_devise: 'GNF', p_site: SITE_MINE, p_categorie: null, p_vehicule: null,
      p_piece_source: null, p_piece_id: null } });

    // Annulation motivee en pleine page depuis la fiche (plus de window.prompt).
    await page.getByRole('button', { name: 'Fiche CST-2026-00001' }).click();
    await page.getByRole('link', { name: 'Annuler la dépense' }).click();
    const a = page.getByRole('form', { name: 'Annuler la dépense CST-2026-00001' });
    await expect(a.getByRole('button', { name: 'Annuler la dépense' })).toBeDisabled();
    await a.getByLabel('Motif *').fill('Doublon de la facture FAC-12');
    await a.getByRole('button', { name: 'Annuler la dépense' }).click();
    await expect.poll(() => appels.length).toBe(2);
    expect(appels[1]).toMatchObject({ fonction: 'annuler_cout', corps: { p_id: 'c1', p_motif: 'Doublon de la facture FAC-12' } });
    await expect(page.getByRole('status').filter({ hasText: 'Dépense annulée.' })).toBeVisible();
  });
});
