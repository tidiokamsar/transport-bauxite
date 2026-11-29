// Lot S1 (D-258 proposee) : entrees du menu par niveau et par role, comptees
// dans le code (statique), comparees a la reference de l'audit
// (menu-par-role.json, entrees visibles avant S1).
//
//   node docs/simplification/donnees/scripts/menu-par-niveau.mjs
//
// Sources lues (aucune recopie a la main) : src/routes/catalogue.ts,
// src/routes/niveaux.ts (classement par role), src/components/MonTravail/
// espaces.ts (espace d'arrivee) et matrice-roles.json (base rejouee).
// Logique reproduite : canAccessModule (admin = tout ; sinon l'un des modules
// de la route lisible) et voitEcran (ecrans du Publisher Center masques hors
// comptes de l'editeur : le compte de mesure n'en est pas un).
import { existsSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, chargerTs, ecrireJson, lireTexte } from './outils.mjs';

const matrice = JSON.parse(lireTexte(join(DONNEES, 'matrice-roles.json')));
const avant = existsSync(join(DONNEES, 'menu-par-role.json')) ? JSON.parse(lireTexte(join(DONNEES, 'menu-par-role.json'))) : null;
const cat = await chargerTs('src/routes/catalogue.ts');
const niv = await chargerTs('src/routes/niveaux.ts');
const esp = await chargerTs('src/components/MonTravail/espaces.ts');

const fabriqueDroits = (role) => {
  const droits = new Map(matrice.droits.filter((d) => d.role === role).map((d) => [d.module, d]));
  const a = (module, action) => {
    if (role === 'admin') return true;
    const d = droits.get(module);
    return !!d && Boolean({ view: d.can_view, create: d.can_create, edit: d.can_edit, approve: d.can_approve }[action]);
  };
  const lit = (vue) => {
    if (role === 'admin') return true;
    const droit = cat.droitDeVue(vue);
    if (!droit) return false;
    if (droit === 'connecte') return true;
    return droit.some((m) => a(m, 'view'));
  };
  // Compte de mesure : pas un compte de l'editeur (est_editeur() faux).
  const voit = (vue) => lit(vue) && !niv.estEcranEditeur(vue);
  return { a, lit, voit, role };
};

const parRole = {};
for (const role of matrice.roles) {
  const d = fabriqueDroits(role);
  const m = niv.menuParNiveaux(role, (v) => v === 'dashboard' || d.voit(v));
  const n2 = m.niveau2.reduce((n, g) => n + g.vues.length, 0);
  const n3 = m.niveau3.reduce((n, g) => n + g.vues.length, 0);
  const dispo = esp.espacesDisponibles({ peutLire: d.voit, a: d.a, role });
  const arrivee = esp.choisirEspace(dispo, null, null, niv.espaceDuRole(role));
  parRole[role] = {
    niveau_1_entrees: m.niveau1.length,
    niveau_1: m.niveau1.map((v) => cat.libelleDeVue(v)),
    niveau_2_entrees: n2,
    niveau_2_groupes: m.niveau2.map((g) => `${g.libelle} (${g.vues.length})`),
    niveau_3_entrees: n3,
    niveau_3_groupes: m.niveau3.map((g) => `${g.libelle} (${g.vues.length})`),
    entrees_visibles_a_l_arrivee: m.niveau1.length,
    entrees_tous_niveaux: m.niveau1.length + n2 + n3,
    avant_s1_entrees_visibles_a_l_arrivee: avant?.par_role?.[role]?.entrees_menu_visibles ?? null,
    ecrans_tous_les_modules: niv.ecransDuCatalogue(d.voit).length,
    espace_a_l_arrivee: arrivee ? `${arrivee.libelle} (${esp.tuilesVisibles(arrivee, { peutLire: d.voit, a: d.a, role }).length} tuiles)` : null,
    espaces_proposes: dispo.map((e) => e.libelle),
  };
}

mkdirSync(join(DONNEES, 'apres-s1'), { recursive: true });
const resultat = {
  methode: 'compte dans le code (statique) : catalogue des routes, classement par niveau (niveaux.ts) et matrice role x module de la base rejouee ; ecrans editeur masques (compte non editeur)',
  genere_le: new Date().toISOString(),
  source_matrice: matrice.source,
  par_role: parRole,
};
for (const [role, r] of Object.entries(parRole)) {
  console.log(`${role.padEnd(20)} niveau 1 : ${String(r.niveau_1_entrees).padStart(2)} (avant : ${r.avant_s1_entrees_visibles_a_l_arrivee ?? '?'}) ; niveaux 2 et 3 : ${r.niveau_2_entrees} + ${r.niveau_3_entrees} ; arrivee : ${r.espace_a_l_arrivee}`);
}
console.log(`Ecrit : ${ecrireJson('apres-s1/menu-par-niveau.json', resultat)}`);
