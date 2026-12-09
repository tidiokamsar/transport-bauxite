import { expect, test, type Page } from '@playwright/test';
import { PROFIL, SITE_DEPOT, repondre, simulerApi, menuLateral } from './api-simulee';

// Pesee CBG a deux sources (D-081) avec l'API simulee : import controle du
// releve officiel (apercu, empreinte), feuille de releve de l'agent KOGON
// imprimee (FCBG, D-145), rapprochement cote a cote, action tracee sur une anomalie.

const jeu = {
  profiles: PROFIL,
  sites: [{ id: SITE_DEPOT, name: 'Dépôt CBG' }],
  vehicles: [{ id: 'v1', registration: 'RC-1001' }],
  releves_cbg: [{ id: 'r1', reference: 'CBG-REL-2026-10', periode_debut: '2026-10-01', periode_fin: '2026-10-31', site_id: null, statut: 'rapproche',
    importe_le: '2026-11-02T08:00:00Z', fichier_source: 'octobre.csv', empreinte_sha256: 'a'.repeat(64), lignes_rejetees: [], motif_annulation: null,
    rapproche_pesees_le: '2026-11-02T08:05:00Z' }],
  v_rapprochements_pesee_courants: [
    { id: 'p1', releve_id: 'r1', ligne_id: 'l1', releve_kogon_id: 'k1', trip_id: 't1', trips_candidats: [], site_id: SITE_DEPOT, ticket: 'T-1',
      date_cbg: '2026-10-03', immatriculation_cbg: 'RC-1001', net_cbg: 42, heure_kogon: '2026-10-03T10:00:00Z', immatriculation_kogon: 'RC-1001', net_kogon: 40,
      ecart_t: 2, ecart_pct: 4.762, source_tolerance: 'non_parametree', classes: ['ecart_poids'], detail: 'Net CBG 42 t, releve KOGON 40 t, ecart 2 t',
      passe_numero: 1, passe_le: '2026-11-02T08:05:00Z' },
  ],
  anomalies_pesee: [{ id: 'a1', releve_id: 'r1', trip_id: 't1', site_id: SITE_DEPOT, categorie: 'ecart_poids', gravite: 'haute',
    description: 'Net CBG 42 t, releve KOGON 40 t, ecart 2 t', sources: ['cbg', 'kogon', 'rotation'], valeurs: { net_cbg: 42, net_kogon: 40 },
    responsable_id: null, statut: 'ouverte', decision: null, commentaire: null, preuve_ref: null, soumis_par: null, cree_le: '2026-11-02T08:05:00Z' }],
  v_releves_terrain_kogon_effectifs: [], v_fiches_pesee_agent: [], v_pesees_agent: [], work_shifts: [], v_voyages_livres_sans_ticket: [], parametres_tolerance_pesee: [], journal_anomalies_pesee: [],
};

const ouvrir = async (page: Page) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  await menuLateral(page, 'Pesée CBG');
  await expect(page.getByRole('heading', { name: 'Pesée CBG' })).toBeVisible();
};

test.describe('Pesée CBG à deux sources', () => {
  test('import contrôlé, fiche KOGON, rapprochement, anomalie tracée', async ({ page }) => {
    await simulerApi(page, jeu);
    const appels: { fonction: string; corps: Record<string, unknown> }[] = [];
    for (const fonction of ['importer_releve_cbg_v2', 'imprimer_fiche_pesee_agent', 'agir_anomalie_pesee']) {
      await page.route(`**/rest/v1/rpc/${fonction}`, (route) => {
        appels.push({ fonction, corps: route.request().postDataJSON() });
        return repondre(route, fonction === 'importer_releve_cbg_v2' ? { acceptees: 1, rejetees: 1, doublons_inter_releves: 0, incompletes: 0 }
          : fonction === 'agir_anomalie_pesee' ? 'en_examen' : { fiche_id: 'fc1', numero: 'FCBG-261102-001' });
      });
    }
    // Apercu de la feuille : son contenu n'est pas l'objet de ce test.
    await page.route('**/rest/v1/rpc/fiche_feuille', (route) => repondre(route, null));
    await ouvrir(page);

    // A : releve officiel, colonnes controlees et apercu avant envoi
    const f = page.getByRole('form', { name: 'Import du relevé' });
    await f.getByLabel('Fichier du relevé').setInputFiles({ name: 'releve.csv', mimeType: 'text/csv',
      buffer: Buffer.from('N° ticket;Immatriculation;Net\nT-3;RC 1001;40,2\n') });
    await expect(page.getByText('releve.csv : Colonnes manquantes : date')).toBeVisible();
    await f.getByLabel('Fichier du relevé').setInputFiles({ name: 'releve.csv', mimeType: 'text/csv',
      buffer: Buffer.from('N° ticket;Date;Immatriculation;Net\nT-3;04/11/2026;RC 1001;40,2\nT-4;04/11/2026\n') });
    await expect(page.getByText(/releve\.csv : 1 ligne\(s\) acceptée\(s\), 1 rejetée\(s\)/)).toBeVisible();
    await expect(page.getByRole('table', { name: 'Aperçu du relevé' }).getByText('T-3')).toBeVisible();
    await f.getByLabel('Référence du relevé *').fill('CBG-REL-2026-11');
    await f.getByLabel('Du *').fill('2026-11-01');
    await f.getByLabel('Au *').fill('2026-11-30');
    await page.getByRole('button', { name: 'Importer le relevé' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fonction: 'importer_releve_cbg_v2', corps: { p_reference: 'CBG-REL-2026-11', p_fichier: 'releve.csv',
      p_lignes: [{ ticket: 'T-3', date: '2026-11-04', immatriculation: 'RC 1001', net: '40.2' }], p_rejets: [{ rang: 3 }] } });
    expect(String(appels[0].corps.p_empreinte)).toMatch(/^[0-9a-f]{64}$/);

    // B : feuille de releve de pesee de l'agent KOGON (FCBG, D-145) : l'agent
    // releve la pesee CBG sur une feuille numerotee, imprimee ici ; la saisie
    // directe d'un releve (saisir_releve_terrain_kogon) n'est plus a l'ecran.
    await page.getByRole('tab', { name: "B. Fiches de l'agent KOGON" }).click();
    const feuille = page.getByRole('form', { name: "Impression d'une feuille de pesée" });
    const imprimer = feuille.getByRole('button', { name: 'Imprimer' });
    await feuille.getByLabel('Site (dépôt) *').selectOption(SITE_DEPOT);
    await expect(imprimer).toBeDisabled();
    await feuille.getByLabel('Agent KOGON *').fill('Ibrahima Agent');
    await imprimer.click();
    await expect.poll(() => appels.length).toBe(2);
    expect(appels[1]).toMatchObject({ fonction: 'imprimer_fiche_pesee_agent', corps: { p_site_id: SITE_DEPOT, p_shift_id: null, p_agent: 'Ibrahima Agent' } });
    await expect(page.getByText('Feuille FCBG-261102-001 prête', { exact: false })).toBeVisible();
    await page.getByRole('button', { name: "Fermer l'aperçu" }).click();

    // C : comparaison cote a cote
    await page.getByRole('tab', { name: 'C. Rapprochement' }).click();
    await page.getByRole('combobox', { name: 'Relevé', exact: true }).selectOption('r1');
    const table = page.getByRole('table', { name: 'Rapprochement côte à côte' });
    await expect(table.getByText('Écart de poids')).toBeVisible();
    await expect(table.getByText('Net CBG 42 t, releve KOGON 40 t, ecart 2 t')).toBeVisible();
    await expect(page.getByText(/Tolérance non paramétrée/).first()).toBeVisible();

    // D : action tracee sur l'anomalie
    await page.getByRole('tab', { name: 'D. Anomalies et validations' }).click();
    await page.getByRole('button', { name: 'Ouvrir Net CBG 42 t, releve KOGON 40 t, ecart 2 t' }).click();
    const action = page.getByRole('form', { name: 'Action sur l\'anomalie' });
    await action.getByRole('combobox', { name: 'Action', exact: true }).selectOption('examiner');
    await page.getByRole('button', { name: 'Enregistrer l\'action' }).click();
    await expect.poll(() => appels.length).toBe(3);
    expect(appels[2]).toMatchObject({ fonction: 'agir_anomalie_pesee', corps: { p_id: 'a1', p_action: 'examiner' } });
  });
});

// R7-1 : vue d'ensemble. Le net CBG fait foi, un ticket en double compte une
// fois, un releve annule n'entre pas, la periode est filtree par le serveur.
test("vue d'ensemble : indicateurs sourcés, doublon compté une fois, dossier en fenêtre", async ({ page }) => {
  const ligne = (id: string, p: Record<string, unknown>) => ({ id, releve_id: 'r1', ligne_id: id, releve_kogon_id: null, trip_id: null, trips_candidats: [],
    site_id: SITE_DEPOT, ticket: null, date_cbg: '2026-10-03', immatriculation_cbg: 'RC-1001', net_cbg: null, heure_kogon: null, immatriculation_kogon: null,
    net_kogon: null, ecart_t: null, ecart_pct: null, source_tolerance: 'non_parametree', classes: ['concordant'], detail: null, passe_numero: 1,
    passe_le: '2026-11-02T08:05:00Z', ...p });
  await simulerApi(page, { ...jeu,
    releves_cbg: [...jeu.releves_cbg, { ...jeu.releves_cbg[0], id: 'r2', reference: 'CBG-REL-2026-10B' }, { ...jeu.releves_cbg[0], id: 'r3', reference: 'CBG-ANNULE', statut: 'annule' }],
    v_rapprochements_pesee_courants: [
      ligne('p1', { ticket: 'T-1', net_cbg: 42, net_kogon: 40, ecart_t: 2, classes: ['ecart_poids'] }),
      ligne('p2', { ticket: 'T-2', net_cbg: 40, net_kogon: 40, ecart_t: 0 }),
      ligne('p3', { ticket: 't-2 ', net_cbg: 40, releve_id: 'r2', classes: ['ticket_duplique'] }),
      // Fiche KOGON sans ticket : pas de ligne CBG, donc pas de date CBG (rapprocher_pesees).
      ligne('p4', { ligne_id: null, releve_kogon_id: 'k4', date_cbg: null, immatriculation_cbg: null, heure_kogon: '2026-10-05T07:00:00Z', net_kogon: 39, classes: ['fiche_sans_ticket'] }),
      ligne('p5', { ticket: 'T-9', net_cbg: 50, releve_id: 'r3' }),
    ] });
  const lectures: string[] = [];
  page.on('request', (r) => { if (r.url().includes('v_rapprochements_pesee_courants')) lectures.push(decodeURIComponent(r.url())); });
  await ouvrir(page);
  await expect(page.getByRole('tab', { name: 'Vue d’ensemble' })).toHaveAttribute('aria-selected', 'true');
  await page.getByLabel('Du', { exact: true }).fill('2026-10-01');
  await page.getByLabel('Au', { exact: true }).fill('2026-10-31');
  // Ligne CBG : date CBG dans la periode ; fiche KOGON sans ticket (date CBG vide) : jour de la pesee KOGON.
  await expect.poll(() => lectures.some((u) => u.includes('and(date_cbg.gte.2026-10-01,date_cbg.lte.2026-10-31)')
    && u.includes('and(date_cbg.is.null,heure_kogon.gte.2026-10-01,heure_kogon.lt.2026-11-01)'))).toBe(true);
  const valeur = (id: string) => page.getByTestId(id).locator('.tabular-nums').first();
  await expect(valeur('pesee-tickets')).toHaveText('2');
  await expect(valeur('pesee-tonnage')).toHaveText('82');
  await expect(valeur('pesee-conformes')).toHaveText('1');
  await expect(valeur('pesee-a-traiter')).toHaveText('2');
  await expect(page.getByTestId('pesee-tonnage')).toContainText('du 01/10/2026 au 31/10/2026');
  await expect(page.getByTestId('pesee-tonnage')).toContainText(/lu à \d{2}:\d{2}/);
  await expect(page.getByRole('cell', { name: /T-9/ })).toHaveCount(0);
  await page.getByLabel('État du rapprochement').selectOption('conforme');
  await expect(page.getByRole('row')).toHaveCount(2);
  await page.getByRole('button', { name: 'Ouvrir le dossier de pesée T-2' }).click();
  const fenetre = page.getByRole('dialog', { name: /Dossier de pesée T-2/ });
  await expect(fenetre).toContainText('Net officiel CBG');
  await fenetre.getByRole('button', { name: /Fermer/ }).first().click();
  await expect(fenetre).toHaveCount(0);
  await page.getByLabel('État du rapprochement').selectOption('fiche_seule');
  await expect(page.getByRole('row')).toHaveCount(2);
});
