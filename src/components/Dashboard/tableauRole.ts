// Tableaux de bord par role (D-223 proposee) : catalogue des cartes, filtres
// lus et ecrits dans l'adresse, periode precedente, tendances et alertes
// actionnables. Fonctions pures, testees dans tableauRole.test.ts. Aucune
// valeur n'est estimee ici : chaque chiffre vient de la fonction serveur
// tableau_de_bord_indicateurs ; un ecart n'est calcule que si les deux
// valeurs existent et sont de meme nature.

import type { Fiabilite } from '../Pilotage/pilotage';
import type { NiveauVerite } from '../ui/niveauxVerite';

export type RoleTdb = 'dg' | 'exploitation' | 'parc' | 'finances';

export interface IndicateurTdb {
  domaine: string; code: string; libelle: string; valeur: number | null; unite: string | null; source: string;
  fiabilite: Fiabilite; detail: string | null; periode_debut: string; periode_fin: string; calcule_le: string;
  nature: 'periode' | 'instantane' | string; verite: NiveauVerite;
}

/** Sens favorable d'un indicateur (couleur de la tendance) ; neutre = sans jugement. */
export type Sens = 'hausse' | 'baisse' | 'neutre';

export interface DefCarte {
  /** Code exact, ou prefixe suivi de `_` pour les indicateurs par devise (factures_emises_usd...). */
  code: string;
  parDevise?: boolean;
  titre: string;
  sens: Sens;
  /** Ecran de traitement ou de detail. */
  vue: string;
  /** Ce qu'il faut saisir pour voir l'indicateur, et ou. */
  aSaisir: string;
  vueSaisie: string;
  /** Comparaison a l'objectif de production (objectifs_production). */
  objectif?: boolean;
}

const c = (code: string, titre: string, sens: Sens, vue: string, aSaisir: string, vueSaisie = vue, extra: Partial<DefCarte> = {}): DefCarte =>
  ({ code, titre, sens, vue, aSaisir, vueSaisie, ...extra });

// Cartes communes (une seule definition par indicateur, reprise par role).
const K = {
  tonnesRetenues: c('tonnes_retenues', 'Tonnes retenues', 'hausse', 'reconciliation',
    'Voyages livrés avec ticket CBG, puis une réconciliation mensuelle qui retient les lignes facturables', 'reconciliation', { objectif: true }),
  tonnesProvisoires: c('tonnes_provisoires', 'Tonnes provisoires', 'neutre', 'trips',
    'Voyages livrés avec un poids (ticket CBG, pesée d\'arrivée ou relevé KOGON)', 'tickets-cbg'),
  partRetenue: c('part_retenue', 'Part des voyages retenus', 'hausse', 'reconciliation',
    'Une réconciliation de la période (Contrats et finance > Réconciliation mensuelle)'),
  rotations: c('rotations_terminees', 'Rotations terminées', 'hausse', 'trips',
    'Voyages créés au Dispatch et menés jusqu\'à la livraison', 'dispatch'),
  cycle: c('temps_cycle', 'Temps de cycle moyen', 'baisse', 'cycles',
    'Départs et retours au chargement enregistrés sur les voyages (événements ou GPS de la tablette)', 'trips'),
  sansTicket: c('livres_sans_ticket', 'Voyages livrés sans ticket CBG', 'baisse', 'tickets-cbg',
    'Voyages livrés : le compteur se remplit dès qu\'un voyage livré n\'a pas de ticket', 'tickets-cbg'),
  ecartsReleve: c('ecarts_releve_ouverts', 'Écarts du relevé CBG non décidés', 'baisse', 'tickets-cbg',
    'Import du relevé CBG de la période (Opérations > Pesée CBG)'),
  objectif: c('objectif', 'Objectif de production', 'neutre', 'planification',
    'Un objectif de production par jour et par site (Opérations > Planification)'),
  realisation: c('realisation', 'Réalisation de l\'objectif', 'hausse', 'planification',
    'Un objectif de production et des voyages livrés pesés', 'planification'),
  facturesEmises: c('factures_emises', 'Factures CBG émises (TTC)', 'hausse', 'invoices',
    'Facture préparée depuis une réconciliation clôturée, signée puis émise', 'invoices', { parDevise: true }),
  facturationNette: c('facturation_nette', 'Facturation CBG nette (après avoirs)', 'hausse', 'invoices',
    'Factures émises et avoirs émis sur la période (Contrats et finance > Facturation)', 'invoices', { parDevise: true }),
  encaissements: c('encaissements', 'Encaissements', 'hausse', 'recouvrement',
    'Encaissements saisis sur les factures émises (Contrats et finance > Recouvrement)', 'recouvrement', { parDevise: true }),
  retard: c('factures_en_retard', 'Factures CBG en retard', 'baisse', 'recouvrement',
    'Factures émises avec une date d\'échéance'),
  creances: c('creances_ouvertes', 'Créances clients ouvertes', 'baisse', 'recouvrement',
    'Factures émises et leurs encaissements', 'recouvrement', { parDevise: true }),
  ecartNeemba: c('ecart_neemba', 'Écart factures Neemba', 'baisse', 'factures-neemba',
    'Factures Neemba saisies puis contrôlées (pointages et tarif du contrat)', 'factures-neemba', { parDevise: true }),
  neembaAControler: c('factures_neemba_a_controler', 'Factures Neemba à contrôler', 'baisse', 'factures-neemba',
    'Factures Neemba saisies (Contrats et finance > Contrôle factures Neemba)'),
  coutTonne: c('cout_par_tonne', 'Coût par tonne', 'baisse', 'tco-analysis',
    'Coûts par engin (factures du loueur contrôlées, coûts saisis) et tonnage retenu', 'tco-analysis', { parDevise: true }),
  litres: c('litres_distribues', 'Carburant distribué (validé)', 'neutre', 'fuel',
    'Fiches de distribution FC saisies et validées (Carburant > Distribution aux engins)'),
  litresTonne: c('litres_par_tonne', 'Litres par tonne', 'baisse', 'fuel-dashboard',
    'Distributions validées et voyages livrés pesés', 'fuel'),
  enginsActifs: c('engins_actifs', 'Engins en service', 'hausse', 'vehicles',
    'Engins enregistrés avec leur site (Flotte > Véhicules et engins)'),
  immobilisations: c('immobilisations_ouvertes', 'Immobilisations en cours', 'baisse', 'immobilisations',
    'Immobilisations déclarées (Maintenance > Immobilisations)'),
  heuresImmo: c('heures_immobilisation', 'Heures d\'immobilisation', 'baisse', 'immobilisations',
    'Immobilisations déclarées avec leur début et leur fin'),
  interventions: c('interventions_en_retard', 'Interventions Neemba en retard', 'baisse', 'interventions-loueur',
    'Demandes d\'intervention au loueur avec délai contractuel saisi'),
  incidents: c('incidents', 'Incidents déclarés', 'baisse', 'incidents', 'Incidents déclarés (RH et HSE > Incidents)'),
  resteAPayer: c('reste_a_payer', 'Reste à payer fournisseurs', 'neutre', 'paiements',
    'Factures du loueur contrôlées et bons de commande reçus', 'factures-neemba', { parDevise: true }),
};

export const ROLES_TDB: { id: RoleTdb; libelle: string; cartes: DefCarte[] }[] = [
  { id: 'dg', libelle: 'Direction générale', cartes: [
    K.tonnesRetenues, K.tonnesProvisoires, K.realisation, K.rotations, K.facturesEmises, K.facturationNette, K.encaissements,
    K.creances, K.coutTonne, K.ecartNeemba, K.litresTonne] },
  { id: 'exploitation', libelle: 'Exploitation', cartes: [
    K.tonnesProvisoires, K.tonnesRetenues, K.objectif, K.realisation, K.rotations, K.cycle, K.sansTicket, K.ecartsReleve, K.partRetenue] },
  { id: 'parc', libelle: 'Chef de parc', cartes: [
    K.enginsActifs, K.immobilisations, K.heuresImmo, K.interventions, K.litres, K.litresTonne, K.coutTonne, K.incidents] },
  { id: 'finances', libelle: 'Finances', cartes: [
    K.facturesEmises, K.facturationNette, K.encaissements, K.creances, K.retard, K.partRetenue, K.ecartNeemba, K.neembaAControler, K.resteAPayer, K.coutTonne] },
];

/** Vue par defaut selon le role du compte (enum UserRole, D-012). */
export const roleParDefaut = (role: string | null | undefined): RoleTdb => {
  switch (role) {
    case 'director': case 'admin': return 'dg';
    case 'fleet_manager': case 'maintenance_chief': return 'parc';
    case 'accountant': case 'contract_manager': return 'finances';
    default: return 'exploitation';
  }
};

// ---------------------------------------------------------------------------
// Periodes et filtres dans l'adresse

const JOUR = 86_400_000;
const ISO = /^\d{4}-\d{2}-\d{2}$/;

export const jourIsoLocal = (d: Date) =>
  `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;

const versDate = (j: string) => new Date(`${j}T00:00:00Z`);
const versIso = (d: Date) => d.toISOString().slice(0, 10);
const dateValide = (j: string | undefined): j is string => !!j && ISO.test(j) && !Number.isNaN(versDate(j).getTime()) && versIso(versDate(j)) === j;

/** Nombre de jours d'une periode (bornes comprises). */
export const dureeJours = (debut: string, fin: string) => Math.round((versDate(fin).getTime() - versDate(debut).getTime()) / JOUR) + 1;

/** Periode de meme duree qui precede immediatement [debut, fin]. */
export const periodePrecedente = (debut: string, fin: string): { debut: string; fin: string } => {
  const n = dureeJours(debut, fin);
  const finPrec = new Date(versDate(debut).getTime() - JOUR);
  return { debut: versIso(new Date(finPrec.getTime() - (n - 1) * JOUR)), fin: versIso(finPrec) };
};

export type Raccourci = 'jour' | '7j' | 'mois' | 'mois-precedent';

export const RACCOURCIS: { id: Raccourci; libelle: string }[] = [
  { id: 'jour', libelle: 'Aujourd\'hui' }, { id: '7j', libelle: '7 jours' },
  { id: 'mois', libelle: 'Mois en cours' }, { id: 'mois-precedent', libelle: 'Mois précédent' },
];

export const periodeRaccourci = (r: Raccourci, aujourdhui: string): { debut: string; fin: string } => {
  const a = versDate(aujourdhui);
  if (r === 'jour') return { debut: aujourdhui, fin: aujourdhui };
  if (r === '7j') return { debut: versIso(new Date(a.getTime() - 6 * JOUR)), fin: aujourdhui };
  if (r === 'mois') return { debut: `${aujourdhui.slice(0, 7)}-01`, fin: aujourdhui };
  const premier = new Date(Date.UTC(a.getUTCFullYear(), a.getUTCMonth() - 1, 1));
  const dernier = new Date(Date.UTC(a.getUTCFullYear(), a.getUTCMonth(), 0));
  return { debut: versIso(premier), fin: versIso(dernier) };
};

export interface FiltresTdb { role: RoleTdb; debut: string; fin: string; site: string; engin: string; page: number }

const ROLES_IDS = new Set<string>(ROLES_TDB.map((r) => r.id));
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * Filtres lus dans la requete de l'adresse (?vue=&du=&au=&site=&engin=&p=).
 * Une valeur illisible est ignoree (valeur par defaut), jamais devinee ;
 * periode inversee ou de plus d'un an : periode par defaut (jour courant).
 */
export const lireFiltres = (requete: Record<string, string>, defaut: { role: RoleTdb; site: string; aujourdhui: string }): FiltresTdb => {
  const role = ROLES_IDS.has(requete.vue) ? (requete.vue as RoleTdb) : defaut.role;
  let debut = dateValide(requete.du) ? requete.du : defaut.aujourdhui;
  let fin = dateValide(requete.au) ? requete.au : debut;
  if (fin < debut || dureeJours(debut, fin) > 367) { debut = defaut.aujourdhui; fin = defaut.aujourdhui; }
  const site = requete.site === undefined ? defaut.site : UUID.test(requete.site) ? requete.site : '';
  const engin = UUID.test(requete.engin ?? '') ? requete.engin : '';
  const p = Number(requete.p);
  return { role, debut, fin, site, engin, page: Number.isInteger(p) && p > 0 ? p : 1 };
};

/** Requete d'adresse des filtres (les valeurs par defaut sont ecrites : l'adresse se partage telle quelle). */
export const ecrireFiltres = (f: FiltresTdb, autres: Record<string, string> = {}): Record<string, string> => ({
  ...autres, vue: f.role, du: f.debut, au: f.fin, site: f.site, engin: f.engin, p: f.page > 1 ? String(f.page) : '',
});

// ---------------------------------------------------------------------------
// Cartes, tendances, objectif

export interface Tendance { ecart: number; ecartPct: number | null; favorable: boolean | null }

export interface Carte {
  def: DefCarte;
  /** Code reel (avec la devise pour un indicateur par devise). */
  code: string;
  indicateur: IndicateurTdb | null;
  precedent: IndicateurTdb | null;
  tendance: Tendance | null;
  /** Raison de l'absence de tendance (lecture honnete, jamais une fleche vide). */
  sansTendance: string | null;
  /** Ecart a l'objectif en % (tonnes retenues / objectif), si les deux sont mesures. */
  objectifPct: number | null;
}

const arrondir = (n: number, d = 1) => Math.round(n * 10 ** d) / 10 ** d;

/** Tendance entre deux mesures de meme code ; null si l'une manque ou si l'indicateur est un instantane. */
export const tendance = (a: IndicateurTdb | null, b: IndicateurTdb | null, sens: Sens): { t: Tendance | null; raison: string | null } => {
  if (!a || a.valeur === null) return { t: null, raison: 'Sans données sur la période' };
  if (a.nature === 'instantane') return { t: null, raison: 'Valeur à l\'heure du calcul, sans période de comparaison' };
  if (!b || b.valeur === null) return { t: null, raison: 'Sans données sur la période précédente' };
  const ecart = arrondir(a.valeur - b.valeur, 2);
  const ecartPct = b.valeur === 0 ? null : arrondir(((a.valeur - b.valeur) / Math.abs(b.valeur)) * 100);
  const favorable = sens === 'neutre' || ecart === 0 ? null : (sens === 'hausse') === (ecart > 0);
  return { t: { ecart, ecartPct, favorable }, raison: null };
};

const correspond = (def: DefCarte, code: string) => (def.parDevise ? code === def.code || code.startsWith(`${def.code}_`) : code === def.code);

/**
 * Cartes d'un role : une par indicateur (une par devise pour les montants),
 * avec la mesure precedente de meme code. Un indicateur absent de la
 * reponse donne une carte vide (« indicateur indisponible »), jamais 0.
 */
export const cartesDuRole = (role: RoleTdb, courants: IndicateurTdb[], precedents: IndicateurTdb[] | null): Carte[] => {
  const defs = ROLES_TDB.find((r) => r.id === role)?.cartes ?? [];
  const prec = new Map((precedents ?? []).map((i) => [i.code, i]));
  const objectif = courants.find((i) => i.code === 'objectif') ?? null;
  return defs.flatMap((def) => {
    const lignes = courants.filter((i) => correspond(def, i.code));
    const liste: (IndicateurTdb | null)[] = lignes.length ? lignes : [null];
    return liste.map((i) => {
      const p = i ? prec.get(i.code) ?? null : null;
      const { t, raison } = precedents === null ? { t: null, raison: 'Période précédente non chargée' } : tendance(i, p, def.sens);
      const objectifPct = def.objectif && i?.valeur != null && objectif?.valeur ? arrondir((i.valeur / objectif.valeur) * 100) : null;
      return { def, code: i?.code ?? def.code, indicateur: i, precedent: p, tendance: t, sansTendance: raison, objectifPct };
    });
  });
};

// ---------------------------------------------------------------------------
// Alertes actionnables : un compteur non nul mene a l'ecran de traitement.

export type Gravite = 'danger' | 'attention' | 'info';

export interface Alerte { code: string; message: string; gravite: Gravite; vue: string; action: string }

const REGLES_ALERTES: { code: string; gravite: Gravite; vue: string; action: string; message: (n: number) => string }[] = [
  { code: 'livres_sans_ticket', gravite: 'danger', vue: 'tickets-cbg', action: 'Saisir les tickets', message: (n) => `${n} voyage(s) livré(s) sans ticket CBG : non facturables` },
  { code: 'ecarts_releve_ouverts', gravite: 'attention', vue: 'tickets-cbg', action: 'Décider les écarts', message: (n) => `${n} écart(s) du relevé CBG non décidé(s)` },
  { code: 'factures_en_retard', gravite: 'danger', vue: 'recouvrement', action: 'Relancer', message: (n) => `${n} facture(s) CBG en retard de paiement` },
  { code: 'factures_neemba_a_controler', gravite: 'attention', vue: 'factures-neemba', action: 'Contrôler', message: (n) => `${n} facture(s) Neemba à contrôler avant paiement` },
  { code: 'interventions_en_retard', gravite: 'attention', vue: 'interventions-loueur', action: 'Suivre', message: (n) => `${n} intervention(s) Neemba hors délai contractuel` },
  { code: 'immobilisations_ouvertes', gravite: 'info', vue: 'immobilisations', action: 'Voir', message: (n) => `${n} engin(s) immobilisé(s)` },
  { code: 'paiements_a_controler', gravite: 'attention', vue: 'paiements', action: 'Contrôler', message: (n) => `${n} paiement(s) à contrôler a posteriori` },
  { code: 'bons_a_approuver', gravite: 'info', vue: 'purchases', action: 'Approuver', message: (n) => `${n} bon(s) de commande à approuver` },
  { code: 'actions_en_retard', gravite: 'attention', vue: 'incidents', action: 'Traiter', message: (n) => `${n} action(s) corrective(s) en retard` },
  { code: 'controles_non_conformes', gravite: 'attention', vue: 'controles-depart', action: 'Voir', message: (n) => `${n} contrôle(s) avant départ non conforme(s)` },
];

const RANG: Record<Gravite, number> = { danger: 0, attention: 1, info: 2 };

export const alertesActionnables = (indicateurs: IndicateurTdb[]): Alerte[] => {
  const alertes: Alerte[] = [];
  for (const r of REGLES_ALERTES) {
    const i = indicateurs.find((x) => x.code === r.code);
    if (i && i.valeur !== null && i.valeur > 0) alertes.push({ code: r.code, message: r.message(i.valeur), gravite: r.gravite, vue: r.vue, action: r.action });
  }
  // Tonnage livre non retenu : la reconciliation reste a faire. Seulement si
  // la part retenue est lisible (sinon tout parait provisoire : revue I1).
  const prov = indicateurs.find((x) => x.code === 'tonnes_provisoires');
  const part = indicateurs.find((x) => x.code === 'part_retenue');
  if (prov?.valeur && part?.valeur !== null && part?.valeur !== undefined && part.valeur < 100) {
    alertes.push({ code: 'tonnes_provisoires', gravite: 'attention', vue: 'reconciliation', action: 'Réconcilier',
      message: `${prov.valeur.toLocaleString('fr-FR')} t livrées encore provisoires (non retenues par une réconciliation)` });
  }
  return alertes.sort((a, b) => RANG[a.gravite] - RANG[b.gravite]);
};

/** Valeur affichee : nombre et unite ; null = « Sans données » (jamais 0). */
export const texteValeur = (i: IndicateurTdb | null): string | null => {
  if (!i || i.valeur === null) return null;
  const decimales = i.unite === '%' || i.unite === 'min' ? 1 : Math.abs(i.valeur) < 100 && !Number.isInteger(i.valeur) ? 2 : 0;
  const n = i.valeur.toLocaleString('fr-FR', { minimumFractionDigits: 0, maximumFractionDigits: decimales });
  return i.unite ? `${n} ${i.unite}` : n;
};

/** Heure de calcul la plus recente d'une serie (mention de fraicheur du tableau). */
export const heureCalcul = (indicateurs: IndicateurTdb[]): string | null =>
  indicateurs.reduce<string | null>((m, i) => (i.calcule_le && (!m || i.calcule_le > m) ? i.calcule_le : m), null);

// ---------------------------------------------------------------------------
// Pagination serveur des voyages de la periode

export const TAILLE_PAGE_VOYAGES = 10;

/** Bornes de la page (1..n) pour range() : [debut, fin] inclusifs. */
export const plagePage = (page: number, taille = TAILLE_PAGE_VOYAGES): [number, number] => [(page - 1) * taille, page * taille - 1];
