// Audit de complexite, point 1 (navigation) : entrees du menu visibles par
// role, comptees dans le code (statique).
//
//   node docs/simplification/donnees/scripts/menu-par-role.mjs
//
// Sources lues (aucune recopie a la main) :
//   - src/routes/catalogue.ts : ROUTES, PILIERS, ANCIENNES_VUES, droitDeVue ;
//   - src/components/MonTravail/espaces.ts : ESPACES, espacesDisponibles,
//     tuilesVisibles (espaces par metier de Mon travail, D-230) ;
//   - src/components/MonTravail/MonTravailView.tsx : ACTIONS_RAPIDES ;
//   - docs/simplification/donnees/matrice-roles.json : matrice role x module
//     extraite d'une base ou toutes les migrations ont ete rejouees
//     (extraire-matrice-roles.sh).
// Logique reproduite : Sidebar.tsx (accessible : `id === 'dashboard' ||
// canAccessModule(resoudreVue(id))`) et AuthContext.tsx (canAccessModule :
// admin = tout ; sinon l'un des modules de la route lisible). Les droits par
// utilisateur (D-036) et les delegations (D-064) ne sont pas simules : le
// resultat est celui du role seul. Le comptage est recoupe par une mesure
// executee (e2e/mesure-parcours.spec.ts, bloc « menu par role »).
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, RACINE, chargerTs, ecrireJson, lireTexte } from './outils.mjs';

const cheminMatrice = join(DONNEES, 'matrice-roles.json');
if (!existsSync(cheminMatrice)) {
  console.error('matrice-roles.json absente : lancer d\'abord extraire-matrice-roles.sh');
  process.exit(1);
}
const matrice = JSON.parse(lireTexte(cheminMatrice));
const cat = await chargerTs('src/routes/catalogue.ts');
const esp = await chargerTs('src/components/MonTravail/espaces.ts');

// ACTIONS_RAPIDES n'est pas exporte : lecture du tableau dans la source.
const sourceMonTravail = lireTexte(join(RACINE, 'src/components/MonTravail/MonTravailView.tsx'));
const blocActions = sourceMonTravail.slice(sourceMonTravail.indexOf('const ACTIONS_RAPIDES'), sourceMonTravail.indexOf('];', sourceMonTravail.indexOf('const ACTIONS_RAPIDES')));
const ACTIONS_RAPIDES = [...blocActions.matchAll(/\{ vue: '([^']+)', module: '([^']+)', libelle: '([^']+)' \}/g)]
  .map(([, vue, module, libelle]) => ({ vue, module, libelle }));

const droitsDuRole = (role) => new Map(matrice.droits.filter((d) => d.role === role).map((d) => [d.module, d]));

const fabriqueDroits = (role) => {
  const droits = droitsDuRole(role);
  const a = (module, action) => {
    if (role === 'admin') return true;
    const d = droits.get(module);
    if (!d) return false;
    return Boolean({ view: d.can_view, create: d.can_create, edit: d.can_edit, delete: d.can_delete, approve: d.can_approve }[action]);
  };
  const peutLire = (vue) => {
    if (role === 'admin') return true;
    const droit = cat.droitDeVue(vue);
    if (!droit) return false;
    if (droit === 'connecte') return true;
    return droit.some((m) => a(m, 'view'));
  };
  return { a, peutLire };
};

const resoudreVue = (id) => cat.ANCIENNES_VUES[id]?.vue ?? id;

const menu = cat.PILIERS.map((p) => ({
  id: p.id, libelle: p.libelle,
  entrees: cat.ROUTES.filter((r) => r.pilier === p.id && !r.horsMenu).map((r) => ({ vue: r.vue, libelle: r.libelle, chemin: r.chemin, droit: r.droit })),
}));

const parRole = {};
for (const role of matrice.roles) {
  const d = fabriqueDroits(role);
  const sections = menu.map((s) => ({
    section: s.libelle,
    entrees: s.entrees.filter((e) => e.vue === 'dashboard' || d.peutLire(resoudreVue(e.vue))).map((e) => e.libelle),
  })).filter((s) => s.entrees.length > 0);
  const espaces = esp.espacesDisponibles(d).map((e) => ({ espace: e.libelle, tuiles: esp.tuilesVisibles(e, d).map((t) => t.libelle) }));
  const actionsRapides = ACTIONS_RAPIDES.filter((x) => cat.routeDeVue(x.vue) && d.a(x.module, 'create')).map((x) => x.libelle);
  const modulesLus = matrice.modules.filter((m) => d.a(m, 'view'));
  const modulesEcrits = matrice.modules.filter((m) => d.a(m, 'create') || d.a(m, 'edit'));
  parRole[role] = {
    sections_visibles: sections.length,
    entrees_menu_visibles: sections.reduce((n, s) => n + s.entrees.length, 0),
    routes_accessibles_total: cat.ROUTES.filter((r) => r.vue !== 'introuvable' && d.peutLire(r.vue)).length,
    modules_lus: modulesLus.length,
    modules_ecrits: modulesEcrits.length,
    mon_travail: {
      espaces: espaces.length,
      tuiles_total: espaces.reduce((n, e) => n + e.tuiles.length, 0),
      actions_rapides: actionsRapides.length,
      detail_espaces: espaces,
      detail_actions_rapides: actionsRapides,
    },
    detail_menu: sections,
  };
}

// Entrees qui ouvrent le meme composant (aiguillage ECRANS de RouteurApp).
const sourceRouteur = lireTexte(join(RACINE, 'src/routes/RouteurApp.tsx'));
const corps = sourceRouteur.slice(sourceRouteur.indexOf('const ECRANS'), sourceRouteur.indexOf('const ArianeErreur'));
const composantDeVue = {};
for (const m of corps.matchAll(/^ {2}'?([a-z0-9-]+)'?: \([^)]*\) => (?:\(?\s*)?<([A-Za-z]+)/gm)) composantDeVue[m[1]] = m[2];
const parComposant = {};
for (const s of menu) for (const e of s.entrees) {
  const c = composantDeVue[e.vue];
  if (c && c !== 'OngletsVue') (parComposant[c] ??= []).push(`${s.libelle} > ${e.libelle}`);
}
const memeEcran = Object.entries(parComposant).filter(([, v]) => v.length > 1).map(([composant, entrees]) => ({ composant, entrees }));

// Mots repris par plusieurs entrees de sections differentes (fonctions voisines dispersees).
const MOTS_VIDES = new Set(['et', 'de', 'des', 'du', 'la', 'le', 'les', 'aux', 'par', 'a', 'd', 'l', 'non', 'en']);
const normaliser = (s) => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const racine = (mot) => mot.replace(/(s|x)$/, '');
const parMot = {};
for (const s of menu) for (const e of s.entrees) {
  for (const mot of new Set(normaliser(e.libelle).split(/[^a-z0-9]+/).filter((m) => m.length > 2 && !MOTS_VIDES.has(m)).map(racine))) {
    (parMot[mot] ??= []).push(`${s.libelle} > ${e.libelle}`);
  }
}
const motsRepetes = Object.entries(parMot).filter(([, v]) => v.length > 1)
  .map(([mot, entrees]) => ({ mot, occurrences: entrees.length, sections: new Set(entrees.map((x) => x.split(' > ')[0])).size, entrees }))
  .sort((x, y) => y.occurrences - x.occurrences);

const routes = cat.ROUTES.filter((r) => r.vue !== 'introuvable');
const resultat = {
  methode: 'compte dans le code (statique) : catalogue des routes + matrice role x module extraite d\'une base rejouee',
  genere_le: new Date().toISOString(),
  source_matrice: matrice.source,
  menu: {
    sections: menu.length,
    entrees_au_menu: menu.reduce((n, s) => n + s.entrees.length, 0),
    routes_declarees: routes.length,
    routes_hors_menu: routes.filter((r) => r.horsMenu).length,
    routes_hors_menu_par_motif: routes.reduce((acc, r) => { if (r.horsMenu) acc[r.horsMenu] = (acc[r.horsMenu] ?? 0) + 1; return acc; }, {}),
    par_section: menu.map((s) => ({ section: s.libelle, entrees: s.entrees.length, detail: s.entrees })),
  },
  roles: matrice.roles,
  modules: matrice.modules,
  par_role: parRole,
  doublons: { meme_ecran: memeEcran, mots_repetes: motsRepetes },
  mon_travail_definition: {
    espaces: esp.ESPACES.map((e) => ({ id: e.id, libelle: e.libelle, module: e.module, approbation: Boolean(e.approbation), tuiles: e.tuiles.length })),
    actions_rapides: ACTIONS_RAPIDES,
  },
};
console.log(`Menu : ${resultat.menu.sections} sections, ${resultat.menu.entrees_au_menu} entrees, ${resultat.menu.routes_declarees} routes declarees`);
for (const [role, r] of Object.entries(parRole)) {
  console.log(`${role.padEnd(20)} ${String(r.entrees_menu_visibles).padStart(3)} entrees / ${r.sections_visibles} sections ; Mon travail : ${r.mon_travail.espaces} espace(s), ${r.mon_travail.tuiles_total} tuile(s), ${r.mon_travail.actions_rapides} action(s) rapide(s)`);
}
console.log(`Ecrit : ${ecrireJson('menu-par-role.json', resultat)}`);
