import { test } from '@playwright/test';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { aujourdhuiA, PROFIL, simulerApi, SITE_DEPOT, SITE_MINE } from './api-simulee';

// Captures de comparaison avec les maquettes du proprietaire (D-286). Jeu de
// test fictif de l'API simulee (aucune donnee reelle). Ne s'execute que si
// CAPTURES_MAQUETTES designe un dossier de sortie ; ECRANS_MAQUETTES
// (adresses separees par des virgules) restreint la liste.

const DOSSIER = process.env.CAPTURES_MAQUETTES ?? '';
// Variantes : ROLE_MAQUETTES (role du profil, droits de la matrice enregistree),
// LARGEUR_MAQUETTES (largeur en px), SOMBRE_MAQUETTES=1 (theme sombre).
const ROLE = process.env.ROLE_MAQUETTES ?? '';
const LARGEUR = Number(process.env.LARGEUR_MAQUETTES ?? 1600);
const SOMBRE = process.env.SOMBRE_MAQUETTES === '1';
const CHEMIN_MATRICE = join(process.cwd(), 'docs', 'simplification', 'donnees', 'matrice-roles.json');
const MATRICE = existsSync(CHEMIN_MATRICE) ? JSON.parse(readFileSync(CHEMIN_MATRICE, 'utf-8')) as { droits: { role: string }[] } : null;
const SUFFIXE = [ROLE, LARGEUR !== 1600 ? String(LARGEUR) : '', SOMBRE ? 'sombre' : ''].filter(Boolean).join('-');

const voyage = (id: string, reference: string, etat: string, extra: Record<string, unknown> = {}) => ({
  id, reference, planned_date: aujourdhuiA(6).slice(0, 10), vehicle_id: 'v1', driver_id: 'c1', loader_vehicle_id: 'l1',
  departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT, shift_id: 's1', etat, etat_modifie_le: aujourdhuiA(7),
  net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null,
  actual_departure_time: null, actual_arrival_time: null, notes: null, ...extra,
});

const jourMoins = (n: number) => { const d = new Date(); d.setDate(d.getDate() - n); return d.toISOString().slice(0, 10); };
const ind = (domaine: string, code: string, libelle: string, valeur: number | null, unite: string, fiabilite = 'mesure') => ({
  domaine, code, libelle, valeur, unite, source: 'test', fiabilite, detail: null, periode_debut: jourMoins(7), periode_fin: jourMoins(0),
  calcule_le: new Date().toISOString(), nature: 'periode',
});
const RPC: Record<string, unknown> = {
  mes_validations: [
    { categorie: 'Fiches', objet: 'Fiche de distribution', reference: 'FC-TEST-1', detail: 'Engin TEST-01', depuis: '2026-12-08T09:12:00Z', ecran: 'fuel', age_heures: 20, role_attendu: 'Logisticien' },
    { categorie: 'Tickets CBG', objet: 'Écart de pesée', reference: 'TK-TEST-2', detail: 'Écart à justifier', depuis: '2026-12-06T10:00:00Z', ecran: 'tickets-cbg', age_heures: 70, role_attendu: 'Comptable' },
  ],
  indicateurs_pilotage: [
    ind('Production', 'voyages_livres', 'Voyages livrés', 128, 'voyages'), ind('Production', 'tonnes_livrees', 'Tonnes livrées', 5120, 't', 'partielle'),
    ind('Production', 'tonnes_acceptees', 'Tonnes acceptées par CBG', 4980, 't'), ind('Production', 'objectif', 'Objectif de production', 5400, 't'),
    ind('Production', 'realisation', "Réalisation de l'objectif", 94.8, '%'), ind('Tickets CBG', 'livres_sans_ticket', 'Voyages livrés sans ticket CBG', 3, 'voyages'),
    ind('Flotte', 'engins_actifs', 'Engins en service', 20, 'engins'), ind('Flotte', 'immobilisations_ouvertes', 'Immobilisations en cours', 2, 'engins'),
  ],
};
const PROD = Array.from({ length: 8 }, (_, k) => ({
  jour: jourMoins(7 - k), departure_site_id: k % 2 ? SITE_MINE : SITE_DEPOT, dimension: 'total', cle: 'total', libelle: 'Total', retenu_lisible: true,
  voyages: 16, tonnes_provisoires: 40, voyages_provisoires: 1, tonnes_retenues: 600 + k * 15, voyages_retenus: 15, voyages_exclus: 0, voyages_sans_poids: 0, maj_le: null,
}));
const OBJ = Array.from({ length: 8 }, (_, k) => ({ date_plan: jourMoins(7 - k), tonnes_cible: 660, site_id: k % 2 ? SITE_MINE : SITE_DEPOT }));
const PARC = Array.from({ length: 20 }, (_, k) => ({ statut_operationnel: k < 14 ? 'disponible' : k < 17 ? 'en_mission' : k < 19 ? 'immobilise' : 'en_maintenance' }));

const JEU = {
  profiles: PROFIL,
  sites: [{ id: SITE_MINE, name: 'Mine (test)', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt (test)', type: 'depot' }],
  vehicles: [
    { id: 'v1', registration: 'TEST-1001', vehicle_type: 'tipper', status: 'active' },
    { id: 'v2', registration: 'TEST-1002', vehicle_type: 'tipper', status: 'active' },
    { id: 'l1', registration: 'TEST-CH-01', vehicle_type: 'loader', status: 'active' },
  ],
  drivers: [{ id: 'c1', name: 'Agent Test 1', status: 'active' }, { id: 'c2', name: 'Agent Test 2', status: 'active' }],
  work_shifts: [{ id: 's1', name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  v_production_tonnage: PROD,
  objectifs_production: OBJ,
  v_vehicules: PARC,
  v_realisation_objectifs: [
    { id: 'o1', date_plan: jourMoins(0), site_id: SITE_MINE, shift_id: 's1', version: 1, tonnes_cible: 5600, voyages_cible: 140, camions_prevus: 12, chargeuses_prevues: 2,
      motif: null, note: null, cree_le: jourMoins(1), tonnes_cible_initial: 5600, tonnes_livrees: 5275, tonnes_acceptees: 5100, voyages_livres: 131 },
    { id: 'o2', date_plan: jourMoins(0), site_id: SITE_DEPOT, shift_id: null, version: 1, tonnes_cible: 2900, voyages_cible: 72, camions_prevus: 6, chargeuses_prevues: 1,
      motif: null, note: null, cree_le: jourMoins(1), tonnes_cible_initial: 2900, tonnes_livrees: 2734, tonnes_acceptees: 2700, voyages_livres: 68 },
  ],
  trips: [
    voyage('t1', 'VYG-TEST-001', 'ACCEPTED', { accepted_tonnage: 40.5 }),
    voyage('t2', 'VYG-TEST-002', 'DELIVERED'),
    voyage('t3', 'VYG-TEST-003', 'IN_TRANSIT', { vehicle_id: 'v2', driver_id: 'c2' }),
    voyage('t4', 'VYG-TEST-004', 'LOADING', { vehicle_id: 'v2', driver_id: 'c2' }),
  ],
};

const DEFAUT = [
  '/', '/#/centre-pilotage', '/#/trips', '/#/dispatch', '/#/planification', '/#/postes', '/#/kilometrage', '/#/tickets-cbg',
  '/#/cycles', '/#/reports', '/#/tco-analysis', '/#/mes-validations', '/#/costs', '/#/immobilisations', '/#/tires', '/#/fuel',
  '/#/reconciliation', '/#/invoices', '/#/vehicles',
];
const ECRANS = (process.env.ECRANS_MAQUETTES ? process.env.ECRANS_MAQUETTES.split(',') : DEFAUT).map((s) => s.trim()).filter(Boolean);

test.describe('Captures de comparaison aux maquettes', () => {
  test.skip(!DOSSIER, 'CAPTURES_MAQUETTES=<dossier> pour produire les captures');
  for (const adresse of ECRANS) {
    test(`capture ${adresse}`, async ({ page }) => {
      await page.setViewportSize({ width: LARGEUR, height: LARGEUR < 768 ? 812 : 1000 });
      if (SOMBRE) await page.addInitScript(() => { try { localStorage.setItem('sigtb.theme', 'sombre'); } catch { /* sans stockage */ } });
      await simulerApi(page, ROLE ? { ...JEU, profiles: [{ ...PROFIL[0], role: ROLE }], role_permissions: (MATRICE?.droits ?? []).filter((d) => d.role === ROLE) } : JEU);
      await page.route('**/rest/v1/rpc/**', (route) => {
        const nom = new URL(route.request().url()).pathname.split('/').pop() ?? '';
        return route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify(RPC[nom] ?? []) });
      });
      await page.goto(adresse);
      await page.waitForTimeout(Number(process.env.ATTENTE_MAQUETTES ?? 2500));
      // CAPTURE_DEFILER=<px> : defile le conteneur principal avant la capture (bas de page).
      if (process.env.CAPTURE_DEFILER) {
        await page.evaluate((y) => { document.querySelectorAll('main, [data-defilement]').forEach((e) => e.scrollTo(0, y)); window.scrollTo(0, y); }, Number(process.env.CAPTURE_DEFILER));
        await page.waitForTimeout(800);
      }
      const nom = (adresse.replace(/[^a-z0-9-]+/gi, '_').replace(/^_+|_+$/g, '') || 'accueil') + (SUFFIXE ? `-${SUFFIXE}` : '') + (process.env.CAPTURE_DEFILER ? `-bas${process.env.CAPTURE_DEFILER}` : '');
      await page.screenshot({ path: `${DOSSIER}/${nom}.png`, fullPage: false });
    });
  }
});
