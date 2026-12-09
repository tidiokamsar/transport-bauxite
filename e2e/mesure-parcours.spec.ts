import { expect, test, type Browser, type Page } from '@playwright/test';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { ADMIN, SITE_DEPOT, SITE_MINE, repondre, simulerApi, type Jeu } from './api-simulee';

// Mesure de la situation de reference de l'audit de complexite (mandat de
// simplification du 2026-11-29, sections 10 et 12). Ce fichier ne verifie
// aucune regle : il EXECUTE les parcours sur le front reel (API simulee) et
// compte ce qui s'est reellement produit dans la page (clics, champs saisis,
// changements d'ecran, cibles tactiles, debordements). Ignore par la suite
// E2E habituelle ; a lancer a la demande :
//
//   MESURE_PARCOURS=1 E2E_PORT=5521 E2E_OUT_DIR=dist-e2e-mesure \
//     npx playwright test e2e/mesure-parcours.spec.ts
//
// Mesure « apres » d'un lot (simplification S1, D-260 proposee) :
// MESURE_DOSSIER=apres-s1 ecrit dans donnees/apres-s1/ et captures/apres-s1/,
// sans ecraser la reference de l'audit. Le bloc E capture le menu a 1440 et
// 375 px (MESURE_DOSSIER=avant-s1 contre le build d'origine pour l'avant).
//
// Resultats : docs/simplification/donnees/mesure-*.json. Un parcours qui ne
// peut pas aller au bout sur l'API simulee s'arrete a l'etape qui bloque et
// le dit (champ `bloque_a`) : rien n'est complete a la main.

const ACTIF = process.env.MESURE_PARCOURS === '1';
test.skip(!ACTIF, 'Mesure a la demande : MESURE_PARCOURS=1 (voir l\'en-tete du fichier).');
// Pas de trace Playwright : les contextes sont crees a la main, la mesure n'en a pas besoin.
test.use({ trace: 'off' });

const DONNEES = join(process.cwd(), 'docs', 'simplification', 'donnees');
const CAPTURES = join(process.cwd(), 'docs', 'simplification', 'captures');
const DOSSIER = process.env.MESURE_DOSSIER ?? '';
const SITE_CHOISI = process.env.MESURE_SITE_CHOISI === '1';
const SORTIE = DOSSIER ? join(DONNEES, DOSSIER) : DONNEES;
const CAPTURES_SORTIE = DOSSIER ? join(CAPTURES, DOSSIER) : CAPTURES;
const ecrire = (nom: string, objet: unknown) => {
  mkdirSync(SORTIE, { recursive: true });
  writeFileSync(join(SORTIE, nom), `${JSON.stringify(objet, null, 2)}\n`);
};
const lireJson = <T>(nom: string): T | null => {
  const chemin = join(DONNEES, nom);
  return existsSync(chemin) ? (JSON.parse(readFileSync(chemin, 'utf-8')) as T) : null;
};

interface Droit { role: string; module: string; can_view: boolean; can_create: boolean; can_edit: boolean; can_delete: boolean; can_approve: boolean }
interface Matrice { source: string; roles: string[]; droits: Droit[] }
interface Gabarit { code: string; type_fiche: string; version: number; nom: string; orientation: string | null; sections: unknown }

const MATRICE = lireJson<Matrice>('matrice-roles.json');
const GABARITS = lireJson<{ source: string; gabarits: Gabarit[] }>('gabarits-fiches.json');

const BUREAU = { width: 1440, height: 900 };
const TELEPHONE = { width: 375, height: 812 };

const SHIFT = '00000000-0000-4000-a000-0000000000d1';
const jour = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
};
const ilYaHeures = (h: number) => new Date(Date.now() - h * 3_600_000).toISOString();

const voyage = (id: string, reference: string, etat: string, extra: Record<string, unknown> = {}) => ({
  id, reference, planned_date: jour(), etat, status: 'planned', departure_site_id: SITE_MINE, arrival_site_id: SITE_DEPOT,
  vehicle_id: null, driver_id: null, loader_vehicle_id: null, shift_id: SHIFT, etat_modifie_le: ilYaHeures(1),
  net_weight: null, load_weight: null, net_weight_reception: null, accepted_tonnage: null,
  actual_departure_time: null, actual_arrival_time: null, notes: null, ...extra,
});

const CUVES = [
  { id: 's1', code: 'CUVE-01', libelle: 'Cuve principale', type: 'cuve_fixe', site_id: SITE_MINE, capacite_litres: 30000, seuil_alerte_litres: 5000,
    actif: true, solde_litres: 3950, en_attente_litres: -300, mouvements_en_attente: 1, dernier_mouvement: null, dernier_inventaire: ilYaHeures(30), dernier_ecart_inventaire: -50 },
];
const CONTRAT = { id: 'c1', reference: 'CBG-2026-01', contrepartie: 'CBG', devise: 'USD', nature: 'client', intitule: 'Transport' };
const ligneRec = (id: string, reference: string, anomalies: string[], accepte: number | null) => ({
  id, reconciliation_id: 'r1', trip_id: `t${id}`, reference, date_voyage: jour(), etat: 'ACCEPTED', tonnage_charge: 40, tonnage_recu: accepte ?? 40,
  tonnage_accepte: accepte, tonnage_base: accepte, ticket: 'PB-1', fiche: 'FR-000000-001', anomalies, decision: null, motif_decision: null, ticket_rectifie: false,
});

/** Jeu de test commun (aucune donnee reelle) : les ecrans mesures ont de quoi s'afficher. */
const jeuCommun = (): Jeu => ({
  sites: [{ id: SITE_MINE, name: 'Mine (test)', type: 'mine' }, { id: SITE_DEPOT, name: 'Dépôt (test)', type: 'depot' }],
  work_shifts: [{ id: SHIFT, name: 'jour', display_name: 'Jour', start_time: '00:00:00', end_time: '23:59:00', shift_order: 1 }],
  vehicles: [
    { id: 'v1', registration: 'RC-1001', vehicle_type: 'tipper', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE },
    { id: 'v2', registration: 'RC-1002', vehicle_type: 'tipper', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE },
    { id: 'v9', registration: 'RC-1009', vehicle_type: 'tipper', status: 'immobilized', statut_operationnel: 'immobilise', site_id: SITE_MINE },
    { id: 'l1', registration: 'CAT-980L-01', vehicle_type: 'loader', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE },
  ],
  v_vehicules: [
    { id: 'v1', registration: 'RC-1001', brand_model: 'Camion de test', vehicle_type: 'tipper', status: 'active', statut_operationnel: 'en_mission', site_id: SITE_MINE, propriete: 'loue' },
    { id: 'v2', registration: 'RC-1002', brand_model: 'Camion de test', vehicle_type: 'tipper', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE, propriete: 'loue' },
    { id: 'v9', registration: 'RC-1009', brand_model: 'Camion de test', vehicle_type: 'tipper', status: 'immobilized', statut_operationnel: 'immobilise', site_id: SITE_MINE, propriete: 'loue' },
    { id: 'l1', registration: 'CAT-980L-01', brand_model: 'Chargeuse de test', vehicle_type: 'loader', status: 'active', statut_operationnel: 'disponible', site_id: SITE_MINE, propriete: 'loue' },
  ],
  tare_references: [],
  drivers: [
    { id: 'c1', name: 'Alpha Test', status: 'active', license_expiry: '2099-01-01' },
    { id: 'c2', name: 'Bah Test', status: 'active', license_expiry: '2099-01-01' },
  ],
  trips: [
    voyage('t1', 'VYG-M-001', 'PLANNED'),
    voyage('t2', 'VYG-M-002', 'PLANNED'),
    voyage('t4', 'VYG-M-004', 'ASSIGNED', { vehicle_id: 'v1', driver_id: 'c1', loader_vehicle_id: 'l1' }),
  ],
  v_realisation_objectifs: [{ site_id: SITE_MINE, shift_id: SHIFT, tonnes_cible: 200, voyages_cible: 5, tonnes_livrees: 0 }],
  postes: [{ id: 'p1', statut: 'ouvert', version: 1, date_poste: jour(), shift_id: SHIFT, site_id: SITE_MINE }],
  immobilisations: [{ id: 'i1', vehicle_id: 'v9', debut: ilYaHeures(3), fin: null, cause: 'panne', imputation: 'loueur', description: 'Fuite hydraulique (test)',
    reference_loueur: 'NM-0001', statut: 'ouverte', declare_le: ilYaHeures(3), declare_par: null, cloture_le: null, cloture_par: null }],
  immobilisations_journal: [],
  v_interventions_loueur: [{ id: 'x1', numero: 'INT-0001', immobilisation_id: 'i1', vehicle_id: 'v9', statut: 'prise_en_charge', demandee_le: ilYaHeures(2) }],
  maintenance_orders: [],
  v_stocks_carburant: CUVES, stockages_carburant: CUVES, inventaires_carburant: [], receptions_carburant: [],
  mouvements_carburant: [{ id: 'm1', numero: 1, stockage_id: 's1', type: 'reception', variation: 4950, date_mouvement: ilYaHeures(40), reference_piece: 'LIV-TEST-12',
    statut: 'valide', note: null, motif_decision: null, transfert_id: null, annule_mouvement_id: null }],
  livraisons_carburant_cbg: [{ id: 'l1', reference: 'LIV-TEST-13', date_livraison: jour(), site_id: SITE_MINE, site: { name: 'Mine (test)' },
    volume_litres: 5000, prix_litre: 12000, montant: 60000000, document_ref: null }],
  factures_carburant_cbg: [], factures_carburant_cbg_livraisons: [],
  contrats: [CONTRAT],
  reconciliations: [{ id: 'r1', contrat_id: 'c1', periode_debut: '2026-10-01', periode_fin: '2026-10-31', base_tonnage: 'accepte', tolerance_ecart_pct: 2,
    site_depart_id: null, site_arrivee_id: null, statut: 'ouverte', tonnage_facturable: null, voyages_facturables: null, ouverte_le: ilYaHeures(48), actualisee_le: null, cloturee_le: null }],
  reconciliation_lignes: [ligneRec('1', 'VYG-M-101', [], 40), ligneRec('2', 'VYG-M-102', ['ecart_hors_tolerance'], 37)],
  factures: [], fiches_terrain: [], pieces_jointes: [], notifications: [], societe: [{ raison_sociale: 'Société de test' }],
});

const droitsDuRole = (role: string): Droit[] => (MATRICE?.droits ?? []).filter((d) => d.role === role);
const jeuDuRole = (role: string, extra: Jeu = {}): Jeu => ({
  ...jeuCommun(),
  profiles: [{ id: ADMIN, role, full_name: 'Compte de mesure', status: 'active', site_id: null }],
  role_permissions: droitsDuRole(role),
  ...extra,
});

// ─── Compteurs lus dans la page ─────────────────────────────────────────────

interface Compteurs {
  clics: number; touches: number;
  texte: Set<string>; listes: Set<string>; cases: Set<string>; fichiers: Set<string>;
  adresses: string[];
}
interface Releve { clics: number; champs_texte: number; listes: number; cases: number; fichiers: number; touches: number; changements_ecran: number; gestes: number }

const chemin = (adresse: string) => adresse.split('?')[0];
const releve = (c: Compteurs): Releve => {
  const chemins = c.adresses.map(chemin).filter((a, i, t) => i === 0 || a !== t[i - 1]);
  const r = { clics: c.clics, champs_texte: c.texte.size, listes: c.listes.size, cases: c.cases.size, fichiers: c.fichiers.size, touches: c.touches,
    changements_ecran: Math.max(0, chemins.length - 1) };
  // Geste = une action de l'utilisateur : clic, champ rempli au clavier, liste choisie, fichier joint, touche de raccourci.
  // Une case cochee est deja un clic. Une liste demande en realite deux touchers sur telephone : compte ici pour un.
  return { ...r, gestes: r.clics + r.champs_texte + r.listes + r.fichiers + r.touches };
};
const difference = (a: Releve, b: Releve): Releve => ({
  clics: b.clics - a.clics, champs_texte: b.champs_texte - a.champs_texte, listes: b.listes - a.listes, cases: b.cases - a.cases,
  fichiers: b.fichiers - a.fichiers, touches: b.touches - a.touches, changements_ecran: b.changements_ecran - a.changements_ecran, gestes: b.gestes - a.gestes,
});

/** Branche les compteurs : chaque evenement reel de la page (clic, saisie, changement d'adresse) est compte cote test. */
const instrumenter = async (page: Page): Promise<Compteurs> => {
  const c: Compteurs = { clics: 0, touches: 0, texte: new Set(), listes: new Set(), cases: new Set(), fichiers: new Set(), adresses: [] };
  await page.exposeBinding('__sigtbMesure', (_source, type: string, detail: string) => {
    if (type === 'clic') c.clics += 1;
    else if (type === 'touche') c.touches += 1;
    else if (type === 'texte') c.texte.add(detail);
    else if (type === 'liste') c.listes.add(detail);
    else if (type === 'case') c.cases.add(detail);
    else if (type === 'fichier') c.fichiers.add(detail);
    else if (type === 'ecran' && c.adresses[c.adresses.length - 1] !== detail) c.adresses.push(detail);
  });
  await page.addInitScript(() => {
    const fenetre = window as unknown as { __sigtbMesure?: (type: string, detail: string) => void };
    const envoyer = (type: string, detail: string) => { try { fenetre.__sigtbMesure?.(type, detail); } catch { /* page en cours de fermeture */ } };
    // Un champ est identifie par l'element lui-meme (numero d'ordre dans ce document) : son libelle peut
    // changer pendant la saisie, et l'adresse peut changer entre la frappe et l'evenement de validation.
    const documentCourant = `${Date.now()}-${Math.round(performance.now() * 1000)}`;
    const numeros = new WeakMap<Element, number>();
    let suivant = 0;
    const nom = (el: Element) => {
      if (!numeros.has(el)) { suivant += 1; numeros.set(el, suivant); }
      return `${documentCourant}|${el.tagName}|${numeros.get(el)}`;
    };
    document.addEventListener('click', (e) => { if (e.isTrusted) envoyer('clic', ''); }, true);
    const saisie = (e: Event) => {
      const el = e.target;
      if (!(el instanceof HTMLElement)) return;
      if (el instanceof HTMLSelectElement) envoyer('liste', nom(el));
      else if (el instanceof HTMLTextAreaElement) envoyer('texte', nom(el));
      else if (el instanceof HTMLInputElement) {
        if (el.type === 'checkbox' || el.type === 'radio') envoyer('case', nom(el));
        else if (el.type === 'file') envoyer('fichier', nom(el));
        else envoyer('texte', nom(el));
      }
    };
    document.addEventListener('input', saisie, true);
    document.addEventListener('change', saisie, true);
    document.addEventListener('keydown', (e) => {
      if (e.isTrusted && ((e.ctrlKey && e.key.toLowerCase() === 'k') || e.key === 'Enter')) envoyer('touche', e.key);
    }, true);
    const signaler = () => envoyer('ecran', location.pathname + location.search);
    for (const methode of ['pushState', 'replaceState'] as const) {
      const origine = history[methode].bind(history);
      history[methode] = (...args: Parameters<History['pushState']>) => { origine(...args); signaler(); };
    }
    window.addEventListener('popstate', signaler);
    signaler();
  });
  return c;
};

// ─── Mesures d'un ecran (telephone) ─────────────────────────────────────────

interface MesureEcran {
  hauteur_en_ecrans: number; largeur_document: number; deborde_la_page: boolean; elements_coupes_a_droite: number;
  zones_a_defilement_horizontal: number; plus_grand_defilement: number;
  interactifs: number; cibles_sous_44: number; cibles_de_40_a_43: number; cibles_sous_40: number; cibles_sous_44_hauteur: number; cibles_sous_24: number;
  par_type_sous_44: Record<string, number>; onglets: number; tableaux: number; colonnes_max: number; lignes_de_donnees: number;
  champs: number; titres: number; mots: number; actions: string[];
}

const mesurerEcran = (page: Page, selecteur = '#contenu-principal') => page.evaluate((sel): MesureEcran => {
  const zone = document.querySelector(sel) ?? document.body;
  const lv = window.innerWidth;
  const hv = window.innerHeight;
  const visible = (el: Element) => {
    const r = el.getBoundingClientRect();
    const s = getComputedStyle(el);
    return r.width > 1 && r.height > 1 && s.visibility !== 'hidden' && s.display !== 'none' && Number(s.opacity) > 0;
  };
  // Une case ou un bouton radio se touche aussi par son libelle : la cible est le <label> englobant.
  const boite = (el: Element) => {
    const champ = el as HTMLInputElement;
    const cible = (champ.type === 'checkbox' || champ.type === 'radio') ? champ.closest('label') ?? el : el;
    return cible.getBoundingClientRect();
  };
  const interactifs = [...zone.querySelectorAll('a[href], button, input:not([type=hidden]), select, textarea, [role=tab], [role=button], summary')]
    .filter((el) => visible(el) && !(el as HTMLButtonElement).disabled);
  const petits = interactifs.filter((el) => { const r = boite(el); return r.width < 44 || r.height < 44; });
  const parType: Record<string, number> = {};
  for (const el of petits) {
    const t = el.tagName === 'A' ? 'lien' : el.tagName === 'BUTTON' ? 'bouton' : el.getAttribute('role') === 'tab' ? 'onglet' : 'champ';
    parType[t] = (parType[t] ?? 0) + 1;
  }
  const defilables = [...zone.querySelectorAll('*')].filter((el) => {
    const s = getComputedStyle(el);
    return (s.overflowX === 'auto' || s.overflowX === 'scroll') && el.scrollWidth > el.clientWidth + 1 && visible(el);
  });
  const dansDefilable = (el: Element) => defilables.some((d) => d !== el && d.contains(el));
  const coupes = [...zone.querySelectorAll('*')].filter((el) => visible(el) && !dansDefilable(el) && !defilables.includes(el)
    && el.getBoundingClientRect().right > lv + 1 && el.children.length === 0);
  const tableaux = [...zone.querySelectorAll('table')].filter(visible);
  const libelle = (el: Element) => (el.getAttribute('aria-label') ?? (el as HTMLElement).innerText ?? '').replace(/\s+/g, ' ').trim().slice(0, 50);
  return {
    hauteur_en_ecrans: Math.round((zone.scrollHeight / hv) * 10) / 10,
    largeur_document: document.documentElement.scrollWidth,
    deborde_la_page: document.documentElement.scrollWidth > lv + 1,
    elements_coupes_a_droite: coupes.length,
    zones_a_defilement_horizontal: defilables.length,
    plus_grand_defilement: Math.round(Math.max(1, ...defilables.map((d) => d.scrollWidth / Math.max(1, d.clientWidth))) * 10) / 10,
    interactifs: interactifs.length,
    cibles_sous_44: petits.length,
    cibles_de_40_a_43: petits.filter((el) => { const r = boite(el); return Math.min(r.width, r.height) >= 40; }).length,
    cibles_sous_40: petits.filter((el) => { const r = boite(el); return Math.min(r.width, r.height) < 40; }).length,
    cibles_sous_44_hauteur: interactifs.filter((el) => boite(el).height < 44).length,
    cibles_sous_24: interactifs.filter((el) => { const r = boite(el); return r.width < 24 || r.height < 24; }).length,
    par_type_sous_44: parType,
    onglets: [...zone.querySelectorAll('[role=tab]')].filter(visible).length,
    tableaux: tableaux.length,
    colonnes_max: Math.max(0, ...tableaux.map((t) => t.querySelectorAll('thead th').length)),
    // Lignes de liste affichees (cartes sur telephone, lignes de tableau) : 0 = ecran mesure sans donnee.
    lignes_de_donnees: zone.querySelectorAll('ul[aria-label="Lignes"] > li, table tbody tr').length,
    champs: [...zone.querySelectorAll('input:not([type=hidden]), select, textarea')].filter(visible).length,
    titres: [...zone.querySelectorAll('h1, h2, h3')].filter(visible).length,
    mots: ((zone as HTMLElement).innerText ?? '').split(/\s+/).filter(Boolean).length,
    actions: [...zone.querySelectorAll('a[href], button, [role=tab]')].filter(visible).map(libelle).filter(Boolean).slice(0, 60),
  };
}, selecteur);

const attendreCalme = async (page: Page) => {
  await page.waitForLoadState('networkidle', { timeout: 15_000 }).catch(() => undefined);
  await page.waitForTimeout(400);
};

const nouvellePage = async (browser: Browser, viewport: { width: number; height: number }) => {
  const contexte = await browser.newContext({ viewport, hasTouch: viewport.width < 500, locale: 'fr-FR' });
  const page = await contexte.newPage();
  // Poste de mesure charge : un module differe peut mettre plus de 20 s a s'ouvrir.
  page.setDefaultTimeout(45_000);
  return { contexte, page };
};

// Fonctions serveur lues par les ecrans mesures : reponses de test a la forme
// attendue par l'ecran (indicateurs du Dispatch, ressources du shift).
const CODES_INDICATEURS = ['voyages_planifies', 'voyages_crees', 'voyages_a_affecter', 'voyages_affectes', 'voyages_engages', 'voyages_en_cours', 'voyages_termines',
  'voyages_suspendus', 'voyages_annules', 'voyages_a_reaffecter', 'anomalies', 'camions_disponibles', 'camions_en_mission', 'camions_en_attente', 'camions_immobilises',
  'camions_liberes', 'chauffeurs_disponibles', 'chargement_disponible', 'tonnes_planifiees', 'tonnes_transportees', 'tonnes_validees', 'cycle_moyen', 'attente_chargement', 'attente_depot'];
const preparerApi = async (page: Page, jeu: Jeu) => {
  await simulerApi(page, jeu);
  const maintenant = new Date().toISOString();
  await page.route('**/rest/v1/rpc/indicateurs_dispatch', (route) => repondre(route, CODES_INDICATEURS.map((code, i) => ({
    code, libelle: code.replaceAll('_', ' '), valeur: i % 5 === 0 ? null : i, unite: '', source: 'jeu de test', filtre: 'tous', calcule_le: maintenant }))));
  await page.route('**/rest/v1/rpc/ressources_dispatch', (route) => repondre(route, {
    calcule_le: maintenant,
    camions: [{ id: 'v1', registration: 'RC-1001', etat: 'affecte' }, { id: 'v2', registration: 'RC-1002', etat: 'disponible' }, { id: 'v9', registration: 'RC-1009', etat: 'immobilise' }],
    chauffeurs: [{ id: 'c1', name: 'Alpha Test', etat: 'affecte' }, { id: 'c2', name: 'Bah Test', etat: 'disponible' }],
    engins: [{ id: 'l1', registration: 'CAT-980L-01', etat: 'disponible' }],
    points_chargement: [], destinations: [], routes_fermees: [], objectif: null, dossiers_ouverts: [], sources: {},
  }));
  await page.route('**/rest/v1/rpc/controles_avant_affectation', (route) => repondre(route, []));
  await page.route('**/rest/v1/rpc/mes_validations', (route) => repondre(route, []));
};

const entreesMenu = (page: Page) => page.getByRole('navigation', { name: 'Sections' }).getByRole('listitem').getByRole('button');
const menu = (page: Page, libelle: string) => page.getByRole('navigation', { name: 'Sections' }).getByRole('button', { name: libelle, exact: true });
const echapper = (t: string) => t.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
/**
 * Menu par niveaux (lot S1) : une entree d'un niveau replie (2 ou 3) demande
 * d'abord de deplier ce niveau, d'un clic compte comme les autres. Le niveau
 * est celui qui contient l'entree (contenu present, masque tant que replie).
 */
const deplierPour = async (page: Page, libelle: string) => {
  if (await menu(page, libelle).count()) return;
  const nav = page.locator('nav[aria-label="Sections"]');
  const niveau = await nav.locator('[data-niveau]')
    .filter({ has: page.locator('button[data-vue]', { hasText: new RegExp(`^\\s*${echapper(libelle)}\\s*$`) }) }).first().getAttribute('data-niveau', { timeout: 3000 }).catch(() => null);
  if (niveau) await nav.locator(`[data-niveau="${niveau}"] > button[aria-expanded="false"]`).click();
};

// ─── A. Menu par role (mesure executee) ─────────────────────────────────────

test('A. menu et Mon travail par role', async ({ browser }) => {
  test.skip(!MATRICE, 'matrice-roles.json absente : lancer extraire-base-rejouee.sh');
  test.setTimeout(900_000);
  const resultat: Record<string, unknown> = {};
  for (const role of MATRICE!.roles) {
    const { contexte, page } = await nouvellePage(browser, BUREAU);
    await preparerApi(page, jeuDuRole(role));
    await page.goto('/');
    await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible({ timeout: 60_000 });
    await attendreCalme(page);
    const nav = page.getByRole('navigation', { name: 'Sections' });
    const hauteurMenu = await nav.evaluate((el) => Math.round((el.scrollHeight / Math.max(1, el.clientHeight)) * 10) / 10);
    const sections = await nav.locator('button[aria-expanded]').allInnerTexts();
    const entrees = await entreesMenu(page).allInnerTexts();
    const choix = page.getByRole('navigation', { name: 'Choisir un espace' });
    const espaces = (await choix.count()) ? await choix.getByRole('button').allInnerTexts() : [];
    const espaceAffiche = await page.getByRole('heading', { name: /^Espace / }).allInnerTexts();
    const tuiles = await page.locator('ul[aria-label^="Tâches de l\'espace"] > li').count();
    const actionsRapides = await page.locator('section, div').filter({ has: page.getByRole('heading', { name: 'Actions rapides' }) }).last().getByRole('link').allInnerTexts();
    const accueil = await mesurerEcran(page);
    // Lot S1 : niveau 1 visible a l'arrivee ; niveaux 2 et 3 comptes en les depliant.
    const groupeNiveau1 = nav.getByRole('group', { name: 'Mon travail' });
    const niveau1 = (await groupeNiveau1.count()) ? (await groupeNiveau1.getByRole('listitem').allInnerTexts()).map((x) => x.trim()) : null;
    const niveaux: Record<string, number> = {};
    for (const n of [2, 3]) {
      const bascule = nav.locator(`[data-niveau="${n}"] > button[aria-expanded]`);
      if (!(await bascule.count())) continue;
      if ((await bascule.getAttribute('aria-expanded')) === 'false') await bascule.click();
      niveaux[`niveau_${n}`] = await nav.locator(`#niveau-menu-${n} li`).count();
    }
    const totalDeplie = await entreesMenu(page).count();
    const hauteurDeplie = await nav.evaluate((el) => Math.round((el.scrollHeight / Math.max(1, el.clientHeight)) * 10) / 10);
    resultat[role] = {
      sections_visibles: sections.length,
      entrees_menu_visibles: entrees.length,
      sections: sections.map((s) => s.trim()),
      entrees: entrees.map((s) => s.trim()),
      // Hauteur de la liste du menu rapportee a sa zone visible (1440 x 900, etat a l'arrivee).
      hauteur_du_menu_en_zones_visibles: hauteurMenu,
      niveau_1_entrees: niveau1 ? niveau1.length : null,
      niveau_1: niveau1,
      niveaux_replies_a_l_arrivee: niveaux,
      entrees_menu_tous_niveaux_deplies: totalDeplie,
      hauteur_du_menu_tous_niveaux_deplies: hauteurDeplie,
      mon_travail: {
        espaces_proposes: espaces.length || espaceAffiche.length,
        espaces: espaces.length ? espaces.map((s) => s.trim()) : espaceAffiche,
        espace_affiche_a_l_arrivee: espaceAffiche[0] ?? null,
        tuiles_de_l_espace_affiche: tuiles,
        actions_rapides: actionsRapides.length,
        liens_et_boutons_de_la_page: accueil.interactifs,
        hauteur_en_ecrans_1440x900: accueil.hauteur_en_ecrans,
      },
    };
    await contexte.close().catch(() => undefined);
  }
  ecrire('mesure-menu-par-role.json', {
    methode: 'mesure (execute) : front reel construit, API simulee, un compte par role avec la matrice role x module de matrice-roles.json ; ecran 1440 x 900',
    mesure_le: new Date().toISOString(), source_matrice: MATRICE!.source, par_role: resultat,
  });
});

// ─── B. Parcours des cinq scenarios (section 10 du mandat) ──────────────────

interface Etape { nom: string; faire: (page: Page) => Promise<void> }
interface Parcours {
  id: string; scenario: string; variante: string; role: string; ecran: 'bureau' | 'telephone';
  /** Simulations propres au parcours (fonctions serveur, stockage), posees apres simulerApi. */
  preparer?: (page: Page, jeu: Jeu) => Promise<void>;
  extra?: Jeu;
  depart?: string;
  etapes: Etape[];
  /** Ce qui reste a faire dans la realite et n'est pas execute ici (compte statique, etiquete). */
  non_execute?: string[];
}

const capturerRpc = async (page: Page, fonction: string, reponse: unknown = null) => {
  const corps: unknown[] = [];
  await page.route(`**/rest/v1/rpc/${fonction}`, (route) => { corps.push(route.request().postDataJSON()); return repondre(route, reponse); });
  return corps;
};

const gabarit = (code: string) => GABARITS?.gabarits.find((g) => g.code === code) ?? null;
const feuille = (code: string, numero: string, extra: Record<string, unknown> = {}, generique = false) => {
  const g = gabarit(code);
  return {
    fiche: {
      id: `f-${code}`, numero, type: g?.type_fiche ?? code, module: 'trips', date_fiche: jour(), etat: 'imprimee', etat_visible: 'imprimee', version: 1,
      site_id: SITE_MINE, site: 'Mine (test)', shift_id: SHIFT, shift: 'Jour', shift_debut: '06:00:00', poste_id: null, poste_date: null,
      vehicle_id: null, engin: null, driver_id: null, chauffeur: null, agent: 'Agent de test', nb_impressions: 1, imprime_le: new Date().toISOString(),
      note: null, nb_ecarts: null, saisie_le: null, valide_le: null, motif_renvoi: null, saisie_par_moi: false, peut_ecrire: true, stockage_id: null, cuve: null, ...extra,
    },
    societe: null, gabarit: g, prevues: [], lignes: [], ecarts: [], ...(generique ? { generique: { entete: {}, lignes: [] } } : {}),
  };
};
const simulerFiche = async (page: Page, code: string, numero: string, extra: Record<string, unknown> = {}, generique = false) => {
  await capturerRpc(page, 'trouver_fiche', `f-${code}`);
  await capturerRpc(page, 'fiche_feuille', feuille(code, numero, extra, generique));
  await capturerRpc(page, 'imprimer_fiche', { fiche_id: `f-${code}`, numero });
};

const PDF = { name: 'justificatif-test.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF-1.4\n% test\n') };
const simulerDepotPiece = async (page: Page) => {
  let pieces: unknown[] = [];
  await page.route('**/rest/v1/pieces_jointes*', (route) => repondre(route, pieces));
  await page.route('**/rest/v1/rpc/enregistrer_piece_jointe', (route) => repondre(route, { id: 'p1', chemin: 'voyage/t4/p1.pdf', bucket: 'pieces' }));
  await page.route('**/storage/v1/object/pieces/**', (route) => route.fulfill({ status: 200, contentType: 'application/json', body: JSON.stringify({ Key: 'pieces/voyage/t4/p1.pdf', Id: 'o1' }) }));
  await page.route('**/rest/v1/rpc/confirmer_piece_jointe', (route) => {
    pieces = [{ id: 'p1', objet_type: 'voyage', objet_id: 't4', chemin: 'voyage/t4/p1.pdf', nom: PDF.name, type_mime: PDF.mimeType, taille: 20, sha256: 'a'.repeat(64),
      statut: 'deposee', depose_par: ADMIN, depose_le: new Date().toISOString(), annule_le: null, motif_annulation: null }];
    return repondre(route, 'deposee');
  });
};
/** avancer_voyage simule avec memoire : l'etat du voyage change, l'etape suivante est donc proposee comme en reel. */
const simulerAvancement = async (page: Page, jeu: Jeu) => {
  await page.route('**/rest/v1/rpc/avancer_voyage', (route) => {
    const corps = route.request().postDataJSON() as { p_trip_id: string; p_etat: string };
    const v = (jeu.trips as { id: string; etat: string }[]).find((t) => t.id === corps.p_trip_id);
    if (v) v.etat = corps.p_etat;
    return repondre(route, null);
  });
};

const ouvrirAccueil: Etape = { nom: 'Ouvrir SIGTB (arrivée sur Mon travail)', faire: async (page) => {
  await page.goto('/');
  await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible({ timeout: 60_000 });
} };
/** Retour a Mon travail par le menu (premiere entree du niveau 1) : un clic compte. */
const retourMonTravail: Etape = { nom: 'Revenir à Mon travail (menu)', faire: async (page) => {
  await menu(page, 'Mon travail').click();
  await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible();
} };
/** Espace de Mon travail : celui de l'arrivee s'il convient (0 clic), sinon choisi dans la barre des espaces. */
const espace = (libelle: string): Etape => ({ nom: `Mon travail : espace ${libelle} (affiché à l'arrivée, sinon choisi)`, faire: async (page) => {
  await attendreCalme(page);
  if (await page.getByRole('heading', { name: `Espace ${libelle}` }).count()) return;
  const puce = page.getByRole('navigation', { name: 'Choisir un espace' }).getByRole('button', { name: new RegExp(`^${libelle}`) });
  if (!(await puce.count())) throw new Error(`Aucun espace ${libelle} dans Mon travail pour ce rôle.`);
  await puce.click();
  await expect(page.getByRole('heading', { name: `Espace ${libelle}` })).toBeVisible();
} });
const tuile = (libelle: RegExp, attendu: RegExp, bloque: string): Etape => ({ nom: `Mon travail : tuile ${libelle.source.replace(/^\^/, '')}`, faire: async (page) => {
  const lien = page.getByRole('list', { name: /^Tâches de l'espace/ }).getByRole('link', { name: libelle });
  if (!(await lien.count())) throw new Error(bloque);
  await lien.first().click();
  await expect(page).toHaveURL(attendu);
} });
const parMenu = (libelle: string, attendu: RegExp, telephone = false): Etape => ({ nom: `Menu : ${libelle}`, faire: async (page) => {
  if (telephone) await page.getByRole('button', { name: 'Ouvrir le menu' }).click();
  await deplierPour(page, libelle);
  await menu(page, libelle).click();
  await expect(page).toHaveURL(attendu);
} });
const etapeVoyage = (action: string, enregistrer: RegExp, note?: string): Etape => ({ nom: `Étape du voyage : ${action}${note ? ' (avec observation)' : ''}`, faire: async (page) => {
  await page.getByRole('region', { name: 'Étape suivante' }).getByRole('link', { name: action, exact: true }).click();
  const form = page.getByRole('form');
  await expect(form).toBeVisible();
  if (note) await form.getByRole('textbox', { name: /Motif/ }).fill(note);
  await form.getByRole('button', { name: enregistrer }).click();
  await expect(page.getByRole('article', { name: /^Fiche VYG-M-004/ })).toBeVisible();
} });
const chargement: Etape[] = [
  etapeVoyage('Arrivé au chargement', /Enregistrer : Au chargement/),
  etapeVoyage('Début du chargement', /Enregistrer : En chargement/),
  etapeVoyage('Fin du chargement', /Enregistrer : Chargé/, 'Chargement complet, piste humide (observation de test)'),
];
const joindre: Etape = { nom: 'Joindre un justificatif au voyage (onglet Documents et preuves)', faire: async (page) => {
  await page.getByRole('tab', { name: 'Documents et preuves' }).click();
  const panneau = page.getByRole('tabpanel');
  await panneau.getByLabel('Fichier à joindre').setInputFiles(PDF);
  await panneau.getByRole('button', { name: 'Joindre', exact: true }).click();
  await expect(panneau.getByText(/déposée/i).first()).toBeVisible();
} };
/** Lot S3 : bouton du bloc « Saisies rapides » de Mon travail (roles de terrain). */
const saisieRapide = (libelle: RegExp, attendu: RegExp): Etape => ({ nom: `Mon travail : saisie rapide ${libelle.source}`, faire: async (page) => {
  const lien = page.getByRole('region', { name: 'Saisies rapides' }).getByRole('link', { name: libelle });
  if (!(await lien.count())) throw new Error(`Aucune saisie rapide ${libelle.source} dans Mon travail pour ce rôle.`);
  await lien.first().click();
  await expect(page).toHaveURL(attendu);
} });
const TRIPS_COMMUNS = () => jeuCommun().trips;
/** Voyage charge du camion RC-1002 (releve au depart charge). */
const VOYAGE_CHARGE = () => voyage('t5', 'VYG-M-005', 'LOADED', { vehicle_id: 'v2', driver_id: 'c2' });

/** Formulaire « Enregistrer une livraison CBG » : seuls les champs obligatoires encore vides sont remplis. */
const remplirLivraison = async (page: Page) => {
  const form = page.getByRole('form');
  await expect(form).toBeVisible();
  await form.getByLabel('Référence livraison *').fill('LIV-TEST-14');
  const date = form.getByLabel('Date *');
  if (!(await date.inputValue())) await date.fill(jour());
  const site = form.getByLabel('Site *');
  if (!(await site.inputValue())) await site.selectOption({ label: 'Mine (test)' });
  await form.getByLabel('Quantité livrée (L) *').fill('5000');
  await form.getByLabel('Prix facturé par litre, TTC *').fill('12000');
  const devise = form.getByLabel('Devise du prix *');
  if (!(await devise.inputValue())) await devise.selectOption({ index: 1 });
  await form.getByRole('button', { name: /Enregistrer/ }).click();
  await expect(page).toHaveURL(/\/carburant\/livraisons\/l1/);
};

const PARCOURS: Parcours[] = [
  {
    id: '1a', scenario: '1. Responsable d\'exploitation : camions disponibles, affecter un camion à une mission, suivre', variante: 'menu, recommandation acceptée',
    role: 'operations_manager', ecran: 'bureau',
    preparer: async (page) => { await capturerRpc(page, 'affecter_voyage', null); },
    etapes: [
      ouvrirAccueil,
      parMenu('Dispatch', /\/operations\/dispatch/),
      { nom: 'Voir les camions disponibles (onglet Ressources du Dispatch)', faire: async (page) => {
        await page.getByRole('tab', { name: 'Ressources' }).click();
        await expect(page).toHaveURL(/\/operations\/dispatch\/ressources/);
      } },
      { nom: 'Affecter : revenir aux Affectations et accepter la recommandation du voyage', faire: async (page) => {
        await page.getByRole('tab', { name: 'Affectations' }).click();
        await page.getByRole('button', { name: 'Accepter VYG-M-001' }).click();
      } },
      { nom: 'Suivre : ouvrir le voyage affecté', faire: async (page) => {
        await page.getByRole('link', { name: 'VYG-M-001' }).first().click();
        await expect(page.getByRole('article', { name: /^Fiche VYG-M-001/ })).toBeVisible();
      } },
    ],
  },
  {
    id: '1b', scenario: '1. Responsable d\'exploitation : camions disponibles, affecter un camion à une mission, suivre', variante: 'menu, camion choisi à la main',
    role: 'operations_manager', ecran: 'bureau',
    preparer: async (page) => { await capturerRpc(page, 'affecter_voyage', null); },
    etapes: [
      ouvrirAccueil,
      parMenu('Dispatch', /\/operations\/dispatch/),
      { nom: 'Voir les camions disponibles (onglet Ressources du Dispatch)', faire: async (page) => {
        await page.getByRole('tab', { name: 'Ressources' }).click();
        await expect(page).toHaveURL(/\/operations\/dispatch\/ressources/);
      } },
      { nom: 'Affecter : Modifier, choisir le camion, motif obligatoire, enregistrer', faire: async (page) => {
        await page.getByRole('tab', { name: 'Affectations' }).click();
        await page.getByRole('button', { name: 'Modifier VYG-M-002' }).click();
        const form = page.getByRole('form', { name: 'Modifier l\'affectation' });
        await form.getByLabel('Camion').selectOption({ label: 'RC-1002' });
        await form.getByRole('textbox', { name: /Motif/ }).fill('Camion demandé par le chef de poste (test)');
        await form.getByRole('button', { name: 'Enregistrer la décision' }).click();
        await expect(page.getByRole('tab', { name: 'Affectations' })).toBeVisible();
      } },
      { nom: 'Suivre : ouvrir le voyage affecté', faire: async (page) => {
        await page.getByRole('link', { name: 'VYG-M-002' }).first().click();
        await expect(page.getByRole('article', { name: /^Fiche VYG-M-002/ })).toBeVisible();
      } },
    ],
  },
  {
    id: '1c', scenario: '1. Responsable d\'exploitation : camions disponibles, affecter un camion à une mission, suivre', variante: 'depuis Mon travail (tuile Affecter un camion, espace Chef de poste à l\'arrivée depuis S1)',
    role: 'operations_manager', ecran: 'bureau',
    preparer: async (page) => { await capturerRpc(page, 'affecter_voyage', null); },
    etapes: [
      ouvrirAccueil,
      { nom: 'Voir les camions disponibles : compteur de la tuile Véhicules disponibles, lu à l\'arrivée (sans clic)', faire: async (page) => {
        await attendreCalme(page);
        const compteur = page.getByRole('list', { name: /^Tâches de l'espace/ }).getByRole('link', { name: /Véhicules disponibles/ });
        if (!(await compteur.count())) throw new Error('Aucune tuile de Mon travail ne montre les camions disponibles : il faut ouvrir le Dispatch (onglet Ressources).');
        await expect(compteur.first()).toContainText(/\d/);
      } },
      tuile(/Affecter un camion/, /\/operations\/dispatch/, 'Aucune tuile ni action rapide de Mon travail ne mène à l\'affectation d\'un camion (Dispatch) : le menu reste obligatoire.'),
      { nom: 'Affecter : accepter la recommandation du voyage mis en évidence', faire: async (page) => {
        await expect(page.locator('tr[data-voyage-cible="oui"]')).toContainText('VYG-M-001');
        await page.getByRole('button', { name: 'Accepter VYG-M-001' }).click();
      } },
      { nom: 'Suivre : ouvrir le voyage affecté', faire: async (page) => {
        await page.getByRole('link', { name: 'VYG-M-001' }).first().click();
        await expect(page.getByRole('article', { name: /^Fiche VYG-M-001/ })).toBeVisible();
      } },
    ],
  },
  {
    id: '2a', scenario: '2. Agent de terrain : choisir un camion, enregistrer un chargement, observation, justificatif', variante: 'menu, sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page, jeu) => { await simulerAvancement(page, jeu); await simulerDepotPiece(page); },
    etapes: [
      ouvrirAccueil,
      parMenu('Voyages & Rotations', /\/operations\/voyages/, true),
      { nom: 'Choisir le camion : ouvrir son voyage du jour dans la liste', faire: async (page) => {
        await page.getByText('VYG-M-004').first().click();
        await expect(page.getByRole('article', { name: /^Fiche VYG-M-004/ })).toBeVisible();
      } },
      ...chargement,
      joindre,
    ],
  },
  {
    id: '2b', scenario: '2. Agent de terrain : choisir un camion, enregistrer un chargement, observation, justificatif', variante: 'depuis Mon travail (espace Production, tuile Rotations en cours), sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page, jeu) => { await simulerAvancement(page, jeu); await simulerDepotPiece(page); },
    etapes: [
      ouvrirAccueil,
      // Depuis S1, le logisticien arrive sur l'espace Carburant (espace de son role) : Production se choisit.
      espace('Production'),
      tuile(/Rotations en cours/, /\/operations\/voyages/, 'Aucune tuile Rotations en cours dans l\'espace Production.'),
      { nom: 'Choisir le camion : ouvrir son voyage du jour dans la liste', faire: async (page) => {
        await page.getByText('VYG-M-004').first().click();
        await expect(page.getByRole('article', { name: /^Fiche VYG-M-004/ })).toBeVisible();
      } },
      ...chargement,
      joindre,
    ],
  },
  // Lot S3 (D-262 proposee) : le meme chargement par la saisie rapide, en un ecran.
  {
    id: '2c', scenario: '2. Agent de terrain : choisir un camion, enregistrer un chargement, observation, justificatif', variante: 'depuis Mon travail (saisie rapide Déclarer un chargement, lot S3), sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page, jeu) => { await simulerAvancement(page, jeu); await simulerDepotPiece(page); },
    etapes: [
      ouvrirAccueil,
      saisieRapide(/Déclarer un chargement/, /\/saisie-rapide\/chargement/),
      { nom: 'Choisir le camion (camions affectés à charger) : son voyage du jour est repris', faire: async (page) => {
        await page.getByRole('list', { name: 'Camions' }).getByRole('button', { name: /RC-1001/ }).click();
        await expect(page.locator('[data-voyage="t4"]')).toContainText('VYG-M-004');
      } },
      { nom: 'Joindre la photo du justificatif (au premier plan de l\'écran)', faire: async (page) => {
        const bloc = page.getByRole('region', { name: '3. Photo du justificatif' });
        await bloc.getByLabel('Fichier à joindre').setInputFiles(PDF);
        await bloc.getByRole('button', { name: 'Joindre', exact: true }).click();
        await expect(bloc.getByText(/déposée/i).first()).toBeVisible();
      } },
      { nom: 'Observation, puis enregistrer les trois étapes (heures préremplies)', faire: async (page) => {
        const bloc = page.getByRole('region', { name: '4. Heures et observation' });
        await bloc.getByLabel('Observation (facultatif)').fill('Chargement complet, piste humide (observation de test)');
        await page.getByRole('button', { name: /Enregistrer le chargement/ }).click();
        await expect(page.getByRole('status').filter({ hasText: 'Enregistré' })).toBeVisible();
      } },
    ],
  },
  // Lot S3 : signaler une panne, page d'origine (D-240) puis saisie rapide ; mesure a partir du formulaire ouvert.
  {
    id: 'Pa', scenario: 'P. Signaler une panne avec une photo', variante: 'page « Signaler une panne à l\'atelier » (D-240), formulaire ouvert, sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page) => { await capturerRpc(page, 'creer_demande_atelier', 'd1'); await simulerDepotPiece(page); },
    extra: { v_demandes_atelier: [{ id: 'd1', numero: 'DIA-2026-00001', vehicle_id: 'v1', immatriculation: 'RC-1001', site_nom: 'Mine (test)', categorie: 'freinage', gravite: 'elevee',
      immobilisant: false, description: 'Freins (test)', constate_le: ilYaHeures(0), position_fournie: false, latitude: null, longitude: null, precision_m: null, demande_par: ADMIN,
      demande_par_nom: 'Compte de mesure', demande_le: ilYaHeures(0), statut: 'nouvelle', pris_en_charge_par_nom: null, pris_en_charge_le: null, ordre_travail_id: null,
      ordre_travail_numero: null, traite_par_nom: null, traite_le: null, motif: null, version: 1, nb_pieces: 0, evenement_id: null }] },
    etapes: [
      { nom: 'Ouvrir le formulaire (camion repris de l\'adresse)', faire: async (page) => {
        await page.goto('/maintenance/demandes/nouveau?camion=v1');
        await expect(page.getByRole('form')).toBeVisible({ timeout: 60_000 });
      } },
      { nom: 'Catégorie, gravité, description, envoyer', faire: async (page) => {
        const form = page.getByRole('form');
        await form.getByLabel('Catégorie *').selectOption('freinage');
        await form.getByLabel('Gravité *').selectOption('elevee');
        await form.getByLabel('Description *').fill('Freins qui chauffent dans la descente (test)');
        await form.getByRole('button', { name: 'Envoyer la demande' }).click();
        await expect(page).toHaveURL(/\/maintenance\/demandes\/d1/);
      } },
      { nom: 'Joindre la photo depuis la fiche de la demande', faire: async (page) => {
        await page.getByLabel('Fichier à joindre').setInputFiles(PDF);
        await page.getByRole('button', { name: 'Joindre', exact: true }).click();
        await expect(page.getByText(/déposée/i).first()).toBeVisible();
      } },
    ],
  },
  {
    id: 'Pb', scenario: 'P. Signaler une panne avec une photo', variante: 'saisie rapide « Signaler une panne » (lot S3), écran ouvert, sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page) => { await capturerRpc(page, 'creer_demande_atelier', 'd1'); await simulerDepotPiece(page); },
    etapes: [
      { nom: 'Ouvrir l\'écran (camion repris de l\'adresse)', faire: async (page) => {
        await page.goto('/saisie-rapide/panne?camion=v1');
        await expect(page.locator('[data-camion-choisi="v1"]')).toBeVisible({ timeout: 60_000 });
      } },
      { nom: 'Catégorie et gravité en un toucher, description, envoyer', faire: async (page) => {
        await page.getByRole('button', { name: 'Freinage' }).click();
        await page.getByRole('button', { name: 'Élevée' }).click();
        await page.getByLabel('Ce que vous constatez *').fill('Freins qui chauffent dans la descente (test)');
        await page.getByRole('button', { name: 'Envoyer à l\'atelier' }).click();
        await expect(page.getByRole('region', { name: '3. Photo de la panne' })).toBeVisible();
      } },
      { nom: 'Joindre la photo sur le même écran', faire: async (page) => {
        const bloc = page.getByRole('region', { name: '3. Photo de la panne' });
        await bloc.getByLabel('Fichier à joindre').setInputFiles(PDF);
        await bloc.getByRole('button', { name: 'Joindre', exact: true }).click();
        await expect(bloc.getByText(/déposée/i).first()).toBeVisible();
      } },
    ],
  },
  // Lot S3 : releve kilometrique au depart charge, ecran Kilometrage puis saisie rapide.
  {
    id: 'Ka', scenario: 'K. Relevé kilométrique au départ chargé', variante: 'menu, écran Kilométrage (relevés du voyage), sur téléphone',
    role: 'operations_manager', ecran: 'telephone', extra: { trips: [...TRIPS_COMMUNS(), VOYAGE_CHARGE()], v_releves_compteur: [] },
    preparer: async (page) => { await capturerRpc(page, 'saisir_releve_compteur', 'r1'); await capturerRpc(page, 'dernier_compteur_engin', { valeur: 120000, source: 'fiche', releve_le: null }); },
    etapes: [
      ouvrirAccueil,
      parMenu('Kilométrage', /\/operations\/kilometrage/, true),
      { nom: 'Ouvrir les relevés du voyage du camion', faire: async (page) => {
        await page.getByRole('button', { name: 'Relevés VYG-M-005' }).click();
        await expect(page.getByLabel('Départ chargé compteur')).toBeVisible();
      } },
      { nom: 'Compteur et heure réelle du relevé (heure proposée : 08:00 du jour prévu), enregistrer', faire: async (page) => {
        await page.getByLabel('Départ chargé compteur').fill('120450');
        await page.getByLabel('Départ chargé heure').fill(`${jour()}T00:05`);
        await page.getByRole('button', { name: 'Enregistrer' }).first().click();
        await expect(page.getByText('Relevé enregistré.')).toBeVisible();
      } },
    ],
  },
  {
    id: 'Kb', scenario: 'K. Relevé kilométrique au départ chargé', variante: 'depuis Mon travail (saisie rapide Relevé kilométrique, lot S3), sur téléphone',
    role: 'operations_manager', ecran: 'telephone', extra: { trips: [...TRIPS_COMMUNS(), VOYAGE_CHARGE()], v_releves_compteur: [] },
    preparer: async (page) => { await capturerRpc(page, 'saisir_releve_compteur', 'r1'); await capturerRpc(page, 'dernier_compteur_engin', { valeur: 120000, source: 'fiche', releve_le: null }); },
    etapes: [
      ouvrirAccueil,
      saisieRapide(/Relevé kilométrique/, /\/saisie-rapide\/releve-km/),
      { nom: 'Choisir le camion : voyage du jour et moment « départ chargé » déduits', faire: async (page) => {
        await page.getByRole('list', { name: 'Camions' }).getByRole('button', { name: /RC-1002/ }).click();
        await expect(page.getByRole('button', { name: 'Départ chargé' })).toHaveAttribute('aria-pressed', 'true');
      } },
      { nom: 'Compteur au clavier numérique (heure présente préremplie), enregistrer', faire: async (page) => {
        await page.getByLabel('Compteur (km) *').fill('120450');
        await page.getByRole('button', { name: 'Enregistrer le relevé' }).click();
        await expect(page.getByRole('region', { name: '3. Photo du compteur' })).toBeVisible();
      } },
    ],
  },
  {
    id: '3a', scenario: '3. Chef de parc : véhicules disponibles, pannes, interventions en cours', variante: 'menu',
    role: 'fleet_manager', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      parMenu('Véhicules et engins', /\/flotte\/engins/),
      { nom: 'Filtrer les véhicules sur le statut', faire: async (page) => {
        const filtre = page.getByLabel('Filtrer : Statut');
        await expect(filtre).toBeVisible();
        await expect(page.getByRole('button', { name: /RC-1002/ }).first()).toBeVisible();
        const options = (await filtre.locator('option').allTextContents()).map((o) => o.trim());
        const disponible = options.find((o) => /dispon/i.test(o));
        if (!disponible) throw new Error(`Filtre Statut sans valeur « disponible » (valeurs : ${options.join(', ')})`);
        await filtre.selectOption({ label: disponible });
      } },
      parMenu('Immobilisations', /\/maintenance\/immobilisations/),
      parMenu('Interventions Neemba', /\/maintenance\/interventions/),
    ],
  },
  {
    id: '3b', scenario: '3. Chef de parc : véhicules disponibles, pannes, interventions en cours', variante: 'depuis Mon travail (espace Parc, à l\'arrivée depuis S1)',
    role: 'fleet_manager', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      espace('Parc'),
      { nom: 'Lire les compteurs de l\'espace Parc : véhicules disponibles, immobilisations ouvertes, interventions Neemba (sans clic)', faire: async (page) => {
        const taches = page.getByRole('list', { name: 'Tâches de l\'espace Parc' });
        for (const t of [/Véhicules disponibles/, /Immobilisations ouvertes/, /Interventions Neemba/]) await expect(taches.getByRole('link', { name: t })).toContainText(/\d/);
      } },
      tuile(/^Véhicules disponibles/, /\/flotte\/engins\?f\.statut=disponible/, 'Aucune tuile de Mon travail ne montre les véhicules disponibles : le menu (Flotte, Véhicules et engins) reste obligatoire.'),
      retourMonTravail,
      tuile(/^Immobilisations ouvertes/, /\/maintenance\/immobilisations/, 'Aucune tuile de Mon travail n\'ouvre les pannes.'),
      retourMonTravail,
      tuile(/^Interventions Neemba/, /\/maintenance\/interventions/, 'Aucune tuile de Mon travail n\'ouvre les interventions.'),
    ],
  },
  {
    id: '4a', scenario: '4. Responsable carburant : réception, distribution, stock', variante: 'menu',
    role: 'logistician', ecran: 'bureau',
    preparer: async (page) => {
      await capturerRpc(page, 'enregistrer_livraison_cbg', 'l1');
      await simulerFiche(page, 'FC', 'FC-000000-001', { module: 'fuel', stockage_id: 's1', cuve: 'CUVE-01' });
      await capturerRpc(page, 'saisir_fiche_carburant', { ecarts: 0 });
    },
    etapes: [
      ouvrirAccueil,
      parMenu('Livraisons et factures CBG', /\/carburant\/livraisons/),
      { nom: 'Réception : Nouvelle livraison, champs obligatoires, enregistrer', faire: async (page) => {
        await page.getByRole('link', { name: 'Nouvelle livraison' }).click();
        await remplirLivraison(page);
      } },
      parMenu('Distribution aux engins', /\/carburant\/distribution/),
      { nom: 'Distribution : imprimer la fiche FC (cuve, date, poste)', faire: async (page) => {
        await page.getByRole('link', { name: /Imprimer une fiche/ }).first().click();
        await expect(page.getByRole('heading', { name: 'Imprimer une fiche de distribution' })).toBeVisible();
        const cuve = page.getByLabel('Cuve source');
        if (!(await cuve.inputValue())) await cuve.selectOption({ index: 1 });
        const poste = page.getByLabel('Poste', { exact: true });
        if (!(await poste.inputValue())) await poste.selectOption({ index: 1 });
        await page.getByRole('button', { name: /Imprimer la fiche/ }).click();
        await expect(page.getByRole('article', { name: /Fiche FC-000000-001/ })).toBeVisible();
      } },
      { nom: 'Distribution : saisir la fiche FC revenue du terrain (une ligne)', faire: async (page) => {
        await menu(page, 'Distribution aux engins').click();
        await page.getByRole('link', { name: /Saisir une fiche/ }).first().click();
        await page.getByLabel('Numéro de la fiche').first().fill('FC-000000-001');
        await page.getByRole('button', { name: 'Ouvrir', exact: true }).click();
        await expect(page.getByRole('button', { name: 'Enregistrer la saisie' })).toBeVisible();
        const champs = page.locator('#contenu-principal').locator('input[aria-label$="ligne 1"], select[aria-label$="ligne 1"]');
        const n = await champs.count();
        for (let i = 0; i < n; i += 1) {
          const champ = champs.nth(i);
          const type = await champ.getAttribute('type');
          const balise = await champ.evaluate((el) => el.tagName);
          if (balise === 'SELECT') await champ.selectOption({ index: 1 }).catch(() => undefined);
          else if (type === 'checkbox') await champ.check();
          else if (type === 'time') await champ.fill('08:00');
          else await champ.fill((await champ.getAttribute('inputmode')) === 'decimal' ? '100' : 'RC-1001');
        }
        for (const releve of await page.locator('#contenu-principal fieldset input[inputmode="decimal"]').all()) await releve.fill('5000');
        await page.getByRole('button', { name: 'Enregistrer la saisie' }).click();
        await expect(page.getByRole('status').filter({ hasText: /saisie/ }).first()).toBeVisible();
      } },
      parMenu('Réceptions, cuves et inventaires', /\/carburant\/cuves/),
    ],
    non_execute: [
      'Validation de la fiche FC par une autre personne que celle qui l\'a saisie (compte différent) : 1 écran, 1 clic au minimum, motif obligatoire s\'il y a un écart (SaisieFiche.tsx, bloc « Contrôle »).',
      'Réception en cuve : la livraison CBG enregistrée ci-dessus ne met pas le carburant en cuve. Deux chemins : la fiche FCL (imprimer, saisir, valider par une autre personne), ou la saisie directe sur téléphone ajoutée par D-241 (parcours 4c).',
      'Remise de la feuille au pompiste, remplissage et signature sur papier, retour de la feuille : hors application.',
    ],
  },
  {
    id: '4b', scenario: '4. Responsable carburant : réception, distribution, stock', variante: 'depuis Mon travail (espace Carburant)',
    role: 'logistician', ecran: 'bureau',
    preparer: async (page) => { await capturerRpc(page, 'enregistrer_livraison_cbg', 'l1'); },
    etapes: [
      ouvrirAccueil,
      espace('Carburant'),
      { nom: 'Réception : tuile Réception CBG, champs obligatoires, enregistrer', faire: async (page) => {
        await page.getByRole('link', { name: /^Réception CBG/ }).click();
        await remplirLivraison(page);
      } },
      retourMonTravail,
      espace('Carburant'),
      { nom: 'Stock : chercher dans l\'espace Carburant un accès au stock des cuves et l\'ouvrir', faire: async (page) => {
        await attendreCalme(page);
        const lien = page.locator('#contenu-principal a[href$="/carburant/cuves"]');
        if (!(await lien.count())) throw new Error('Aucune tuile de l\'espace Carburant n\'ouvre le stock des cuves (liste) : les tuiles ouvrent des saisies ; le menu reste obligatoire pour consulter le stock.');
        await lien.first().click();
        await expect(page).toHaveURL(/\/carburant\/cuves/);
      } },
    ],
  },
  {
    id: '4c', scenario: '4. Responsable carburant : réception, distribution, stock', variante: 'depuis Mon travail, saisie sur le terrain (D-241), sur téléphone',
    role: 'logistician', ecran: 'telephone',
    preparer: async (page) => { await capturerRpc(page, 'receptionner_livraison_cbg_terrain', 'r1'); },
    etapes: [
      ouvrirAccueil,
      { nom: 'Mon travail : choisir l\'espace Carburant', faire: async (page) => {
        await page.getByRole('navigation', { name: 'Choisir un espace' }).getByRole('button', { name: /^Carburant/ }).click();
        await expect(page.getByRole('heading', { name: 'Espace Carburant' })).toBeVisible();
      } },
      { nom: 'Tuile Saisie sur le terrain', faire: async (page) => {
        await page.getByRole('link', { name: /Saisie sur le terrain/ }).click();
        await expect(page).toHaveURL(/\/carburant\/terrain/);
      } },
      { nom: 'Réception en cuve : livraison, cuve, volumes, méthode, enregistrer', faire: async (page) => {
        const zone = page.locator('#contenu-principal');
        const livraison = zone.getByLabel(/Livraison CBG/);
        if (!(await livraison.inputValue())) await livraison.selectOption({ index: 1 });
        const cuve = zone.getByLabel('Cuve de réception');
        if (!(await cuve.inputValue())) await cuve.selectOption({ index: 1 });
        await zone.getByLabel('Volume mesuré (L)').fill('5000');
        await zone.getByLabel('Volume accepté (L)').fill('5000');
        const methode = zone.getByLabel('Méthode de mesure');
        if (!(await methode.inputValue())) await methode.selectOption({ index: 1 });
        await zone.getByRole('button', { name: 'Enregistrer', exact: true }).click();
        await expect(zone.locator('[role="status"], [role="alert"]').first()).toBeVisible();
      } },
    ],
    non_execute: [
      'La livraison CBG (référence, quantité, prix) doit avoir été enregistrée avant, dans « Livraisons et factures CBG » : mesurée au parcours 4a.',
      'La distribution aux engins n\'a pas de saisie directe sur téléphone : elle reste par la fiche FC (parcours 4a).',
    ],
  },
  {
    id: '5a', scenario: '5. Responsable financier : activités facturables, justificatifs, rapprochements, clôtures', variante: 'menu',
    role: 'accountant', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      parMenu('Réconciliation mensuelle', /\/finance\/rapprochements/),
      { nom: 'Activités facturables : ouvrir la réconciliation du mois, onglet Lignes', faire: async (page) => {
        await page.getByRole('button', { name: /^Réconciliation CBG-2026-01/ }).click();
        await expect(page).toHaveURL(/\/finance\/rapprochements\/r1/);
        await page.getByRole('tab', { name: /Voyages à rapprocher/ }).click();
      } },
      parMenu('Pesée CBG', /\/operations\/pesee/),
      { nom: 'Justificatifs : espace E. Dossier de pesée', faire: async (page) => {
        await page.getByRole('tab', { name: /Dossier de pesée/ }).click();
        await expect(page).toHaveURL(/\/operations\/pesee\/dossier/);
      } },
      { nom: 'Rapprochements : espace C. Rapprochement', faire: async (page) => {
        await page.getByRole('tab', { name: /Rapprochement/ }).click();
        await expect(page).toHaveURL(/\/operations\/pesee\/rapprochement/);
      } },
      parMenu('Contrôles et clôtures', /\/operations\/controles/),
    ],
    non_execute: [
      'Clôture de la réconciliation : le lien « Clôturer » n\'apparaît que lorsqu\'aucune ligne ne reste à examiner (jeu de test : 1 ligne hors tolérance) ; décision motivée par ligne puis clôture (ActionReconciliation.tsx).',
      'Émission et signature de la facture (signature réservée au rôle director, D-029).',
    ],
  },
  {
    id: '5b', scenario: '5. Responsable financier : activités facturables, justificatifs, rapprochements, clôtures', variante: 'depuis Mon travail (espace Finance, à l\'arrivée depuis S1)',
    role: 'accountant', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      espace('Finance'),
      tuile(/^Activités facturables/, /\/finance\/rapprochements/, 'Mon travail du rôle accountant ne mène pas à la réconciliation : aucun espace Finance, le menu reste obligatoire.'),
      { nom: 'Activités facturables : ouvrir la réconciliation du mois, onglet Lignes', faire: async (page) => {
        await page.getByRole('button', { name: /^Réconciliation CBG-2026-01/ }).click();
        await expect(page).toHaveURL(/\/finance\/rapprochements\/r1/);
        await page.getByRole('tab', { name: /Voyages à rapprocher/ }).click();
      } },
      retourMonTravail,
      tuile(/^Justificatifs de pesée/, /\/operations\/pesee\/dossier/, 'Aucune tuile de Mon travail n\'ouvre le dossier de pesée.'),
      { nom: 'Rapprochements : espace C. Rapprochement', faire: async (page) => {
        await page.getByRole('tab', { name: /Rapprochement/ }).click();
        await expect(page).toHaveURL(/\/operations\/pesee\/rapprochement/);
      } },
      retourMonTravail,
      tuile(/^Contrôles et clôtures/, /\/operations\/controles/, 'Aucune tuile de Mon travail n\'ouvre les contrôles et clôtures.'),
    ],
    non_execute: [
      'Clôture de la réconciliation et signature de la facture : comme au parcours 5a.',
    ],
  },
  {
    id: 'N', scenario: 'Notifications : cloche des alertes de la barre du haut', variante: 'rôle sans droit de lecture des rapports (chauffeur)',
    role: 'driver', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      { nom: 'Cliquer la cloche des alertes (depuis S1 : affichée seulement si l\'écran des alertes est autorisé)', faire: async (page) => {
        await attendreCalme(page);
        const cloche = page.getByRole('button', { name: /^(\d+ alertes actives|Alertes)$/ });
        if (!(await cloche.count())) return;
        await cloche.click();
        await expect(page).toHaveURL(/\/pilotage\/controle/);
      } },
      { nom: 'Vérifier que la cloche ouvre un écran lisible par ce rôle', faire: async (page) => {
        await attendreCalme(page);
        if (await page.getByRole('heading', { name: 'Accès non autorisé' }).count()) {
          throw new Error('La cloche, affichée à tous les rôles, ouvre la page « Accès non autorisé » pour ce rôle (le Centre des décisions exige la lecture du module reports).');
        }
      } },
    ],
  },
  {
    id: 'R', scenario: 'Raccourci : recherche globale (Ctrl K)', variante: 'chercher un camion par son immatriculation et l\'ouvrir',
    role: 'operations_manager', ecran: 'bureau',
    etapes: [
      ouvrirAccueil,
      { nom: 'Ctrl K, taper l\'immatriculation, Entrée', faire: async (page) => {
        await page.keyboard.press('Control+k');
        const champ = page.getByRole('dialog', { name: 'Recherche globale' }).getByLabel('Rechercher');
        await champ.fill('RC-1001');
        await expect(page.getByRole('dialog', { name: 'Recherche globale' }).getByRole('button', { name: /RC-1001/ }).first()).toBeVisible();
        await page.screenshot({ path: join(CAPTURES_SORTIE, 'recherche-resultats.jpg'), type: 'jpeg', quality: 55 }).catch(() => undefined);
        await champ.press('Enter');
        await expect(page.getByRole('dialog', { name: 'Recherche globale' })).toHaveCount(0);
      } },
      { nom: 'Vérifier que la recherche ouvre la fiche du camion trouvé', faire: async (page) => {
        await attendreCalme(page);
        const adresse = new URL(page.url()).pathname;
        if (!/\/flotte\/engins\/v1/.test(adresse)) throw new Error(`La recherche ouvre la liste du module (${adresse}), pas la fiche du camion trouvé : il faut le rechercher une seconde fois dans la liste.`);
      } },
    ],
  },
];

/** Codes de couleur du terminal dans les messages d'erreur de Playwright. */
const COULEURS = new RegExp(`${String.fromCharCode(27)}\\[[0-9;]*m`, 'g');

test('B. parcours des cinq scenarios', async ({ browser }) => {
  test.skip(!MATRICE, 'matrice-roles.json absente : lancer extraire-base-rejouee.sh');
  test.setTimeout(1_800_000);
  mkdirSync(CAPTURES_SORTIE, { recursive: true });
  const resultats: unknown[] = [];
  // Ecrit apres chaque parcours : une mesure faite n'est pas perdue si la suite s'interrompt.
  const consigner = () => ecrire('mesure-parcours.json', {
    methode: 'mesure (execute) : front reel construit, API simulee (e2e/api-simulee.ts), evenements comptes dans la page (clics reels, champs ayant recu une saisie, changements d\'adresse)',
    definitions: {
      clics: 'evenements click reels emis dans la page',
      champs_texte: 'champs distincts remplis au clavier',
      listes: 'listes deroulantes distinctes changees (deux touchers reels sur telephone, comptees pour un geste)',
      cases: 'cases cochees (deja comptees dans les clics)',
      fichiers: 'fichiers joints (le choix du fichier dans l\'explorateur du telephone n\'est pas compte)',
      touches: 'raccourcis clavier (Ctrl K, Entree)',
      changements_ecran: 'changements d\'adresse (chemin), hors premier chargement ; un changement d\'onglet dans une fiche n\'en est pas un',
      gestes: 'clics + champs_texte + listes + fichiers + touches',
    },
    mesure_le: new Date().toISOString(), source_matrice: MATRICE!.source, parcours_prevus: PARCOURS.length, parcours: resultats,
  });
  for (const p of PARCOURS) {
    const { contexte, page } = await nouvellePage(browser, p.ecran === 'telephone' ? TELEPHONE : BUREAU);
    const jeu = jeuDuRole(p.role, p.extra);
    await preparerApi(page, jeu);
    await p.preparer?.(page, jeu);
    const compteurs = await instrumenter(page);
    const etapes: unknown[] = [];
    let bloque: { etape: string; motif: string } | null = null;
    let avant = releve(compteurs);
    for (const [i, e] of p.etapes.entries()) {
      try {
        await e.faire(page);
        await page.waitForTimeout(250);
      } catch (erreur) {
        bloque = { etape: e.nom, motif: String(erreur instanceof Error ? erreur.message : erreur).replace(COULEURS, '').split('\n').slice(0, 3).join(' ').slice(0, 500) };
      }
      const apres = releve(compteurs);
      etapes.push({ rang: i + 1, etape: e.nom, execute: !bloque, ...difference(avant, apres), adresse: new URL(page.url()).pathname });
      avant = apres;
      if (bloque) break;
    }
    // Etat de l'ecran a la fin du parcours, ou a l'etape qui bloque (preuve jointe a l'audit).
    await page.screenshot({ path: join(CAPTURES_SORTIE, `parcours-${p.id}.jpg`), type: 'jpeg', quality: 55 }).catch(() => undefined);
    resultats.push({
      id: p.id, scenario: p.scenario, variante: p.variante, role: p.role, ecran: p.ecran === 'telephone' ? '375 x 812' : '1440 x 900',
      execute_jusqu_au_bout: !bloque, bloque_a: bloque,
      total: releve(compteurs),
      // Le premier chargement de la page n'est pas un geste : seuls les changements d'ecran suivants sont comptes.
      ecrans_traverses: compteurs.adresses.map(chemin).filter((a, i, t) => i === 0 || a !== t[i - 1]),
      etapes,
      non_execute: p.non_execute ?? [],
    });
    consigner();
    await contexte.close().catch(() => undefined);
  }
});

// ─── E. Captures du menu (lot S1 : avant et apres, 1440 et 375 px) ─────────

test('E. captures du menu par role', async ({ browser }) => {
  test.skip(!MATRICE, 'matrice-roles.json absente : lancer extraire-base-rejouee.sh');
  test.setTimeout(600_000);
  mkdirSync(CAPTURES_SORTIE, { recursive: true });
  for (const role of ['operations_manager', 'accountant', 'admin']) {
    for (const ecran of [BUREAU, TELEPHONE]) {
      const { contexte, page } = await nouvellePage(browser, ecran);
      await preparerApi(page, jeuDuRole(role));
      await page.goto('/');
      await expect(page.getByRole('heading', { name: 'Mon travail', level: 1 })).toBeVisible({ timeout: 60_000 });
      await attendreCalme(page);
      if (ecran === TELEPHONE) {
        await page.getByRole('button', { name: 'Ouvrir le menu' }).click();
        await page.waitForTimeout(400);
      }
      await page.screenshot({ path: join(CAPTURES_SORTIE, `menu-${role}-${ecran.width}.jpg`), type: 'jpeg', quality: 60 }).catch(() => undefined);
      await contexte.close().catch(() => undefined);
    }
  }
});

// ─── C. Ecrans des operations quotidiennes sur telephone (375 x 812) ────────

/** `repere` : action principale de l'ecran, dont on mesure la distance au haut de la page (en ecrans de 812 px). */
const ECRANS: { nom: string; adresse: string; capture?: string; repere?: { nom: string; selecteur: string } }[] = [
  { nom: 'Mon travail', adresse: '/mon-travail', capture: 'mon-travail' },
  { nom: 'Tableau de bord', adresse: '/tableau-de-bord' },
  { nom: 'Mes validations', adresse: '/validations' },
  { nom: 'Dispatch', adresse: '/operations/dispatch', capture: 'dispatch', repere: { nom: 'premier bouton Accepter une affectation', selecteur: 'button[aria-label^="Accepter VYG"]' } },
  { nom: 'Voyages & Rotations (liste)', adresse: '/operations/voyages' },
  { nom: 'Voyage (fiche)', adresse: '/operations/voyages/t4', capture: 'voyage', repere: { nom: 'bloc Étape suivante', selecteur: 'section[aria-label="Étape suivante"]' } },
  { nom: 'Mon poste (chef de poste)', adresse: '/operations/mon-poste' },
  { nom: 'Carte des événements', adresse: '/operations/carte-evenements' },
  { nom: 'Postes de travail', adresse: '/operations/postes' },
  { nom: 'Kilométrage', adresse: '/operations/kilometrage' },
  { nom: 'Pesée CBG', adresse: '/operations/pesee' },
  { nom: 'Événements terrain', adresse: '/operations/evenements' },
  { nom: 'Contrôles et clôtures', adresse: '/operations/controles' },
  { nom: 'Véhicules et engins (liste)', adresse: '/flotte/engins' },
  { nom: 'Immobilisations', adresse: '/maintenance/immobilisations' },
  { nom: 'Interventions Neemba', adresse: '/maintenance/interventions' },
  { nom: 'Distribution aux engins', adresse: '/carburant/distribution' },
  { nom: 'Livraisons et factures CBG', adresse: '/carburant/livraisons' },
  { nom: 'Réceptions, cuves et inventaires', adresse: '/carburant/cuves' },
  { nom: 'Carburant sur le terrain (D-241)', adresse: '/carburant/terrain', capture: 'carburant-terrain' },
  { nom: 'Magasin sur le terrain (D-241)', adresse: '/achats/magasin-terrain' },
  { nom: 'Pneus sur le terrain (D-241)', adresse: '/flotte/pneus-terrain' },
  { nom: 'Réconciliation mensuelle', adresse: '/finance/rapprochements' },
  { nom: 'Facturation', adresse: '/finance/factures' },
  { nom: 'Coûts', adresse: '/finance/couts' },
  { nom: 'Rapports', adresse: '/pilotage/rapports' },
  { nom: 'Centre de pilotage', adresse: '/pilotage/commandement' },
  { nom: 'Prévisions et optimisation (D-244)', adresse: '/pilotage/previsions' },
];

test('C. ecrans quotidiens sur telephone', async ({ browser }) => {
  test.setTimeout(1_800_000);
  const { contexte, page } = await nouvellePage(browser, TELEPHONE);
  await preparerApi(page, jeuDuRole('admin'));
  mkdirSync(CAPTURES_SORTIE, { recursive: true });
  const ecrans: unknown[] = [];
  for (const e of ECRANS) {
    await page.goto(e.adresse);
    await attendreCalme(page);
    const refuse = await page.getByRole('heading', { name: /Accès non autorisé|Introuvable/ }).count();
    const m = await mesurerEcran(page);
    if (e.capture) await page.screenshot({ path: join(CAPTURES_SORTIE, `telephone-${e.capture}.jpg`), type: 'jpeg', quality: 55 }).catch(() => undefined);
    const position = e.repere ? await page.locator(e.repere.selecteur).first().evaluate((el) => Math.round((el.getBoundingClientRect().top / window.innerHeight) * 10) / 10).catch(() => null) : undefined;
    ecrans.push({ ecran: e.nom, adresse: e.adresse, affiche: refuse === 0, ...m,
      ...(e.repere ? { action_principale: e.repere.nom, action_principale_a_n_ecrans_du_haut: position } : {}) });
  }
  // Le menu en tiroir et la barre du haut, mesures une fois.
  await page.goto('/mon-travail');
  await attendreCalme(page);
  const barre = await mesurerEcran(page, 'header');
  await page.getByRole('button', { name: 'Ouvrir le menu' }).click();
  await page.waitForTimeout(400);
  const tiroir = await mesurerEcran(page, 'aside[aria-label="Menu principal"]');
  const hauteurTiroir = await page.evaluate(() => {
    const nav = document.querySelector('nav[aria-label="Sections"]');
    return nav ? Math.round((nav.scrollHeight / window.innerHeight) * 10) / 10 : null;
  });
  await contexte.close().catch(() => undefined);
  ecrire('mesure-ecrans-mobile.json', {
    methode: 'mesure (execute) : front reel construit, API simulee, compte admin (tous les ecrans ouverts), fenetre 375 x 812 tactile ; mesures prises dans la zone de contenu (#contenu-principal)',
    definitions: {
      hauteur_en_ecrans: 'hauteur du contenu divisee par 812 px',
      deborde_la_page: 'la page entiere defile horizontalement',
      elements_coupes_a_droite: 'elements visibles dont le bord droit depasse 375 px hors d\'une zone a defilement (contenu coupe)',
      zones_a_defilement_horizontal: 'blocs (tableaux, barres d\'onglets) qui demandent un defilement horizontal ; plus_grand_defilement = largeur du contenu / largeur visible',
      cibles_sous_44: 'liens, boutons, onglets et champs actifs dont la largeur ou la hauteur est inferieure a 44 px (case a cocher : mesuree avec son libelle)',
      cibles_de_40_a_43: 'parmi les cibles sous 44 px, celles dont la plus petite dimension vaut 40 a 43 px (hauteur standard des boutons et champs de l\'application)',
      cibles_sous_40: 'parmi les cibles sous 44 px, celles dont la plus petite dimension est inferieure a 40 px',
      cibles_sous_24: 'meme mesure au seuil de 24 px',
    },
    mesure_le: new Date().toISOString(), ecrans, barre_du_haut: barre, menu_tiroir: { ...tiroir, hauteur_de_la_liste_en_ecrans: hauteurTiroir },
  });
});

// ─── D. Formulaires rendus (telephone) ──────────────────────────────────────

interface DefFormulaire {
  nom: string; adresse: string;
  fiche?: { code: string; numero: string; generique?: boolean; extra?: Record<string, unknown> };
  /** Ecran de saisie sans balise form : mesure dans la zone de contenu. */
  contenu?: boolean;
  /** Formulaire atteint par un geste dans l'ecran (pas par son adresse). */
  acces?: (page: Page) => Promise<void>;
  capture?: string;
}
const FORMULAIRES: DefFormulaire[] = [
  { nom: 'Nouveau voyage', adresse: '/operations/voyages/nouveau' },
  { nom: 'Affectation modifiée (Dispatch)', adresse: '/operations/dispatch', acces: async (page) => {
    await page.getByRole('button', { name: 'Modifier VYG-M-002' }).click();
    await expect(page.getByRole('form', { name: 'Modifier l\'affectation' })).toBeVisible();
  } },
  { nom: 'Étape du voyage (arrivée au chargement)', adresse: '/operations/voyages/t4/etape?vers=AT_LOADING' },
  { nom: 'Fiche de rotation FR (saisie)', adresse: '/operations/voyages/fiche/saisir?numero=FR-000000-001', fiche: { code: 'FR', numero: 'FR-000000-001', extra: { vehicle_id: 'v1', engin: 'RC-1001' } }, capture: 'fiche-fr' },
  { nom: 'Relevé de pesée de l\'agent FCBG (saisie)', adresse: '/operations/pesee/fiche/saisir?numero=FCBG-000000-001', fiche: { code: 'FCBG', numero: 'FCBG-000000-001' } },
  { nom: 'Relevé kilométrique FKM (saisie)', adresse: '/operations/kilometrage/fiche/saisir?numero=FKM-000000-001', fiche: { code: 'FKM', numero: 'FKM-000000-001', generique: true } },
  { nom: 'Pointage des engins FP (saisie)', adresse: '/flotte/engins/fiche/saisir?numero=FP-000000-001', fiche: { code: 'FP', numero: 'FP-000000-001', generique: true, extra: { vehicle_id: 'l1', engin: 'CAT-980L-01' } } },
  { nom: 'Distribution de carburant FC (saisie)', adresse: '/carburant/distribution/fiche/saisir?numero=FC-000000-001', fiche: { code: 'FC', numero: 'FC-000000-001', extra: { module: 'fuel', stockage_id: 's1', cuve: 'CUVE-01' } } },
  { nom: 'Fiche de distribution FC (impression)', adresse: '/carburant/distribution/fiche/imprimer', contenu: true },
  { nom: 'Livraison de carburant CBG', adresse: '/carburant/livraisons/nouveau' },
  { nom: 'Réception en cuve sur le terrain (D-241)', adresse: '/carburant/terrain', contenu: true },
  { nom: 'Réception en cuve FCL (saisie)', adresse: '/carburant/cuves/fiche/saisir?numero=FCL-000000-001', fiche: { code: 'FCL', numero: 'FCL-000000-001', generique: true, extra: { module: 'fuel', stockage_id: 's1', cuve: 'CUVE-01' } } },
  { nom: 'Immobilisation FIMM (saisie)', adresse: '/maintenance/immobilisations/fiche/saisir?numero=FIMM-000000-001', fiche: { code: 'FIMM', numero: 'FIMM-000000-001', generique: true } },
  { nom: 'Immobilisation (ancienne déclaration directe)', adresse: '/maintenance/immobilisations/nouveau' },
  { nom: 'Ordre de travail', adresse: '/maintenance/ordres/nouveau' },
  { nom: 'Déclarer un problème', adresse: '/operations/evenements/nouveau' },
  { nom: 'Signaler une panne à l\'atelier', adresse: '/maintenance/demandes/nouveau' },
  // Lot S3 (D-262 proposee) : saisies rapides, ouvertes depuis la fiche du camion (camion dans l'adresse).
  { nom: 'Déclarer un chargement (saisie rapide)', adresse: '/saisie-rapide/chargement?camion=v1', contenu: true, capture: 'saisie-chargement', acces: async (page) => { await expect(page.locator('[data-voyage="t4"]')).toBeVisible({ timeout: 30_000 }); } },
  { nom: 'Relevé kilométrique (saisie rapide)', adresse: '/saisie-rapide/releve-km?camion=v1', contenu: true, capture: 'saisie-releve-km', acces: async (page) => { await expect(page.getByLabel('Compteur (km) *')).toBeVisible({ timeout: 30_000 }); } },
  { nom: 'Signaler une panne (saisie rapide)', adresse: '/saisie-rapide/panne?camion=v1', contenu: true, capture: 'saisie-panne', acces: async (page) => { await expect(page.getByLabel('Ce que vous constatez *')).toBeVisible({ timeout: 30_000 }); } },
  { nom: 'Ouvrir un poste', adresse: '/operations/postes/nouveau' },
  { nom: 'Coût', adresse: '/finance/couts/nouveau' },
  { nom: 'Facture Neemba', adresse: '/finance/factures-neemba/nouveau' },
  { nom: 'Réconciliation', adresse: '/finance/rapprochements/nouveau' },
  { nom: 'Paiement fournisseur', adresse: '/finance/paiements/nouveau' },
  { nom: 'Véhicule ou engin', adresse: '/flotte/engins/nouveau' },
  { nom: 'Chauffeur', adresse: '/flotte/chauffeurs/nouveau' },
  { nom: 'Bon de commande', adresse: '/achats/commandes/nouveau' },
  { nom: 'Objectif de production', adresse: '/operations/planification/nouveau' },
  { nom: 'Compte utilisateur', adresse: '/admin/utilisateurs/nouveau' },
];

interface MesureFormulaire {
  conteneur: string; champs: number; obligatoires: number; facultatifs: number; desactives: number; preremplis: number;
  listes: number; texte: number; cases: number; fichiers: number; hauteur_en_ecrans: number; cibles_sous_44: number; cibles_sous_40: number; interactifs: number;
  zones_a_defilement_horizontal: number; plus_grand_defilement: number; lignes_de_grille: number; libelles: string[]; champs_replies: number;
}

const mesurerFormulaire = (page: Page, dansMain: boolean) => page.evaluate((main): MesureFormulaire => {
  const zone = (main ? null : document.querySelector('#contenu-principal form')) ?? document.querySelector('#contenu-principal') ?? document.body;
  const hv = window.innerHeight;
  // Lot S3 : un champ d'un bloc replie (<details> ferme, « Plus d'options ») n'est pas affiche a
  // l'ouverture ; Chromium lui donne pourtant une boite (content-visibility). Il est compte a part.
  // Aucun des formulaires de l'audit n'avait de champ dans un bloc replie : la reference ne change pas.
  const replie = (el: Element) => { const d = el.parentElement?.closest('details'); return !!d && !d.open && !el.closest('summary'); };
  const visible = (el: Element) => { const r = el.getBoundingClientRect(); const s = getComputedStyle(el); return r.width > 1 && r.height > 1 && s.visibility !== 'hidden' && s.display !== 'none' && !replie(el); };
  const champsReplies = [...zone.querySelectorAll('input:not([type=hidden]), select, textarea')].filter(replie).length;
  const controles = ([...zone.querySelectorAll('input:not([type=hidden]), select, textarea')] as (HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement)[]).filter(visible);
  // Texte du libelle sans le contenu du champ qu'il englobe (options d'une liste, texte saisi).
  const texteSansChamp = (label: Element | null | undefined) => {
    if (!label) return null;
    const copie = label.cloneNode(true) as Element;
    copie.querySelectorAll('select, input, textarea').forEach((x) => x.remove());
    return copie.textContent;
  };
  const libelle = (c: HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement) =>
    (c.getAttribute('aria-label') ?? texteSansChamp(c.labels?.[0]) ?? texteSansChamp(c.closest('label')) ?? c.getAttribute('placeholder') ?? c.name ?? '').replace(/\s+/g, ' ').trim().slice(0, 70);
  const requis = (c: HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement) => {
    const texte = (texteSansChamp(c.labels?.[0]) ?? texteSansChamp(c.closest('label')) ?? '').trim();
    return c.required || c.getAttribute('aria-required') === 'true' || /\*/.test(texte) || /\*\s*$/.test(c.getAttribute('aria-label') ?? '');
  };
  const actifs = controles.filter((c) => !c.disabled);
  const estCase = (c: Element) => c instanceof HTMLInputElement && (c.type === 'checkbox' || c.type === 'radio');
  const prerempli = (c: HTMLInputElement | HTMLSelectElement | HTMLTextAreaElement) => (estCase(c) ? (c as HTMLInputElement).checked : c.value !== '');
  const interactifs = [...zone.querySelectorAll('a[href], button, input:not([type=hidden]), select, textarea, [role=tab]')].filter((el) => visible(el) && !(el as HTMLButtonElement).disabled);
  const boite = (el: Element) => (estCase(el) ? el.closest('label') ?? el : el).getBoundingClientRect();
  const defilables = [...zone.querySelectorAll('*')].filter((el) => {
    const s = getComputedStyle(el);
    return (s.overflowX === 'auto' || s.overflowX === 'scroll') && el.scrollWidth > el.clientWidth + 1 && visible(el);
  });
  return {
    conteneur: zone.tagName === 'FORM' ? `form « ${zone.getAttribute('aria-label') ?? ''} »` : 'zone de contenu',
    champs: actifs.length,
    champs_replies: champsReplies,
    obligatoires: actifs.filter(requis).length,
    facultatifs: actifs.filter((c) => !requis(c)).length,
    desactives: controles.length - actifs.length,
    preremplis: actifs.filter(prerempli).length,
    listes: actifs.filter((c) => c instanceof HTMLSelectElement).length,
    texte: actifs.filter((c) => !(c instanceof HTMLSelectElement) && !estCase(c) && (c as HTMLInputElement).type !== 'file').length,
    cases: actifs.filter(estCase).length,
    fichiers: actifs.filter((c) => (c as HTMLInputElement).type === 'file').length,
    hauteur_en_ecrans: Math.round(((zone.tagName === 'FORM' ? zone.getBoundingClientRect().height : zone.scrollHeight) / hv) * 10) / 10,
    cibles_sous_44: interactifs.filter((el) => { const r = boite(el); return r.width < 44 || r.height < 44; }).length,
    cibles_sous_40: interactifs.filter((el) => { const r = boite(el); return r.width < 40 || r.height < 40; }).length,
    interactifs: interactifs.length,
    zones_a_defilement_horizontal: defilables.length,
    plus_grand_defilement: Math.round(Math.max(1, ...defilables.map((d) => d.scrollWidth / Math.max(1, d.clientWidth))) * 10) / 10,
    lignes_de_grille: [...zone.querySelectorAll('table tbody tr')].filter((tr) => tr.querySelector('input, select')).length,
    libelles: actifs.map((c) => `${libelle(c)}${requis(c) ? ' [obligatoire]' : ''}${prerempli(c) ? ' [prérempli]' : ''}`),
  };
}, dansMain);

test('D. formulaires rendus sur telephone', async ({ browser }) => {
  test.setTimeout(1_800_000);
  mkdirSync(CAPTURES_SORTIE, { recursive: true });
  const formulaires: unknown[] = [];
  for (const f of FORMULAIRES) {
    if (f.fiche && !gabarit(f.fiche.code)) {
      formulaires.push({ formulaire: f.nom, adresse: f.adresse, rendu: false, motif: `non execute : gabarit ${f.fiche.code} absent de gabarits-fiches.json (base rejouee)` });
      continue;
    }
    const { contexte, page } = await nouvellePage(browser, TELEPHONE);
    await preparerApi(page, jeuDuRole('admin'));
    // Lot S3 : MESURE_SITE_CHOISI=1 rejoue le bloc avec un site choisi dans la barre du haut (preremplissage du site).
    if (SITE_CHOISI) await page.addInitScript((site) => { localStorage.setItem('sigtb.site', site); }, SITE_MINE);
    if (f.fiche) await simulerFiche(page, f.fiche.code, f.fiche.numero, f.fiche.extra, f.fiche.generique);
    await page.goto(f.adresse);
    await attendreCalme(page);
    if (f.acces) {
      try { await f.acces(page); } catch (erreur) {
        formulaires.push({ formulaire: f.nom, adresse: f.adresse, rendu: false, motif: `formulaire non atteint : ${String(erreur instanceof Error ? erreur.message : erreur).split('\n')[0].slice(0, 200)}` });
        await contexte.close().catch(() => undefined);
        continue;
      }
    }
    const titre = (await page.locator('#contenu-principal h1, #contenu-principal h2').first().innerText().catch(() => '')).trim();
    const aUnFormulaire = (await page.locator('#contenu-principal form').count()) > 0;
    if (f.fiche) {
      const ouverte = await page.getByRole('button', { name: 'Enregistrer la saisie' }).count();
      if (!ouverte) {
        const alerte = (await page.getByRole('alert').first().innerText().catch(() => '')).trim();
        formulaires.push({ formulaire: f.nom, adresse: f.adresse, rendu: false, titre, motif: `fiche non ouverte en saisie sur l'API simulee${alerte ? ` : ${alerte.slice(0, 200)}` : ''}` });
        await contexte.close().catch(() => undefined);
        continue;
      }
    } else if (!aUnFormulaire && !f.contenu) {
      const texte = (await page.locator('#contenu-principal').innerText().catch(() => '')).replace(/\s+/g, ' ').trim().slice(0, 300);
      formulaires.push({ formulaire: f.nom, adresse: f.adresse, rendu: false, titre, motif: 'aucun formulaire a cette adresse', texte_affiche: texte });
      await contexte.close().catch(() => undefined);
      continue;
    }
    const m = await mesurerFormulaire(page, Boolean(f.fiche) || Boolean(f.contenu));
    if (f.capture) await page.screenshot({ path: join(CAPTURES_SORTIE, `telephone-${f.capture}.jpg`), type: 'jpeg', quality: 55 }).catch(() => undefined);
    formulaires.push({ formulaire: f.nom, adresse: new URL(page.url()).pathname, rendu: true, titre, gabarit: f.fiche ? `${f.fiche.code} v${gabarit(f.fiche.code)?.version}` : undefined, ...m });
    await contexte.close().catch(() => undefined);
  }
  ecrire(SITE_CHOISI ? 'mesure-formulaires-site-choisi.json' : 'mesure-formulaires.json', {
    methode: 'mesure (execute) : front reel construit, API simulee, compte admin, fenetre 375 x 812 ; champs comptes dans le formulaire affiche a l\'ouverture (les champs conditionnels non affiches ne sont pas comptes) ; fiches : gabarit reel lu dans la base rejouee (gabarits-fiches.json), nombre de lignes propose par l\'ecran a l\'ouverture',
    mesure_le: new Date().toISOString(), source_gabarits: GABARITS?.source ?? null, formulaires,
  });
});
