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
/** Nombre a la francaise (virgule decimale). */
const fr = (n) => (n === null || n === undefined ? '?' : String(n).replace('.', ','));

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
    ['Écran', 'Lignes de données affichées', 'Hauteur (écrans)', 'Liens, boutons et champs', 'Cibles sous 44 px', 'dont sous 24 px', 'Zones à défilement horizontal', 'Plus grand défilement', 'Éléments coupés à droite', 'Onglets', 'Colonnes (max)'],
    mobile.ecrans.map((e) => [`${e.affiche ? e.ecran : `${e.ecran} (non affiché)`}${e.mots < 80 ? ' (état vide sur le jeu de test)' : ''}`, e.lignes_de_donnees ?? '?', fr(e.hauteur_en_ecrans), e.interactifs, e.cibles_sous_44, e.cibles_sous_24,
      e.zones_a_defilement_horizontal, e.zones_a_defilement_horizontal ? `x ${fr(e.plus_grand_defilement)}` : '-', e.elements_coupes_a_droite, e.onglets, e.colonnes_max]));
  const tot = mobile.ecrans.reduce((a, e) => ({ i: a.i + e.interactifs, p: a.p + e.cibles_sous_44, q: a.q + e.cibles_sous_24 }), { i: 0, p: 0, q: 0 });
  blocs['ecrans-mobile'] += `\n\nSur ces ${mobile.ecrans.length} écrans : ${tot.i} liens, boutons et champs, dont ${tot.p} sous 44 px (${Math.round((tot.p / Math.max(1, tot.i)) * 100)} %) et ${tot.q} sous 24 px ; ${mobile.ecrans.filter((e) => e.deborde_la_page).length} écran(s) où la page entière défile horizontalement ; ${mobile.ecrans.filter((e) => e.zones_a_defilement_horizontal > 0).length} écran(s) avec au moins une zone à défilement horizontal ; ${mobile.ecrans.filter((e) => e.elements_coupes_a_droite > 0).length} écran(s) avec du contenu coupé à droite. Barre du haut : ${mobile.barre_du_haut.interactifs} cibles dont ${mobile.barre_du_haut.cibles_sous_44} sous 44 px. Menu en tiroir : ${mobile.menu_tiroir.interactifs} cibles dont ${mobile.menu_tiroir.cibles_sous_44} sous 44 px, liste haute de ${fr(mobile.menu_tiroir.hauteur_de_la_liste_en_ecrans)} écrans.`;
}

if (formRendus) {
  const rendus = formRendus.formulaires.filter((f) => f.rendu);
  blocs['formulaires-rendus'] = tableau(
    ['Formulaire (adresse)', 'Champs à l\'ouverture', 'Marqués obligatoires', 'Préremplis', 'Listes', 'Cases', 'Lignes de grille affichées', 'Hauteur (écrans de 812 px)', 'Cibles sous 44 px / cibles', 'Défilement horizontal'],
    rendus.map((f) => [`${f.formulaire}${f.gabarit ? ` (${f.gabarit})` : ''} \`${f.adresse.split('?')[0]}\``, f.champs, f.obligatoires, f.preremplis, f.listes, f.cases, f.lignes_de_grille || '-', fr(f.hauteur_en_ecrans),
      `${f.cibles_sous_44} / ${f.interactifs}`, f.zones_a_defilement_horizontal ? `oui, x ${fr(f.plus_grand_defilement)}` : 'non']));
  const tf = rendus.reduce((a, f) => ({ c: a.c + f.champs, o: a.o + f.obligatoires, p: a.p + f.preremplis, k: a.k + f.cibles_sous_44, i: a.i + f.interactifs }), { c: 0, o: 0, p: 0, k: 0, i: 0 });
  blocs['formulaires-rendus'] += `\n\nSur ces ${rendus.length} formulaires rendus : ${tf.c} champs à l'ouverture, ${tf.o} marqués obligatoires, ${tf.p} préremplis (${Math.round((tf.p / Math.max(1, tf.c)) * 100)} %) ; ${tf.k} cibles sous 44 px sur ${tf.i} (${Math.round((tf.k / Math.max(1, tf.i)) * 100)} %).`;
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
  // Calcule depuis les gabarits bruts : colonnes de grille (hors rang), champs de releve, champs de formulaire.
  const lignes = gabarits.gabarits.map((g) => {
    const sections = Array.isArray(g.sections) ? g.sections : [];
    const grilles = sections.filter((s) => s.type === 'grille');
    const colonnes = grilles.flatMap((s) => (s.colonnes ?? []).filter((c) => c.type !== 'rang'));
    const releves = sections.filter((s) => s.type === 'releves').flatMap((s) => s.champs ?? []);
    const formulaire = sections.filter((s) => s.type === 'formulaire').flatMap((s) => s.champs ?? []);
    const obligatoires = [...colonnes, ...releves, ...formulaire].filter((c) => c.obligatoire).length;
    const parFeuille = colonnes.length * grilles.reduce((n, s) => n + (s.lignes_libres ?? 0), 0) + releves.length + formulaire.length;
    return [`${g.code} v${g.version}`, g.nom, colonnes.length || '-', grilles.map((s) => s.lignes_libres ?? '?').join(', ') || '-', releves.length || '-', formulaire.length || '-', obligatoires, parFeuille,
      (colonnes.length ? colonnes : formulaire).map((c) => c.libelle).join(' ; ')];
  });
  blocs.gabarits = tableau(['Fiche', 'Nom', 'Colonnes à saisir par ligne', 'Lignes de la feuille', 'Champs de relevé', 'Champs de formulaire', 'Marqués obligatoires dans le gabarit', 'Cases à recopier pour une feuille pleine', 'Libellés'], lignes)
    + `\n\n${gabarits.gabarits.length} gabarits. Source : ${gabarits.source}.`;
}

if (structure) {
  blocs.structure = tableau(['Écran', 'Onglets (minimum)'], structure.onglets.slice(0, 8).map((o) => [`${o.fichier}:${o.detail[0].ligne}`, o.onglets_max]))
    + '\n\n' + tableau(['Table d\'états', 'États', 'Fichier:ligne'], structure.tables_d_etats.slice(0, 10).map((e) => [e.constante, e.nombre, `${e.fichier}:${e.ligne}`]));
}

// Situation de reference (section 12 du mandat) : une ligne par indicateur, avec sa nature de preuve.
{
  const MESURE = 'mesuré (exécuté)';
  const STATIQUE = 'compté dans le code';
  const lignes = [];
  if (mesureMenu) {
    lignes.push(['Entrées de menu visibles, par rôle', Object.entries(mesureMenu.par_role).map(([r, v]) => `${r} ${v.entrees_menu_visibles}`).join(' ; '), `${MESURE}, égal au compte statique`, 'mesure-menu-par-role.json']);
    lignes.push(['Hauteur de la liste du menu, en zones visibles (1440 x 900, sections dépliées à l\'arrivée)', Object.entries(mesureMenu.par_role).map(([r, v]) => `${r} x ${fr(v.hauteur_du_menu_en_zones_visibles)}`).join(' ; '), MESURE, 'mesure-menu-par-role.json']);
    lignes.push(['Espace de Mon travail affiché à l\'arrivée, par rôle', Object.entries(mesureMenu.par_role).map(([r, v]) => `${r} : ${(v.mon_travail.espace_affiche_a_l_arrivee ?? 'aucun').replace('Espace ', '')} (${v.mon_travail.tuiles_de_l_espace_affiche} tuile(s))`).join(' ; '), MESURE, 'mesure-menu-par-role.json']);
  }
  if (menu) lignes.push(['Sections et entrées du menu ; adresses déclarées', `${menu.menu.sections} sections, ${menu.menu.entrees_au_menu} entrées ; ${menu.menu.routes_declarees} adresses`, STATIQUE, 'menu-par-role.json']);
  if (mobile) lignes.push(['Menu en tiroir sur téléphone (compte admin)', `${mobile.menu_tiroir.interactifs} cibles, liste haute de ${fr(mobile.menu_tiroir.hauteur_de_la_liste_en_ecrans)} écrans`, MESURE, 'mesure-ecrans-mobile.json']);
  if (parcours) {
    for (const p of parcours.parcours) {
      const t = p.total;
      const valeur = `${t.clics} clic(s), ${t.champs_texte} champ(s) saisi(s), ${t.listes} liste(s), ${t.fichiers} fichier(s), ${t.touches} touche(s), ${t.changements_ecran} changement(s) d'écran : ${t.gestes} geste(s)`;
      lignes.push([`Parcours ${p.id} : ${p.scenario.replace(/^\d\. /, '').split(' : ')[0]} (${p.variante}, ${p.ecran})`,
        p.execute_jusqu_au_bout ? valeur : `arrêt après ${valeur}. ${p.bloque_a.motif}`, MESURE, 'mesure-parcours.json']);
    }
  }
  if (formRendus) {
    const rendus = formRendus.formulaires.filter((f) => f.rendu);
    const cles = ['Nouveau voyage', 'Affectation modifiée (Dispatch)', 'Étape du voyage (arrivée au chargement)', 'Livraison de carburant CBG', 'Déclarer un problème', 'Coût', 'Facture Neemba'];
    lignes.push(['Champs à l\'ouverture (dont marqués obligatoires, dont préremplis), formulaires clés',
      rendus.filter((f) => cles.includes(f.formulaire)).map((f) => `${f.formulaire} ${f.champs} (${f.obligatoires}, ${f.preremplis})`).join(' ; '), MESURE, 'mesure-formulaires.json']);
    const tf = rendus.reduce((a, f) => ({ c: a.c + f.champs, p: a.p + f.preremplis }), { c: 0, p: 0 });
    lignes.push([`Champs préremplis à l'ouverture, ${rendus.length} formulaires rendus`, `${tf.p} sur ${tf.c} (${Math.round((tf.p / Math.max(1, tf.c)) * 100)} %)`, MESURE, 'mesure-formulaires.json']);
  }
  if (gabarits) {
    const cases = (code) => {
      const g = gabarits.gabarits.find((x) => x.code === code);
      const sections = g?.sections ?? [];
      const grilles = sections.filter((s) => s.type === 'grille');
      const colonnes = grilles.flatMap((s) => (s.colonnes ?? []).filter((c) => c.type !== 'rang')).length;
      const lignesFeuille = grilles.reduce((n, s) => n + (s.lignes_libres ?? 0), 0);
      const autres = sections.filter((s) => s.type === 'releves' || s.type === 'formulaire').flatMap((s) => s.champs ?? []).length;
      return `${code} ${colonnes ? `${colonnes} x ${lignesFeuille} + ${autres} = ${colonnes * lignesFeuille + autres}` : `${autres}`}`;
    };
    lignes.push(['Cases à recopier du papier à l\'écran pour une feuille pleine (colonnes x lignes + relevés)', ['FR', 'FP', 'FC', 'FCBG', 'FKM', 'FCL', 'FIMM'].map(cases).join(' ; '), 'lu dans la base rejouée', 'gabarits-fiches.json']);
  }
  if (mobile) {
    const tot = mobile.ecrans.reduce((a, e) => ({ i: a.i + e.interactifs, p: a.p + e.cibles_sous_44, q: a.q + e.cibles_sous_24, r: a.r + (e.cibles_sous_40 ?? 0) }), { i: 0, p: 0, q: 0, r: 0 });
    lignes.push([`Cibles tactiles sous 44 px, ${mobile.ecrans.length} écrans quotidiens (375 x 812)`,
      `${tot.p} sur ${tot.i} (${Math.round((tot.p / Math.max(1, tot.i)) * 100)} %), dont ${tot.r} sous 40 px et ${tot.q} sous 24 px`, MESURE, 'mesure-ecrans-mobile.json']);
    lignes.push(['Écrans avec une zone à défilement horizontal ; hauteur maximale d\'un écran',
      `${mobile.ecrans.filter((e) => e.zones_a_defilement_horizontal > 0).length} sur ${mobile.ecrans.length} ; ${fr(Math.max(...mobile.ecrans.map((e) => e.hauteur_en_ecrans)))} écrans (${mobile.ecrans.reduce((a, e) => (e.hauteur_en_ecrans > a.hauteur_en_ecrans ? e : a)).ecran})`, MESURE, 'mesure-ecrans-mobile.json']);
    const reperes = mobile.ecrans.filter((e) => e.action_principale);
    if (reperes.length) lignes.push(['Distance de l\'action principale au haut de la page (téléphone)', reperes.map((e) => `${e.ecran} : ${e.action_principale} à ${fr(e.action_principale_a_n_ecrans_du_haut)} écran(s)`).join(' ; '), MESURE, 'mesure-ecrans-mobile.json']);
  }
  if (structure) {
    const etat = (nom) => structure.tables_d_etats.find((e) => e.constante === nom)?.nombre;
    lignes.push(['États d\'un voyage ; états d\'une fiche ; onglets de la fiche voyage', `${etat('ETATS')} ; ${etat('ETATS_FICHE')} ; ${structure.onglets[0]?.onglets_max}`, STATIQUE, 'structure-ecrans.json']);
  }
  if (vocabulaire) {
    const fam = (debut) => vocabulaire.marques_techniques.find((f) => f.famille.startsWith(debut))?.occurrences;
    lignes.push(['Chaînes affichées citant un nom de table, de vue ou de fonction ; un renvoi à une décision interne ; un code de fiche',
      `${fam('nom de table')} ; ${fam('renvoi')} ; ${fam('code de fiche')} (sur ${vocabulaire.chaines_affichees} chaînes)`, STATIQUE, 'vocabulaire.json']);
  }
  lignes.push(['Temps moyen de saisie, erreurs de saisie, opérations abandonnées, demandes d\'assistance, temps de formation, taux d\'utilisation, taux de réussite',
    'non mesuré : aucune mesure d\'usage dans l\'application, aucune observation d\'utilisateur dans cette phase', 'à instrumenter, hypothèse à valider avec le client', '-']);
  blocs.reference = tableau(['Indicateur', 'Valeur de référence', 'Nature de la preuve', 'Fichier'], lignes);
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
