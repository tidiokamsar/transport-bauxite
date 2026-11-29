// Audit de complexite : reporte les chiffres des fichiers JSON de
// docs/simplification/donnees dans docs/simplification/01_AUDIT_COMPLEXITE.md.
// Chaque tableau est ecrit entre deux reperes `<!-- debut:nom -->` et
// `<!-- fin:nom -->` : aucun chiffre de ces tableaux n'est recopie a la main.
//
//   node docs/simplification/donnees/scripts/generer-tableaux.mjs
import { existsSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, RACINE } from './outils.mjs';

const lire = (nom) => (existsSync(join(DONNEES, nom)) ? JSON.parse(readFileSync(join(DONNEES, nom), 'utf-8')) : null);
const tableau = (entetes, lignes) => [
  `| ${entetes.join(' | ')} |`,
  `| ${entetes.map(() => '---').join(' | ')} |`,
  ...lignes.map((l) => `| ${l.map((c) => String(c ?? '').replaceAll('|', '/').replaceAll('\n', ' ')).join(' | ')} |`),
].join('\n');
const oui = (b) => (b ? 'oui' : 'non');

const menu = lire('menu-par-role.json');
const mesureMenu = lire('mesure-menu-par-role.json');
const parcours = lire('mesure-parcours.json');
const mobile = lire('mesure-ecrans-mobile.json');
const formRendus = lire('mesure-formulaires.json');
const formStatique = lire('formulaires-statique.json');
const vocabulaire = lire('vocabulaire.json');
const gabarits = lire('gabarits-fiches.json');
const structure = lire('structure-ecrans.json');
const matrice = lire('matrice-roles.json');

const blocs = {};

if (menu) {
  blocs['menu-sections'] = tableau(['Section', 'Entrées', 'Écrans (droit de lecture exigé)'],
    menu.menu.par_section.map((s) => [s.section, s.entrees, s.detail.map((e) => `${e.libelle} (${e.droit === 'connecte' ? 'tout compte' : e.droit.join(' ou ')})`).join(' ; ')]))
    + `\n\nTotal : ${menu.menu.sections} sections, ${menu.menu.entrees_au_menu} entrées au menu, ${menu.menu.routes_declarees} adresses déclarées dont ${menu.menu.routes_hors_menu} hors menu (${Object.entries(menu.menu.routes_hors_menu_par_motif).map(([k, v]) => `${v} ${k}`).join(', ')}).`;
  blocs['menu-roles'] = tableau(
    ['Rôle', 'Entrées de menu (compte statique)', 'Entrées de menu (mesure exécutée)', 'Sections', 'Modules lus / écrits', 'Mon travail : espaces', 'Mon travail : tuiles (tous espaces)', 'Mon travail : actions rapides'],
    menu.roles.map((r) => {
      const s = menu.par_role[r];
      const m = mesureMenu?.par_role?.[r];
      return [r, s.entrees_menu_visibles, m ? m.entrees_menu_visibles : 'non exécuté', m ? `${s.sections_visibles} (mesuré : ${m.sections_visibles})` : s.sections_visibles,
        `${s.modules_lus} / ${s.modules_ecrits}`, m ? `${s.mon_travail.espaces} (mesuré : ${m.mon_travail.espaces_proposes})` : s.mon_travail.espaces, s.mon_travail.tuiles_total,
        m ? `${s.mon_travail.actions_rapides} (mesuré : ${m.mon_travail.actions_rapides})` : s.mon_travail.actions_rapides];
    }));
  blocs['menu-roles-detail'] = menu.roles.map((r) => {
    const s = menu.par_role[r];
    return `- **${r}** : ${s.detail_menu.map((x) => `${x.section} ${x.entrees.length}`).join(', ')}. Espaces de Mon travail : ${s.mon_travail.detail_espaces.map((e) => `${e.espace} (${e.tuiles.length} tuiles)`).join(', ') || 'aucun'}.`;
  }).join('\n');
  blocs['menu-doublons'] = tableau(['Mot repris', 'Entrées', 'Sections', 'Où'],
    menu.doublons.mots_repetes.filter((m) => m.occurrences >= 2).slice(0, 20).map((m) => [m.mot, m.occurrences, m.sections, m.entrees.join(' ; ')]));
}

if (matrice) {
  const lettre = (d) => (!d ? '-' : `${d.can_view ? 'L' : ''}${d.can_create || d.can_edit ? 'E' : ''}${d.can_approve ? 'A' : ''}` || '-');
  blocs['matrice-roles'] = tableau(['Rôle', ...matrice.modules], matrice.roles.map((r) => {
    const d = new Map(matrice.droits.filter((x) => x.role === r).map((x) => [x.module, x]));
    return [r, ...matrice.modules.map((m) => lettre(d.get(m)))];
  })) + `\n\nL : lecture, E : écriture (création ou modification), A : approbation, - : aucun droit. Source : ${matrice.source}.`;
}

if (parcours) {
  blocs.parcours = tableau(
    ['N°', 'Variante', 'Rôle', 'Écran', 'Exécuté jusqu\'au bout', 'Clics', 'Champs saisis', 'Listes', 'Fichiers', 'Touches', 'Changements d\'écran', 'Gestes'],
    parcours.parcours.map((p) => [p.id, p.variante, p.role, p.ecran, p.execute_jusqu_au_bout ? 'oui' : 'non, voir ci-dessous',
      p.total.clics, p.total.champs_texte, p.total.listes, p.total.fichiers, p.total.touches, p.total.changements_ecran, p.total.gestes]));
  blocs['parcours-detail'] = parcours.parcours.map((p) => [
    `**${p.id}. ${p.scenario}** (${p.variante} ; rôle ${p.role} ; ${p.ecran})`,
    '',
    tableau(['Étape', 'Exécutée', 'Clics', 'Champs', 'Listes', 'Fichiers', 'Changements d\'écran', 'Adresse atteinte'],
      p.etapes.map((e) => [`${e.rang}. ${e.etape}`, oui(e.execute), e.clics, e.champs_texte, e.listes, e.fichiers, e.changements_ecran, e.adresse])),
    '',
    p.bloque_a ? `Arrêt à l'étape « ${p.bloque_a.etape} » : ${p.bloque_a.motif}` : 'Parcours exécuté jusqu\'au bout.',
    ...(p.non_execute.length ? ['', 'Reste du parcours réel, non exécuté (compte dans le code) :', ...p.non_execute.map((x) => `- ${x}`)] : []),
  ].join('\n')).join('\n\n');
}

if (mobile) {
  blocs['ecrans-mobile'] = tableau(
    ['Écran', 'Hauteur (écrans)', 'Liens, boutons et champs', 'Cibles sous 44 px', 'dont sous 24 px', 'Zones à défilement horizontal', 'Plus grand défilement', 'Éléments coupés à droite', 'Onglets', 'Colonnes (max)'],
    mobile.ecrans.map((e) => [e.affiche ? e.ecran : `${e.ecran} (non affiché)`, e.hauteur_en_ecrans, e.interactifs, e.cibles_sous_44, e.cibles_sous_24,
      e.zones_a_defilement_horizontal, `x ${e.plus_grand_defilement}`, e.elements_coupes_a_droite, e.onglets, e.colonnes_max]));
  const tot = mobile.ecrans.reduce((a, e) => ({ i: a.i + e.interactifs, p: a.p + e.cibles_sous_44, q: a.q + e.cibles_sous_24 }), { i: 0, p: 0, q: 0 });
  blocs['ecrans-mobile'] += `\n\nSur ces ${mobile.ecrans.length} écrans : ${tot.i} liens, boutons et champs, dont ${tot.p} sous 44 px (${Math.round((tot.p / Math.max(1, tot.i)) * 100)} %) et ${tot.q} sous 24 px ; ${mobile.ecrans.filter((e) => e.deborde_la_page).length} écran(s) où la page entière défile horizontalement ; ${mobile.ecrans.filter((e) => e.zones_a_defilement_horizontal > 0).length} écran(s) avec au moins une zone à défilement horizontal ; ${mobile.ecrans.filter((e) => e.elements_coupes_a_droite > 0).length} écran(s) avec du contenu coupé à droite. Barre du haut : ${mobile.barre_du_haut.interactifs} cibles dont ${mobile.barre_du_haut.cibles_sous_44} sous 44 px. Menu en tiroir : ${mobile.menu_tiroir.interactifs} cibles dont ${mobile.menu_tiroir.cibles_sous_44} sous 44 px, liste haute de ${mobile.menu_tiroir.hauteur_de_la_liste_en_ecrans} écrans.`;
}

if (formRendus) {
  const rendus = formRendus.formulaires.filter((f) => f.rendu);
  blocs['formulaires-rendus'] = tableau(
    ['Formulaire (adresse)', 'Champs à l\'ouverture', 'Obligatoires', 'Préremplis', 'Listes', 'Cases', 'Hauteur (écrans de 812 px)', 'Cibles sous 44 px', 'Défilement horizontal'],
    rendus.map((f) => [`${f.formulaire}${f.gabarit ? ` (${f.gabarit})` : ''} \`${f.adresse.split('?')[0]}\``, f.champs, f.obligatoires, f.preremplis, f.listes, f.cases, f.hauteur_en_ecrans,
      `${f.cibles_sous_44} / ${f.interactifs}`, f.zones_a_defilement_horizontal ? `oui, x ${f.plus_grand_defilement}` : 'non']));
  const non = formRendus.formulaires.filter((f) => !f.rendu);
  blocs['formulaires-non-rendus'] = non.length
    ? tableau(['Adresse ouverte', 'Ce que l\'écran affiche', 'Motif'], non.map((f) => [`${f.formulaire} \`${f.adresse.split('?')[0]}\``, f.titre || '', `${f.motif}${f.texte_affiche ? ` : « ${f.texte_affiche.slice(0, 160)} »` : ''}`]))
    : 'Tous les formulaires de la liste ont été rendus.';
  blocs['formulaires-libelles'] = rendus.map((f) => `- **${f.formulaire}** : ${f.libelles.slice(0, 40).join(' ; ')}${f.libelles.length > 40 ? ` ; ... (${f.libelles.length} champs)` : ''}`).join('\n');
}

if (formStatique) {
  blocs['formulaires-statique'] = tableau(['Composant', 'Fichier:ligne', 'Champs', 'Obligatoires', 'Conditionnels', 'Libellés citant une donnée déjà connue'],
    formStatique.formulaires.slice(0, 30).map((c) => [c.composant, `${c.fichier}:${c.ligne}`, c.champs_total, c.obligatoires, c.conditionnels,
      `${c.deja_connus} (${[...new Set(c.champs.flatMap((x) => x.deja_connu))].join(', ') || 'aucun'})`]))
    + `\n\nEnsemble du code : ${formStatique.totaux.composants_formulaires} composants de formulaire, ${formStatique.totaux.champs} champs dont ${formStatique.totaux.obligatoires} obligatoires ; ${formStatique.totaux.formulaires_de_plus_de_10_champs} formulaires de plus de 10 champs.`;
}

if (vocabulaire) {
  blocs.vocabulaire = tableau(['Terme affiché', 'Chaînes affichées qui le contiennent', 'Fichiers', 'Entrées de menu', 'Proposition en mots du métier'],
    vocabulaire.termes.map((t) => [t.terme, t.occurrences, t.fichiers, t.dans_le_menu.join(' ; ') || '-', t.proposition]));
  blocs['vocabulaire-marques'] = tableau(['Marque technique affichée', 'Chaînes', 'Fichiers', 'Exemple'],
    vocabulaire.marques_techniques.map((f) => [f.famille, f.occurrences, f.fichiers, f.exemples[0] ?? '-']))
    + `\n\n${vocabulaire.chaines_affichees} chaînes affichées relevées dans ${vocabulaire.fichiers_lus} fichiers.`;
}

if (gabarits) {
  blocs.gabarits = tableau(['Fiche', 'Nom', 'Colonnes à saisir par ligne', 'Champs de relevé', 'Lignes prévues sur la feuille', 'Libellés des colonnes'],
    gabarits.resume.map((g) => [`${g.code} v${g.version}`, g.nom, g.colonnes_par_ligne || 'formulaire', g.champs_releves, g.lignes_libres.join(', ') || '-', g.libelles_colonnes.join(', ')]))
    + `\n\nSource : ${gabarits.source}.`;
}

if (structure) {
  blocs.structure = tableau(['Écran', 'Onglets (minimum)'], structure.onglets.slice(0, 8).map((o) => [`${o.fichier}:${o.detail[0].ligne}`, o.onglets_max]))
    + '\n\n' + tableau(['Table d\'états', 'États', 'Fichier:ligne'], structure.tables_d_etats.slice(0, 10).map((e) => [e.constante, e.nombre, `${e.fichier}:${e.ligne}`]));
}

const cible = join(RACINE, 'docs', 'simplification', '01_AUDIT_COMPLEXITE.md');
if (!existsSync(cible)) {
  console.log(Object.keys(blocs).join(', '));
  console.error('01_AUDIT_COMPLEXITE.md absent : rien a completer');
  process.exit(1);
}
let texte = readFileSync(cible, 'utf-8');
const remplis = [];
const absents = [];
for (const [nom, contenu] of Object.entries(blocs)) {
  const debut = `<!-- debut:${nom} -->`;
  const fin = `<!-- fin:${nom} -->`;
  const i = texte.indexOf(debut);
  const j = texte.indexOf(fin);
  if (i < 0 || j < 0 || j < i) { absents.push(nom); continue; }
  texte = `${texte.slice(0, i + debut.length)}\n${contenu}\n${texte.slice(j)}`;
  remplis.push(nom);
}
writeFileSync(cible, texte);
console.log(`Tableaux ecrits : ${remplis.join(', ')}`);
if (absents.length) console.log(`Reperes absents du document (tableaux non ecrits) : ${absents.join(', ')}`);
