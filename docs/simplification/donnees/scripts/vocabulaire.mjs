// Audit de complexite, point 6 (vocabulaire) : termes techniques visibles
// dans l'interface, comptes dans le code (statique).
//
//   node docs/simplification/donnees/scripts/vocabulaire.mjs
//
// Texte « visible » = ce que l'ecran affiche, releve dans l'arbre syntaxique
// des fichiers src/**/*.tsx et src/**/*.ts (hors tests) :
//   - texte JSX entre balises ;
//   - chaines des attributs d'affichage (libelle, titre, label, aria-label,
//     placeholder, title, aide, description, vide, message, source...) ;
//   - chaines des proprietes d'objet du meme nom (tables de libelles, menu) ;
//   - chaines litterales placees directement entre accolades dans le JSX.
// Les noms de classes CSS, identifiants, adresses et noms de colonnes ne sont
// pas comptes. Un terme est compte une fois par chaine qui le contient.
// Limite connue : les textes construits a l'execution (libelles renvoyes par
// le serveur, gabarits de fiches) ne sont pas vus ; le comptage est donc un
// minimum.
//
// Lot S2 (vocabulaire, D-261 proposee), options ajoutees sans changer la
// methode de l'audit :
//   --sortie <fichier.json>  ecrit ailleurs que vocabulaire.json (mesure
//                            apres, sans ecraser la reference de l'audit) ;
//   --src <dossier>          lit un autre arbre src/ (extrait d'un commit) ;
//   --detail <fichier.txt>   liste chaque chaine technique, par fichier ;
//   --replient <A,B,...>     composants qui replient leur attribut source
//                            (par defaut ceux du lot S2, voir REPLIEES).
// Le resultat ajoute `mesure_s2` : pour chaque famille, les chaines visibles
// d'emblee et celles repliees dans une info-bulle (attribut `source` des
// composants qui le replient : Provenance, CarteIndicateur, Historique,
// OrigineChiffre, Verite, ValeurVerite, TonnageVerite), et une famille plus
// fine « code de fiche seul » (un code qui n'est pas entre parentheses apres
// le nom complet de la fiche).
import ts from 'typescript';
import { writeFileSync } from 'node:fs';
import { isAbsolute, join, relative } from 'node:path';
import { RACINE, chargerTs, ecrireJson, fichiers, lireTexte } from './outils.mjs';

const option = (nom) => { const i = process.argv.indexOf(nom); return i > 0 ? process.argv[i + 1] : undefined; };
const SORTIE = option('--sortie') ?? 'vocabulaire.json';
const SRC = option('--src') ? (isAbsolute(option('--src')) ? option('--src') : join(RACINE, option('--src'))) : join(RACINE, 'src');
const DETAIL = option('--detail');
// Composants qui replient leur attribut `source` (info-bulle ou attribut title).
// Avant le lot S2 (a8ac199), seuls Verite, ValeurVerite et TonnageVerite le
// repliaient (attribut title) ; Provenance, CarteIndicateur et Historique
// l'ecrivaient en clair : mesurer l'etat d'avant avec --replient Verite,ValeurVerite,TonnageVerite.
const REPLIEES = new Set(option('--replient')?.split(',') ?? ['Provenance', 'CarteIndicateur', 'Historique', 'OrigineChiffre', 'Verite', 'ValeurVerite', 'TonnageVerite']);
// Fichiers que le lot S2 ne modifie pas (mandat : Mon travail, accueil, coquille, routes).
const HORS_LOT = /^src\/(components\/(MonTravail|Dashboard|Layout)\/|routes\/)/;

const ATTRIBUTS = new Set(['libelle', 'titre', 'label', 'aria-label', 'placeholder', 'title', 'aide', 'description', 'vide', 'message',
  'sousTitre', 'libelleSoumettre', 'libelleConfirmer', 'messageSucces', 'note', 'source', 'libelleMotif', 'libelleObjet', 'legende', 'alt', 'module']);
// Proprietes d'objet : liste plus etroite (`module: 'trips'` est un code de droit, pas un texte affiche).
const PROPRIETES = new Set(['libelle', 'titre', 'label', 'aide', 'description', 'vide', 'message', 'sousTitre', 'note', 'legende', 'placeholder', 'title', 'sansCompteur']);

// Terme technique, motif de recherche, proposition en mots du metier.
const TERMES = [
  ['réconciliation', /r[ée]conciliation/i, 'Contrôle du mois avant facture'],
  ['rapprochement / rapprocher', /rapproch/i, 'Comparaison des tickets CBG et des relevés du terrain'],
  ['CMUP', /\bCMUP\b/, 'Prix moyen du carburant en stock'],
  ['périmètre', /p[ée]rim[èe]tre/i, 'Vos sites (sites que vous avez le droit de voir)'],
  ['niveau de vérité / vérité', /v[ée]rit[ée]/i, 'Fiabilité du chiffre (mesuré, déclaré, validé)'],
  ['provisoire / retenu (tonnage)', /\b(provisoires?|retenue?s?)\b/i, 'Tonnage estimé / tonnage confirmé par CBG'],
  ['statut administratif', /statut administratif/i, 'Dossier complet ou incomplet'],
  ['dispatch', /\bdispatch/i, 'Affectation des camions'],
  ['shift', /\bshifts?\b/i, 'Poste (jour ou nuit) : un seul mot pour shift et poste'],
  ['jumeau numérique', /jumeau/i, 'Carte du site en direct'],
  ['géorepérage', /g[ée]orep[ée]rage|geofenc/i, 'Zones du site'],
  ['habilitation', /habilitation/i, 'Permis et autorisations des chauffeurs'],
  ['immobilisation', /immobilis/i, 'Engin à l\'arrêt (panne)'],
  ['horamètre', /horam[èe]tre/i, 'Compteur d\'heures de l\'engin'],
  ['référentiel', /r[ée]f[ée]rentiel/i, 'Listes de base (sites, engins, chauffeurs)'],
  ['délégation', /d[ée]l[ée]gation/i, 'Remplacement temporaire'],
  ['dérogation', /d[ée]rogation/i, 'Exception autorisée avec motif'],
  ['séparation des tâches', /s[ée]paration des t[âa]ches/i, 'Validation par une autre personne'],
  ['gabarit', /gabarit/i, 'Modèle de fiche'],
  ['écart', /(?<![a-zà-ÿ])[ée]carts?(?![a-zà-ÿ])/i, 'Différence constatée'],
  ['anomalie', /anomalie/i, 'Problème à vérifier'],
  ['clôture / clôturer', /cl[ôo]tur/i, 'Fin de poste, fin de mois'],
  ['avoir (facture)', /\bavoirs?\b(?! (un|une|des|le|la|les|lieu|accès|été)\b)/i, 'Facture d\'annulation'],
  ['recouvrement', /recouvrement/i, 'Suivi des paiements du client'],
  ['engagement', /engagements?\b/i, 'Objectifs prévus au contrat'],
  ['ventilation / ventiler', /ventil/i, 'Répartition'],
  ['serveur / fonction serveur', /\bserveur\b/i, 'Le système (ne pas nommer la technique)'],
  ['synchronisation / hors ligne', /synchronis|hors ligne|hors connexion/i, 'Sans réseau : envoi au retour du réseau'],
  ['TCO', /\bTCO\b/, 'Coût complet par engin'],
  ['KPI', /\bKPI\b/i, 'Indicateur'],
  ['cycle (durée de cycle, cycles)', /\bcycles?\b/i, 'Durée d\'un tour (aller, chargement, retour)'],
  ['pilotage / centre de pilotage', /pilotage/i, 'Vue d\'ensemble de la journée'],
  ['centre des décisions / de contrôle', /centre des d[ée]cisions|centre de contr[ôo]le/i, 'Alertes à traiter'],
  ['Publisher Center', /publisher center/i, 'Espace éditeur (hors application du client)'],
  ['module', /\bmodules?\b/i, 'Rubrique'],
  ['source A / source B', /source [AB]\b/, 'Ticket CBG / relevé du terrain'],
  ['version attendue / version', /version attendue|\bversion \d/i, 'Ne pas afficher'],
  ['SIMULATED / simulation', /\bSIMULATED\b|simulation/i, 'Essai (sans effet)'],
  ['journal (journal des événements, journalisé)', /\bjournal(is[ée]e?s?)?\b/i, 'Historique'],
  ['dossier transversal', /dossier transversal/i, 'Tout sur ce voyage'],
  ['pointage', /pointage/i, 'Heures de l\'engin (terme du métier, à conserver)'],
  ['rotation', /\brotations?\b/i, 'Voyage (un seul mot pour voyage et rotation)'],
];

// Familles de marques techniques affichees.
const FAMILLES = [
  ['renvoi a une decision interne (D-123)', /\bD-\d{2,3}\b/],
  ['code de fiche (FR, FP, FC, FKM, FCBG...)', /\b(FR|FP|FC|FKM|FCBG|FCL|FJC|FTC|FST|FRE|FINV|FDEM|FPN|FRET|FPR|FCS|FIMM|FM|FSEC|FACC|FINC|FENV)\b/],
  ['nom de table, de vue ou de fonction (snake_case)', /\b[a-z]+(_[a-z0-9]+)+\b/],
  ['code d\'etat en anglais (PLANNED, IN_TRANSIT...)', /\b(PLANNED|ASSIGNED|AT_LOADING|LOADING|LOADED|IN_TRANSIT|DELIVERED|ACCEPTED|CLOSED|SIMULATED)\b/],
  ['reference au cahier des charges (CDC, lot, T4...)', /\bCDC\b|\blot [A-Z]?\d/],
];

// Code de fiche seul : code qui n'est pas entre parentheses apres le nom
// complet (« Fiche de rotation du camion (FR) » est conforme, « Saisir la FR »
// ne l'est pas). Les numeros imprimes (FR-AAMMJJ-NNN) ne sont pas des codes seuls.
const CODES_FICHE = 'FR|FP|FC|FKM|FCBG|FCL|FJC|FTC|FST|FRE|FINV|FDEM|FPN|FRET|FPR|FCS|FIMM|FM|FSEC|FACC|FINC|FENV';
const CODE_SEUL = new RegExp(`\\b(${CODES_FICHE})\\b(?!-)`);
const sansCodesEntreParentheses = (t) => t.replace(new RegExp(`\\((?:[^()]*?[,;]\\s*)?(?:${CODES_FICHE})\\)`, 'g'), '');
const estCodeSeul = (t) => CODE_SEUL.test(sansCodesEntreParentheses(t));

const chaines = [];
const ajouter = (texte, fichier, ligne, nature, repliee = false) => {
  const t = String(texte).replace(/\s+/g, ' ').trim();
  if (t.length < 2 || !/[a-zA-ZÀ-ÿ]{2}/.test(t)) return;
  chaines.push({ texte: t, fichier, ligne, nature, repliee });
};

const litteral = (e) => {
  if (!e) return null;
  if (ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e)) return e.text;
  if (ts.isTemplateExpression(e)) return [e.head.text, ...e.templateSpans.map((s) => s.literal.text)].join(' … ');
  return null;
};

const analyser = (chemin) => {
  const kind = chemin.endsWith('.tsx') ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const source = ts.createSourceFile(chemin, lireTexte(chemin), ts.ScriptTarget.Latest, true, kind);
  const fichier = `src/${relative(SRC, chemin).replaceAll('\\', '/')}`;
  const ligneDe = (n) => source.getLineAndCharacterOfPosition(n.getStart()).line + 1;
  const visiter = (n) => {
    if (ts.isJsxText(n)) ajouter(n.getText(), fichier, ligneDe(n), 'texte');
    else if (ts.isJsxAttribute(n) && ATTRIBUTS.has(n.name.getText()) && n.initializer) {
      const v = ts.isJsxExpression(n.initializer) ? litteral(n.initializer.expression) : litteral(n.initializer);
      // Attribut source d'un composant qui le replie (info-bulle, title) : compte a part.
      const balise = ts.isJsxOpeningElement(n.parent.parent) || ts.isJsxSelfClosingElement(n.parent.parent) ? n.parent.parent.tagName.getText() : '';
      const repliee = n.name.getText() === 'source' && REPLIEES.has(balise);
      if (v !== null) ajouter(v, fichier, ligneDe(n), `attribut ${n.name.getText()}`, repliee);
    } else if (ts.isPropertyAssignment(n) && PROPRIETES.has(n.name.getText().replace(/['"]/g, ''))) {
      const v = litteral(n.initializer);
      if (v !== null) ajouter(v, fichier, ligneDe(n), `propriete ${n.name.getText()}`);
    } else if (ts.isJsxExpression(n) && n.parent && (ts.isJsxElement(n.parent) || ts.isJsxFragment(n.parent)) && n.expression) {
      // Chaines directement entre accolades : branches d'un ternaire, partie rendue d'un `&&`,
      // les deux cotes d'un `||`, d'un `??` ou d'une concatenation. Une chaine comparee
      // (`etat !== 'en_ligne'`) est une condition, pas un texte affiche : elle n'est pas comptee.
      const K = ts.SyntaxKind;
      const feuilles = (e) => {
        if (ts.isConditionalExpression(e)) { feuilles(e.whenTrue); feuilles(e.whenFalse); }
        else if (ts.isBinaryExpression(e)) {
          const op = e.operatorToken.kind;
          if (op === K.AmpersandAmpersandToken) feuilles(e.right);
          else if (op === K.BarBarToken || op === K.QuestionQuestionToken || op === K.PlusToken) { feuilles(e.left); feuilles(e.right); }
        } else if (ts.isParenthesizedExpression(e)) feuilles(e.expression);
        else { const v = litteral(e); if (v !== null) ajouter(v, fichier, ligneDe(e), 'expression'); }
      };
      feuilles(n.expression);
    }
    ts.forEachChild(n, visiter);
  };
  visiter(source);
};

const sources = fichiers(SRC, (n) => /\.tsx?$/.test(n) && !/\.test\.tsx?$/.test(n) && !n.endsWith('.d.ts'));
sources.forEach(analyser);

const cat = await chargerTs('src/routes/catalogue.ts');
const libellesMenu = [
  ...cat.PILIERS.map((p) => p.libelle),
  ...cat.ROUTES.filter((r) => !r.horsMenu).map((r) => r.libelle),
];

const compter = (re) => {
  const trouves = chaines.filter((c) => re.test(c.texte));
  return {
    occurrences: trouves.length,
    fichiers: new Set(trouves.map((c) => c.fichier)).size,
    dans_le_menu: libellesMenu.filter((l) => re.test(l)),
    // Les chaines les plus courtes d'abord : l'exemple montre le terme sans coupure.
    exemples: [...trouves].sort((a, b) => a.texte.length - b.texte.length).slice(0, 3).map((c) => `${c.fichier}:${c.ligne} « ${c.texte.slice(0, 110)} »`),
  };
};

const termes = TERMES.map(([terme, re, proposition]) => ({ terme, proposition, ...compter(re) }))
  .filter((t) => t.occurrences > 0).sort((a, b) => b.occurrences - a.occurrences);
const familles = FAMILLES.map(([famille, re]) => ({ famille, ...compter(re) }));

// Mesure du lot S2 : visibles d'emblee / repliees / hors lot, et code de fiche seul.
const repartition = (test) => {
  const trouves = chaines.filter(test);
  const visibles = trouves.filter((c) => !c.repliee);
  return {
    total: trouves.length,
    visibles_d_emblee: visibles.length,
    repliees_info_bulle: trouves.length - visibles.length,
    visibles_hors_lot: visibles.filter((c) => HORS_LOT.test(c.fichier)).length,
    visibles_dans_le_lot: visibles.filter((c) => !HORS_LOT.test(c.fichier)).length,
    fichiers_visibles: new Set(visibles.map((c) => c.fichier)).size,
  };
};
const mesureS2 = {
  definitions: {
    visibles_d_emblee: 'chaine affichee sans geste (texte, libelle, sous-titre, note, attribut source rendu en clair)',
    repliees_info_bulle: 'attribut source d\'un composant qui le replie sous « D\'où vient ce chiffre ? » ou dans un attribut title',
    visibles_hors_lot: 'dans les fichiers que le lot S2 ne modifie pas (Mon travail, accueil, coquille, routes : lot D-258)',
  },
  familles: [
    ...FAMILLES.map(([famille, re]) => ({ famille, ...repartition((c) => re.test(c.texte)) })),
    { famille: 'code de fiche seul (sans son nom complet)', ...repartition((c) => estCodeSeul(c.texte)) },
  ],
  termes_demandes: ['réconciliation', 'rapprochement / rapprocher', 'CMUP', 'périmètre', 'niveau de vérité / vérité', 'source A / source B']
    .map((nom) => { const t = TERMES.find(([n]) => n === nom); return { terme: nom, ...repartition((c) => t[1].test(c.texte)) }; }),
};
if (DETAIL) {
  const lignes = chaines.filter((c) => FAMILLES.slice(0, 4).some(([, re]) => re.test(c.texte)) || estCodeSeul(c.texte))
    .map((c) => `${c.fichier}:${c.ligne} [${c.repliee ? 'repliee' : 'visible'}] [${c.nature}] ${c.texte.slice(0, 200)}`);
  writeFileSync(DETAIL, `${lignes.join('\n')}\n`);
}

const resultat = {
  methode: 'compte dans le code (statique) : chaines affichees relevees dans l\'arbre syntaxique de src/ (hors tests) ; minimum, les textes produits par le serveur ne sont pas vus',
  genere_le: new Date().toISOString(),
  fichiers_lus: sources.length,
  chaines_affichees: chaines.length,
  libelles_du_menu: libellesMenu.length,
  termes,
  marques_techniques: familles,
  mesure_s2: mesureS2,
};
const parNature = chaines.reduce((a, c) => { const k = c.nature.split(' ')[0]; a[k] = (a[k] ?? 0) + 1; return a; }, {});
console.log(`${sources.length} fichiers, ${chaines.length} chaines affichees`, parNature);
for (const t of termes) console.log(`${String(t.occurrences).padStart(4)} (${String(t.fichiers).padStart(3)} fichiers, menu ${t.dans_le_menu.length}) ${t.terme}`);
for (const f of familles) console.log(`${String(f.occurrences).padStart(4)} (${String(f.fichiers).padStart(3)} fichiers) ${f.famille}`);
for (const f of mesureS2.familles) console.log(`${String(f.visibles_d_emblee).padStart(4)} visibles (${f.visibles_dans_le_lot} dans le lot, ${f.visibles_hors_lot} hors lot), ${f.repliees_info_bulle} repliees : ${f.famille}`);
console.log(`Ecrit : ${ecrireJson(SORTIE, resultat)}`);
