// Lot S3 (D-262 proposee) : tableaux avant et apres de
// docs/simplification/04_OPERATIONS_RAPIDES.md, generes depuis les mesures
// (aucun chiffre recopie a la main). Avant : reference de l'audit
// (donnees/*.json) et etat apres S1 (donnees/apres-s1/*.json). Apres :
// donnees/apres-s3/*.json (e2e/mesure-parcours.spec.ts avec
// MESURE_DOSSIER=apres-s3, blocs A, B, C et D).
//
//   node docs/simplification/donnees/scripts/comparer-s3.mjs
//
// Le texte entre les marqueurs <!-- debut:<nom> --> et <!-- fin:<nom> --> est
// remplace ; le reste du document n'est pas touche.
import { existsSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { DONNEES, RACINE, lireTexte } from './outils.mjs';

const lire = (nom, facultatif = false) => {
  const p = join(DONNEES, nom);
  if (!existsSync(p)) {
    if (facultatif) return null;
    throw new Error(`Mesure absente : ${nom}`);
  }
  return JSON.parse(lireTexte(p));
};
const AUDIT = { parcours: lire('mesure-parcours.json'), mobile: lire('mesure-ecrans-mobile.json'), formulaires: lire('mesure-formulaires.json') };
const S1 = { parcours: lire('apres-s1/mesure-parcours.json'), mobile: lire('apres-s1/mesure-ecrans-mobile.json') };
const S3 = {
  parcours: lire('apres-s3/mesure-parcours.json'), mobile: lire('apres-s3/mesure-ecrans-mobile.json'),
  formulaires: lire('apres-s3/mesure-formulaires.json'), menu: lire('apres-s3/mesure-menu-par-role.json', true),
};

const virgule = (n) => (n === null || n === undefined ? '-' : String(n).replace('.', ','));
const signe = (d) => (d > 0 ? `+${virgule(d)}` : virgule(d));
const ecart = (a, b) => (typeof a === 'number' && typeof b === 'number' ? signe(Math.round((b - a) * 10) / 10) : '-');
const ligne = (cellules) => `| ${cellules.join(' | ')} |`;
const tableau = (entete, lignes) => [ligne(entete), ligne(entete.map(() => '---')), ...lignes.map(ligne)].join('\n');
const pourcent = (a, b) => (b ? `${Math.round((a / b) * 100)} %` : '-');

// 1. Parcours : chaque parcours de la mesure apres S3, face a l'audit et a S1.
const parId = (m) => new Map(m.parcours.map((p) => [p.id, p]));
const pAudit = parId(AUDIT.parcours);
const pS1 = parId(S1.parcours);
const pS3 = parId(S3.parcours);
const resume = (p) => (!p ? '-' : `${p.total.clics} clic(s), ${p.total.champs_texte} champ(s), ${p.total.listes} liste(s), ${p.total.fichiers} fichier(s), ${p.total.changements_ecran} écran(s) : **${p.total.gestes} geste(s)**${p.execute_jusqu_au_bout ? '' : ' (arrêt)'}`);
const parcours = tableau(
  ['N°', 'Rôle', 'Variante', 'Audit', 'Après S1', 'Après S3'],
  [...pS3.keys()].map((id) => {
    const p = pS3.get(id);
    return [id, p.role, p.variante, resume(pAudit.get(id)), resume(pS1.get(id)), resume(p)];
  }),
);
const arrets = [...pS3.values()].filter((p) => !p.execute_jusqu_au_bout)
  .map((p) => `- ${p.id} : arrêt à « ${p.bloque_a?.etape} » : ${p.bloque_a?.motif}`);

// Comparaisons d'operations : meme besoin, ancien chemin et saisie rapide.
const gestes = (p) => (p ? p.total.gestes : null);
const ecrans = (p) => (p ? p.total.changements_ecran : null);
const COMPARAISONS = [
  { besoin: 'Déclarer un chargement avec observation et justificatif (téléphone)', avant: [['2a', pAudit], ['2b', pAudit]], apres: '2c' },
  { besoin: 'Signaler une panne avec une photo (téléphone, formulaire ouvert)', avant: [['Pa', pS3]], apres: 'Pb' },
  { besoin: 'Relevé kilométrique au départ chargé (téléphone)', avant: [['Ka', pS3]], apres: 'Kb' },
];
const operations = tableau(
  ['Besoin', 'Chemin d\'avant (mesuré)', 'Gestes avant', 'Écrans avant', 'Saisie rapide', 'Gestes après', 'Écrans après', 'Écart de gestes'],
  COMPARAISONS.map((c) => {
    const [idAvant, source] = c.avant.find(([id, s]) => s.get(id)) ?? c.avant[0];
    const a = source.get(idAvant);
    const b = pS3.get(c.apres);
    return [c.besoin, a ? `${idAvant} (${a.variante})` : `${idAvant} : non mesuré`, gestes(a) ?? '-', ecrans(a) ?? '-',
      b ? `${c.apres}${b.execute_jusqu_au_bout ? '' : ' (arrêt)'}` : `${c.apres} : non mesuré`, gestes(b) ?? '-', ecrans(b) ?? '-', ecart(gestes(a), gestes(b))];
  }),
);

// 2. Formulaires : champs a l'ouverture, preremplis, restant a saisir.
const fAudit = new Map(AUDIT.formulaires.formulaires.map((f) => [f.formulaire, f]));
const fS3 = new Map(S3.formulaires.formulaires.map((f) => [f.formulaire, f]));
const SITE = lire('apres-s3/mesure-formulaires-site-choisi.json', true);
const fSite = new Map((SITE?.formulaires ?? []).map((f) => [f.formulaire, f]));
const aSaisir = (f) => (f && f.rendu ? f.champs - f.preremplis : null);
const nomsFormulaires = [...new Set([...fAudit.keys(), ...fS3.keys()])];
const formulaires = tableau(
  ['Formulaire', 'Champs à l\'ouverture, avant → après (repliés)', 'Préremplis, avant → après', 'Restant à saisir, avant → après', 'Écart', 'Restant à saisir, site choisi en haut', 'Cibles sous 44 px, avant → après'],
  nomsFormulaires.map((n) => {
    const a = fAudit.get(n);
    const b = fS3.get(n);
    const val = (f, k) => (f && f.rendu ? f[k] : '-');
    const replies = b && b.rendu && b.champs_replies ? ` (+ ${b.champs_replies})` : '';
    return [n, `${val(a, 'champs')} → ${val(b, 'champs')}${replies}`, `${val(a, 'preremplis')} → ${val(b, 'preremplis')}`,
      `${aSaisir(a) ?? '-'} → ${aSaisir(b) ?? '-'}`, ecart(aSaisir(a), aSaisir(b)), SITE ? (aSaisir(fSite.get(n)) ?? '-') : 'non mesuré',
      `${a && a.rendu ? `${a.cibles_sous_44} / ${a.interactifs}` : '-'} → ${b && b.rendu ? `${b.cibles_sous_44} / ${b.interactifs}` : '-'}`];
  }),
);
const somme = (m, noms, cle) => noms.reduce((s, n) => s + (m.get(n)?.rendu ? (m.get(n)[cle] ?? 0) : 0), 0);
const communs = nomsFormulaires.filter((n) => fAudit.get(n)?.rendu && fS3.get(n)?.rendu);
const syntheseFormulaires = [
  `Sur les ${communs.length} formulaires rendus avant et après : ${somme(fAudit, communs, 'champs')} → ${somme(fS3, communs, 'champs')} champs à l'ouverture, `
  + `${somme(fAudit, communs, 'preremplis')} → ${somme(fS3, communs, 'preremplis')} préremplis, `
  + `${somme(fAudit, communs, 'champs') - somme(fAudit, communs, 'preremplis')} → ${somme(fS3, communs, 'champs') - somme(fS3, communs, 'preremplis')} restant à saisir ; `
  + `cibles sous 44 px ${somme(fAudit, communs, 'cibles_sous_44')} / ${somme(fAudit, communs, 'interactifs')} → ${somme(fS3, communs, 'cibles_sous_44')} / ${somme(fS3, communs, 'interactifs')} ; `
  + `${somme(fS3, communs, 'champs_replies')} champs facultatifs repliés sous « Plus d'options »`
  + (SITE ? ` ; avec un site choisi en haut de l'écran : ${somme(fSite, communs, 'champs') - somme(fSite, communs, 'preremplis')} restant à saisir.` : '.'),
].join('\n');

// 3. Telephone : ecrans quotidiens (375 x 812, compte admin).
const eAudit = new Map(AUDIT.mobile.ecrans.map((e) => [e.ecran, e]));
const eS1 = new Map(S1.mobile.ecrans.map((e) => [e.ecran, e]));
const eS3 = new Map(S3.mobile.ecrans.map((e) => [e.ecran, e]));
const cible = (e) => (e && e.affiche !== false ? `${e.cibles_sous_44} / ${e.interactifs}` : '-');
const ecransMobile = tableau(
  ['Écran (375 x 812)', 'Cibles sous 44 px : audit', 'après S1', 'après S3', 'Hauteur (écrans) : audit → S1 → S3'],
  [...eS3.keys()].map((n) => [n, cible(eAudit.get(n)), cible(eS1.get(n)), cible(eS3.get(n)),
    `${virgule(eAudit.get(n)?.hauteur_en_ecrans)} → ${virgule(eS1.get(n)?.hauteur_en_ecrans)} → ${virgule(eS3.get(n)?.hauteur_en_ecrans)}`]),
);
const total = (m) => [...m.values()].reduce((s, e) => ({ sous: s.sous + (e.cibles_sous_44 ?? 0), tout: s.tout + (e.interactifs ?? 0) }), { sous: 0, tout: 0 });
const [tA, t1, t3] = [total(eAudit), total(eS1), total(eS3)];
const syntheseMobile = tableau(
  ['Mesure (375 x 812, compte admin)', 'Audit', 'Après S1', 'Après S3'],
  [
    ['Cibles sous 44 px, écrans quotidiens', `${tA.sous} / ${tA.tout} (${pourcent(tA.sous, tA.tout)})`, `${t1.sous} / ${t1.tout} (${pourcent(t1.sous, t1.tout)})`, `${t3.sous} / ${t3.tout} (${pourcent(t3.sous, t3.tout)})`],
    ['Mon travail : hauteur (écrans)', virgule(eAudit.get('Mon travail')?.hauteur_en_ecrans), virgule(eS1.get('Mon travail')?.hauteur_en_ecrans), virgule(eS3.get('Mon travail')?.hauteur_en_ecrans)],
    ['Mon travail : cibles sous 44 px', cible(eAudit.get('Mon travail')), cible(eS1.get('Mon travail')), cible(eS3.get('Mon travail'))],
    ['Menu en tiroir : cibles sous 44 px', `${AUDIT.mobile.menu_tiroir?.cibles_sous_44 ?? '-'} / ${AUDIT.mobile.menu_tiroir?.interactifs ?? '-'}`,
      `${S1.mobile.menu_tiroir?.cibles_sous_44 ?? '-'} / ${S1.mobile.menu_tiroir?.interactifs ?? '-'}`, `${S3.mobile.menu_tiroir?.cibles_sous_44 ?? '-'} / ${S3.mobile.menu_tiroir?.interactifs ?? '-'}`],
    ['Barre du haut : cibles sous 44 px', `${AUDIT.mobile.barre_du_haut?.cibles_sous_44 ?? '-'} / ${AUDIT.mobile.barre_du_haut?.interactifs ?? '-'}`,
      `${S1.mobile.barre_du_haut?.cibles_sous_44 ?? '-'} / ${S1.mobile.barre_du_haut?.interactifs ?? '-'}`, `${S3.mobile.barre_du_haut?.cibles_sous_44 ?? '-'} / ${S3.mobile.barre_du_haut?.interactifs ?? '-'}`],
  ],
);

// 4. Menu (niveau 1 par role), si le bloc A a ete mesure.
const menu = S3.menu ? tableau(
  ['Rôle', 'Entrées du niveau 1 à l\'arrivée (Mon travail compris)', 'Espace à l\'arrivée'],
  Object.entries(S3.menu.par_role).map(([r, m]) => [r, m.niveau_1_entrees ?? m.entrees_menu_visibles ?? '-', m.mon_travail?.espace_affiche_a_l_arrivee ?? '-']),
) : 'Bloc A non mesuré.';

const sources = `Sources : audit, \`docs/simplification/donnees/*.json\` ; après S1, \`donnees/apres-s1/\` ; après S3, \`donnees/apres-s3/\` (mesuré le ${S3.parcours.mesure_le.slice(0, 10)}). Généré par \`comparer-s3.mjs\`.`;
const BLOCS = {
  's3-operations': `${operations}\n\n${sources}`,
  's3-parcours': `${parcours}\n\n${arrets.length ? `Parcours arrêtés :\n${arrets.join('\n')}\n\n` : ''}${sources}`,
  's3-formulaires': `${formulaires}\n\n${syntheseFormulaires}\n\n${sources}`,
  's3-mobile': `${syntheseMobile}\n\n${ecransMobile}\n\n${sources}`,
  's3-menu': `${menu}\n\n${sources}`,
};

const doc = join(RACINE, 'docs', 'simplification', '04_OPERATIONS_RAPIDES.md');
let texte = lireTexte(doc);
for (const [nom, contenu] of Object.entries(BLOCS)) {
  const debut = `<!-- debut:${nom} -->`;
  const fin = `<!-- fin:${nom} -->`;
  const i = texte.indexOf(debut);
  const j = texte.indexOf(fin);
  if (i < 0 || j < i) throw new Error(`Marqueurs ${nom} absents de 04_OPERATIONS_RAPIDES.md`);
  texte = `${texte.slice(0, i + debut.length)}\n${contenu}\n${texte.slice(j)}`;
}
writeFileSync(doc, texte);
console.log('04_OPERATIONS_RAPIDES.md : tableaux régénérés');
