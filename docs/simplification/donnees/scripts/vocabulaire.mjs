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
import ts from 'typescript';
import { join } from 'node:path';
import { RACINE, chargerTs, ecrireJson, fichiers, lireTexte, rel } from './outils.mjs';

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

const chaines = [];
const ajouter = (texte, fichier, ligne, nature) => {
  const t = String(texte).replace(/\s+/g, ' ').trim();
  if (t.length < 2 || !/[a-zA-ZÀ-ÿ]{2}/.test(t)) return;
  chaines.push({ texte: t, fichier, ligne, nature });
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
  const fichier = rel(chemin);
  const ligneDe = (n) => source.getLineAndCharacterOfPosition(n.getStart()).line + 1;
  const visiter = (n) => {
    if (ts.isJsxText(n)) ajouter(n.getText(), fichier, ligneDe(n), 'texte');
    else if (ts.isJsxAttribute(n) && ATTRIBUTS.has(n.name.getText()) && n.initializer) {
      const v = ts.isJsxExpression(n.initializer) ? litteral(n.initializer.expression) : litteral(n.initializer);
      if (v !== null) ajouter(v, fichier, ligneDe(n), `attribut ${n.name.getText()}`);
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

const sources = fichiers(join(RACINE, 'src'), (n) => /\.tsx?$/.test(n) && !/\.test\.tsx?$/.test(n) && !n.endsWith('.d.ts'));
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

const resultat = {
  methode: 'compte dans le code (statique) : chaines affichees relevees dans l\'arbre syntaxique de src/ (hors tests) ; minimum, les textes produits par le serveur ne sont pas vus',
  genere_le: new Date().toISOString(),
  fichiers_lus: sources.length,
  chaines_affichees: chaines.length,
  libelles_du_menu: libellesMenu.length,
  termes,
  marques_techniques: familles,
};
const parNature = chaines.reduce((a, c) => { const k = c.nature.split(' ')[0]; a[k] = (a[k] ?? 0) + 1; return a; }, {});
console.log(`${sources.length} fichiers, ${chaines.length} chaines affichees`, parNature);
for (const t of termes) console.log(`${String(t.occurrences).padStart(4)} (${String(t.fichiers).padStart(3)} fichiers, menu ${t.dans_le_menu.length}) ${t.terme}`);
for (const f of familles) console.log(`${String(f.occurrences).padStart(4)} (${String(f.fichiers).padStart(3)} fichiers) ${f.famille}`);
console.log(`Ecrit : ${ecrireJson('vocabulaire.json', resultat)}`);
