// Lot S1 (D-260 proposee) : tableaux avant et apres de
// docs/simplification/02_NAVIGATION_ACCUEIL.md, generes depuis les mesures
// (aucun chiffre recopie a la main). Avant : reference de l'audit
// (donnees/*.json, commit 28c5981). Apres : donnees/apres-s1/*.json
// (e2e/mesure-parcours.spec.ts avec MESURE_DOSSIER=apres-s1, et
// menu-par-niveau.mjs).
//
//   node docs/simplification/donnees/scripts/comparer-s1.mjs
//
// Le texte entre les marqueurs <!-- debut:<nom> --> et <!-- fin:<nom> --> est
// remplace ; le reste du document n'est pas touche.
import { existsSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, RACINE, lireTexte } from './outils.mjs';

const lire = (nom) => {
  const p = join(DONNEES, nom);
  if (!existsSync(p)) throw new Error(`Mesure absente : ${nom}`);
  return JSON.parse(lireTexte(p));
};
const AVANT = { menu: lire('mesure-menu-par-role.json'), parcours: lire('mesure-parcours.json'), mobile: lire('mesure-ecrans-mobile.json') };
const APRES = {
  menu: lire('apres-s1/mesure-menu-par-role.json'), parcours: lire('apres-s1/mesure-parcours.json'),
  mobile: lire('apres-s1/mesure-ecrans-mobile.json'), niveaux: lire('apres-s1/menu-par-niveau.json'),
};

const virgule = (n) => (n === null || n === undefined ? '-' : String(n).replace('.', ','));
const ecart = (a, b) => (typeof a === 'number' && typeof b === 'number' ? `${b - a > 0 ? '+' : ''}${virgule(Math.round((b - a) * 10) / 10)}` : '-');
const ligne = (cellules) => `| ${cellules.join(' | ')} |`;
const tableau = (entete, lignes) => [ligne(entete), ligne(entete.map(() => '---')), ...lignes.map(ligne)].join('\n');

// 1. Menu par role.
const roles = Object.keys(AVANT.menu.par_role);
const menu = tableau(
  ['Rôle', 'Entrées visibles à l\'arrivée, avant', 'Niveau 1 après (Mon travail compris)', 'Écart', 'Niveaux 2 + 3 (repliés)', 'Écrans au total, après', 'Hauteur du menu à l\'arrivée (zones visibles), avant → après', 'Espace à l\'arrivée, avant → après'],
  roles.map((r) => {
    const a = AVANT.menu.par_role[r];
    const b = APRES.menu.par_role[r] ?? {};
    const s = APRES.niveaux.par_role[r] ?? {};
    const n1 = b.niveau_1_entrees ?? null;
    const replies = b.niveaux_replies_a_l_arrivee ?? {};
    return [
      r, a.entrees_menu_visibles, n1, ecart(a.entrees_menu_visibles, n1),
      `${replies.niveau_2 ?? 0} + ${replies.niveau_3 ?? 0}`, b.entrees_menu_tous_niveaux_deplies ?? s.entrees_tous_niveaux ?? '-',
      `${virgule(a.hauteur_du_menu_en_zones_visibles)} → ${virgule(b.hauteur_du_menu_en_zones_visibles)}`,
      `${a.mon_travail?.espace_affiche_a_l_arrivee ?? '-'} → ${b.mon_travail?.espace_affiche_a_l_arrivee ?? '-'}`,
    ];
  }),
);

// 2. Parcours.
const parId = (m) => new Map(m.parcours.parcours.map((p) => [p.id, p]));
const pa = parId(AVANT);
const pb = parId(APRES);
const ids = [...new Set([...pa.keys(), ...pb.keys()])];
const resume = (p) => (!p ? '-' : `${p.total.clics} clic(s), ${p.total.champs_texte} champ(s), ${p.total.listes} liste(s), ${p.total.changements_ecran} écran(s) : **${p.total.gestes} geste(s)**${p.execute_jusqu_au_bout ? '' : ' (arrêt : pas de chemin)'}`);
const parcours = tableau(
  ['N°', 'Rôle', 'Variante (après)', 'Avant', 'Après', 'Écart de gestes'],
  ids.map((id) => {
    const a = pa.get(id);
    const b = pb.get(id);
    return [id, (b ?? a).role, (b ?? a).variante, resume(a), resume(b),
      a?.execute_jusqu_au_bout && b?.execute_jusqu_au_bout ? ecart(a.total.gestes, b.total.gestes) : b?.execute_jusqu_au_bout ? 'chemin ouvert par S1' : '-'];
  }),
);
const blocages = ids.map((id) => pb.get(id)).filter((p) => p && !p.execute_jusqu_au_bout)
  .map((p) => `- ${p.id} : arrêt à « ${p.bloque_a?.etape} » : ${p.bloque_a?.motif}`);

// 3. Telephone.
const tiroir = (m) => m.mobile.menu_tiroir;
const ecranMonTravail = (m) => m.mobile.ecrans.find((e) => e.ecran === 'Mon travail');
const mobile = tableau(
  ['Mesure (375 x 812, compte admin)', 'Avant', 'Après'],
  [
    ['Menu en tiroir : cibles', tiroir(AVANT).interactifs, tiroir(APRES).interactifs],
    ['Menu en tiroir : hauteur de la liste, en écrans', virgule(tiroir(AVANT).hauteur_de_la_liste_en_ecrans), virgule(tiroir(APRES).hauteur_de_la_liste_en_ecrans)],
    ['Mon travail : hauteur, en écrans', virgule(ecranMonTravail(AVANT)?.hauteur_en_ecrans), virgule(ecranMonTravail(APRES)?.hauteur_en_ecrans)],
    ['Mon travail : liens et boutons', ecranMonTravail(AVANT)?.interactifs, ecranMonTravail(APRES)?.interactifs],
    ['Mon travail : cibles sous 44 px', ecranMonTravail(AVANT)?.cibles_sous_44, ecranMonTravail(APRES)?.cibles_sous_44],
  ],
);

const source = `Sources : avant, \`docs/simplification/donnees/*.json\` (audit, mesuré le ${AVANT.parcours.mesure_le.slice(0, 10)}) ; après, \`docs/simplification/donnees/apres-s1/*.json\` (mesuré le ${APRES.parcours.mesure_le.slice(0, 10)}). Généré par \`comparer-s1.mjs\`.`;

const cheminDoc = join(RACINE, 'docs', 'simplification', '02_NAVIGATION_ACCUEIL.md');
let doc = lireTexte(cheminDoc);
const poser = (nom, contenu) => {
  const debut = `<!-- debut:${nom} -->`;
  const fin = `<!-- fin:${nom} -->`;
  const i = doc.indexOf(debut);
  const j = doc.indexOf(fin);
  if (i < 0 || j < i) throw new Error(`Marqueurs ${nom} absents de 02_NAVIGATION_ACCUEIL.md`);
  doc = `${doc.slice(0, i + debut.length)}\n${contenu}\n${doc.slice(j)}`;
};
poser('s1-menu', `${menu}\n\n${source}`);
poser('s1-parcours', `${parcours}\n\n${blocages.length ? `Parcours encore arrêtés après S1 :\n\n${blocages.join('\n')}\n\n` : ''}${source}`);
poser('s1-mobile', `${mobile}\n\n${source}`);
writeFileSync(cheminDoc, doc);
console.log('02_NAVIGATION_ACCUEIL.md : tableaux s1-menu, s1-parcours et s1-mobile regeneres.');
