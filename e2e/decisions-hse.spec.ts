import { expect, test, type Page } from '@playwright/test';
import { PROFIL, repondre, simulerApi } from './api-simulee';

// Centre des decisions (poste de commandement D-160), comparaison de
// periodes et prevention HSE (D-068) avec l'API simulee : file des dossiers
// par priorite et resolution motivee, ecart et prudence entre deux periodes, filtres transmis au
// serveur, dotation EPI et signature d'un plan de prevention.

const dossier = (id: string, numero: string, titre: string, priorite: string, rang: number, etat: string, extra: Record<string, unknown> = {}) => ({
  id, numero, origine: 'alerte', evenement_id: null, alerte_id: `al-${id}`, type: 'alerte', type_libelle: 'Alerte', source: 'alertes', module: 'alerts',
  priorite, priorite_rang: rang, titre, etat, regle_code: null, regle_libelle: null, regle_a_confirmer: null, site_id: null, site_nom: null,
  vehicle_id: null, immatriculation: null, driver_id: null, chauffeur_nom: null, trip_id: null, trip_reference: null,
  detecte_le: '2026-11-15T06:00:00Z', ouvert_le: '2026-11-15T06:05:00Z', echeance_prise_en_charge: null, delai_depasse: false,
  validation_requise: false, separation_requise: false, escalade_niveau: 0, qualifie_le: null, acquitte_le: null, affecte_a: null, affecte_nom: null,
  affecte_role: null, affecte_le: null, consigne: null, intervention_le: null, resolu_par: null, resolu_nom: null, resolu_le: null, resolution: null,
  valide_le: null, cloture_le: null, motif_cloture: null, sans_action: false, pour_moi: false, description: null, evenement_statut: null,
  condition_levee_le: null, motif_levee: null, alerte_ecran: null, latitude: null, longitude: null, precision_m: null, position_capture_le: null,
  position_fournie: false, recu_le: null, nb_pieces: 0, nb_objets: 0, ...extra,
});
// Volontairement dans le desordre : la file les trie par priorite puis anciennete.
const DOSSIERS = [
  dossier('d2', 'DC-2026-00002', 'Immobilisation longue : CAM-01', 'moyenne', 3, 'acquitte',
    { acquitte_le: '2026-11-12T09:00:00Z', detecte_le: '2026-11-12T08:00:00Z', condition_levee_le: '2026-11-14T08:00:00Z', description: 'Immobilisé depuis 100 h (seuil 48 h)' }),
  dossier('d1', 'DC-2026-00001', 'Contrôle avant départ non conforme : CAM-02', 'critique', 1, 'ouvert', { description: 'Freins : fuite' }),
];
const VALIDATIONS = [
  { categorie: 'Achats', objet: 'Bon de commande à approuver', reference: 'BC-2026-00009', detail: '70000 GNF', depuis: '2026-11-14T08:00:00Z', ecran: 'purchases' },
];

const base = { calcule_le: '2026-11-15T12:00:00Z', detail: null, nature: 'periode' };
const kpi = (debut: string, fin: string, tonnes: number | null, fiabilite: string) => [
  { ...base, periode_debut: debut, periode_fin: fin, domaine: 'Production', code: 'tonnes_livrees', libelle: 'Tonnes livrées', valeur: tonnes, unite: 't', source: 'trips', fiabilite },
  { ...base, periode_debut: debut, periode_fin: fin, domaine: 'Flotte', code: 'engins_actifs', libelle: 'Engins en service', valeur: 12, unite: 'engins', source: 'vehicles', fiabilite: 'mesure', nature: 'instantane' },
];

const ouvrir = async (page: Page, groupe: string, ecran: string) => {
  await page.setViewportSize({ width: 1600, height: 1200 });
  await page.goto('/');
  const entree = page.getByRole('button', { name: ecran, exact: true });
  await expect(page.getByRole('button', { name: groupe, exact: true })).toBeVisible();
  if (!(await entree.isVisible())) await page.getByRole('button', { name: groupe, exact: true }).click();
  await entree.click();
};

test.describe('Centre des decisions et HSE (D-068)', () => {
  test('file du centre de controle par priorite, resolution motivee, autres decisions', async ({ page }) => {
    // D-160 : le Centre des decisions devient le poste de commandement : une
    // file unique de dossiers (v_file_controle), triee par priorite puis
    // anciennete ; le serveur decide (capacites, separation, motifs).
    await simulerApi(page, { profiles: PROFIL, v_file_controle: DOSSIERS, dossiers_controle_journal: [], dossiers_controle_objets: [] });
    const actualisations: unknown[] = [];
    const resolutions: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/actualiser_file_controle', (route) => { actualisations.push(1); return repondre(route, 0); });
    await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, VALIDATIONS));
    await page.route('**/rest/v1/rpc/mes_capacites_centre', (route) => repondre(route, ['acquitter', 'intervenir', 'valider', 'cloturer']));
    await page.route('**/rest/v1/rpc/resoudre_dossier', (route) => { resolutions.push(route.request().postDataJSON()); return repondre(route, null); });
    await ouvrir(page, 'Exploitation', 'Centre des décisions');
    await expect(page.getByRole('heading', { name: 'Centre des décisions' })).toBeVisible();
    const lignes = page.getByRole('row');
    await expect(lignes.nth(1)).toContainText('Contrôle avant départ non conforme : CAM-02');
    await expect(lignes.nth(1)).toContainText('Critique');
    await expect(lignes.nth(2)).toContainText('Immobilisation longue : CAM-01');
    expect(actualisations.length).toBeGreaterThan(0);

    await page.getByRole('button', { name: 'Dossier DC-2026-00002' }).click();
    await expect(page).toHaveURL(/\/pilotage\/controle\/d2$/);
    await expect(page.getByText('Condition levée le')).toBeVisible();
    await page.getByRole('link', { name: 'Résoudre', exact: true }).click();
    const form = page.getByRole('form', { name: 'Résoudre' });
    const confirmer = form.getByRole('button', { name: 'Résoudre' });
    await expect(confirmer).toBeDisabled();
    await form.getByLabel('Motif *').fill('Remise en service validée');
    await confirmer.click();
    await expect.poll(() => resolutions.length).toBe(1);
    expect(resolutions[0]).toMatchObject({ p_id: 'd2', p_resolution: 'Remise en service validée' });

    await page.goto('/#/alerts');
    await expect(page.getByText('Autres décisions en attente (1)')).toBeVisible();
    await page.getByRole('button', { name: 'Ouvrir', exact: true }).click();
    await expect(page.getByRole('heading', { name: 'Achats', exact: true })).toBeVisible();
  });

  test('comparaison de periodes : ecart, prudence et filtres transmis au serveur', async ({ page }) => {
    await simulerApi(page, { profiles: PROFIL, sites: [{ id: 's1', name: 'Mine Nimba' }], work_shifts: [{ id: 'w1', name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', is_active: true }],
      vehicles: [{ id: 'v1', registration: 'CAM-01', transporteur: 'Transports Kaloum', proprietaire: null, exploitant: null }] });
    const appels: Record<string, unknown>[] = [];
    await page.route('**/rest/v1/rpc/indicateurs_pilotage', (route) => {
      const a = route.request().postDataJSON() as Record<string, string>;
      appels.push(a);
      return repondre(route, a.p_debut === '2026-09-01' ? kpi('2026-09-01', '2026-09-30', 1000, 'mesure') : kpi(a.p_debut, a.p_fin, 1250, 'partielle'));
    });
    await page.setViewportSize({ width: 1600, height: 1200 });
    await page.goto('/');
    await page.getByRole('button', { name: 'Centre de pilotage', exact: true }).click();
    await page.getByLabel('Comparer').check();
    await page.getByLabel('Début de la période A').fill('2026-09-01');
    await page.getByLabel('Fin de la période A').fill('2026-09-30');
    const ligne = page.getByTestId('cmp-tonnes_livrees');
    await expect(ligne).toContainText('+250');
    await expect(ligne).toContainText('+25 %');
    await expect(ligne).toContainText('À interpréter avec prudence');
    await expect(ligne).toContainText('Valeur partielle');
    await expect(page.getByTestId('cmp-engins_actifs')).toContainText('Non comparable');
    await page.getByLabel('Shift', { exact: true }).selectOption('w1');
    await page.getByLabel('Partenaire', { exact: true }).selectOption('Transports Kaloum');
    await expect.poll(() => appels.some((a) => a.p_shift === 'w1' && a.p_partenaire === 'Transports Kaloum')).toBe(true);
    await expect(page.getByRole('button', { name: 'Imprimer' })).toBeEnabled();
  });

  test('prevention HSE : dotation EPI et signature d\'un plan de prevention', async ({ page }) => {
    await simulerApi(page, {
      profiles: PROFIL, sites: [{ id: 's1', name: 'Mine Nimba' }], drivers: [{ id: 'c1', name: 'Mamadou Camara' }],
      dotations_epi: [{ id: 'e1', numero: 'EPI-2025-00001', site_id: 's1', beneficiaire: 'Mamadou Camara', driver_id: 'c1', type_epi: 'casque', designation: null,
        taille: null, quantite: 1, remis_le: '2025-01-10', echeance_renouvellement: '2026-01-10', statut: 'remis', restitue_le: null, etat_restitution: null, motif_annulation: null }],
      v_risques_courants: [], programmes_inspection: [], inspections: [],
      v_plans_prevention: [{ id: 'p1', numero: 'PDP-2026-00001', version: 1, site_id: 's1', intervenant: 'Neemba Guinée', responsable_intervenant: null,
        perimetre: 'Atelier', risques: 'Levage', mesures: 'Consignation', valide_du: '2026-11-15', valide_au: '2026-12-15', statut: 'brouillon', etat: 'brouillon',
        signataire: null, signe_le: null, motif_annulation: null }],
    });
    const appels: { fn: string; args: Record<string, unknown> }[] = [];
    for (const fn of ['remettre_epi', 'signer_plan_prevention']) {
      await page.route(`**/rest/v1/rpc/${fn}`, (route) => { appels.push({ fn, args: route.request().postDataJSON() }); return repondre(route, null); });
    }
    await ouvrir(page, 'RH & Sécurité', 'Prévention HSE');
    await expect(page.getByText('À renouveler')).toBeVisible();
    await page.getByRole('button', { name: 'Renouveler EPI-2025-00001' }).click();
    await page.getByLabel('Échéance de renouvellement').fill('2027-11-15');
    await page.getByRole('button', { name: 'Enregistrer la dotation' }).click();
    await expect.poll(() => appels.length).toBe(1);
    expect(appels[0]).toMatchObject({ fn: 'remettre_epi', args: { p_site: 's1', p_type: 'casque', p_quantite: 1, p_remplace: 'e1', p_driver: 'c1', p_echeance: '2027-11-15' } });
    await page.getByRole('button', { name: 'Plans de prévention' }).click();
    await page.getByRole('button', { name: 'Signer PDP-2026-00001 v1' }).click();
    // Confirmation commune du lot T4 (plus de window.confirm).
    await page.getByRole('dialog', { name: 'Signer le plan' }).getByRole('button', { name: 'Signer' }).click();
    await expect.poll(() => appels.length).toBe(2);
    expect(appels[1]).toMatchObject({ fn: 'signer_plan_prevention', args: { p_plan: 'p1' } });
  });
});
