// Audit de complexite, point 3 (formulaires) : champs des composants de
// creation et de saisie, comptes dans le code (statique) par lecture de
// l'arbre syntaxique des fichiers .tsx (API du compilateur TypeScript, deja
// present dans le depot). Aucun ecran n'est execute ici : les memes
// formulaires sont mesures a l'ecran par e2e/mesure-parcours.spec.ts.
//
//   node docs/simplification/donnees/scripts/compter-formulaires.mjs
//
// Regles de comptage (par composant de premier niveau d'un fichier) :
//   - un champ = un element <ChampPage>, <ChampFenetre> ou <Champ> (libelle
//     dans l'attribut `libelle`), ou un <input>, <select>, <textarea> hors de
//     ces enveloppes mais portant son propre libelle (ancetre <label> ou
//     attribut aria-label) ; les <input type="hidden"> sont ignores ;
//   - <PageAction motif=...> ajoute le champ « Motif » de la page d'action ;
//   - obligatoire = libelle termine par « * », attribut `requis`, attribut
//     `required` sur le controle, ou motif="obligatoire" ;
//   - conditionnel = champ rendu dans une expression `cond && <...>` ou un
//     ternaire (il n'apparait pas toujours) ;
//   - deja connu du systeme (candidat au preremplissage) = libelle citant une
//     donnee que le mandat (section 5.3) demande de reutiliser : camion ou
//     engin, chauffeur, voyage ou mission, trajet, site, date et heure,
//     client, contrat, shift ou poste. C'est un signalement par mot-cle, a
//     qualifier ecran par ecran (voir l'audit).
import ts from 'typescript';
import { join } from 'node:path';
import { RACINE, ecrireJson, fichiers, lireTexte, rel } from './outils.mjs';

const ENVELOPPES = new Set(['ChampPage', 'ChampFenetre', 'Champ']);
const CONTROLES = new Set(['input', 'select', 'textarea']);
const CONTENEURS = new Set(['PageFormulaire', 'PageAction', 'form', 'Fenetre']);

const CONNUS = [
  ['camion ou engin', /\b(camion|engin|v[ée]hicule|chargeuse|pelle|immatriculation)\b/i],
  ['chauffeur', /\b(chauffeur|conducteur|op[ée]rateur)\b/i],
  ['voyage ou mission', /\b(voyage|mission|rotation)\b/i],
  ['trajet', /\b(origine|destination|trajet|d[ée]part|arriv[ée]e)\b/i],
  ['site', /\bsite\b/i],
  ['date ou heure', /\b(date|heure|jour|p[ée]riode|mois)\b/i],
  ['client', /\bclient\b/i],
  ['contrat', /\bcontrat\b/i],
  ['shift ou poste', /\b(shift|poste)\b/i],
];

const nomBalise = (n) => (ts.isJsxElement(n) ? n.openingElement.tagName : n.tagName).getText();
const attributs = (n) => (ts.isJsxElement(n) ? n.openingElement.attributes : n.attributes).properties;
const attribut = (n, nom) => attributs(n).find((a) => ts.isJsxAttribute(a) && a.name.getText() === nom);
const texteAttribut = (a) => {
  if (!a) return null;
  if (!a.initializer) return true;
  if (ts.isStringLiteral(a.initializer)) return a.initializer.text;
  if (ts.isJsxExpression(a.initializer) && a.initializer.expression) {
    const e = a.initializer.expression;
    if (ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e)) return e.text;
    return `{${e.getText().replace(/\s+/g, ' ').slice(0, 80)}}`;
  }
  return null;
};

/** Texte visible d'un <label> englobant (premier texte JSX non vide). */
const texteLabel = (label) => {
  let trouve = null;
  const visiter = (n) => {
    if (trouve) return;
    if (ts.isJsxText(n)) { const t = n.getText().replace(/\s+/g, ' ').trim(); if (t) trouve = t; }
    else if (ts.isJsxElement(n) && CONTROLES.has(nomBalise(n))) return;
    else ts.forEachChild(n, visiter);
  };
  ts.forEachChild(label, visiter);
  return trouve;
};

const analyser = (chemin) => {
  const source = ts.createSourceFile(chemin, lireTexte(chemin), ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const composants = [];

  const visiterComposant = (nom, racine) => {
    const champs = [];
    const conteneurs = new Set();
    let pieces = false;
    const visiter = (n, ctx) => {
      let suivant = ctx;
      if (ts.isBinaryExpression(n) && n.operatorToken.kind === ts.SyntaxKind.AmpersandAmpersandToken) suivant = { ...ctx, conditionnel: true };
      if (ts.isConditionalExpression(n)) suivant = { ...ctx, conditionnel: true };
      if (ts.isJsxElement(n) || ts.isJsxSelfClosingElement(n)) {
        const balise = nomBalise(n);
        const ligne = source.getLineAndCharacterOfPosition(n.getStart()).line + 1;
        if (CONTENEURS.has(balise)) conteneurs.add(balise);
        if (/Pieces|PiecesJointes|BoutonPieces|ListePieces|OngletPieces/.test(balise)) pieces = true;
        if (balise === 'PageAction') {
          const motif = texteAttribut(attribut(n, 'motif'));
          if (motif && motif !== 'aucun') {
            champs.push({ libelle: texteAttribut(attribut(n, 'libelleMotif')) ?? 'Motif', controle: 'textarea', ligne,
              obligatoire: motif === 'obligatoire', conditionnel: typeof motif === 'string' && motif.startsWith('{'), origine: 'PageAction' });
          }
        }
        if (ENVELOPPES.has(balise)) {
          const libelle = texteAttribut(attribut(n, 'libelle')) ?? '(libellé calculé)';
          const requis = Boolean(attribut(n, 'requis')) || /\*\s*$/.test(String(libelle));
          const champ = { libelle: String(libelle), controle: null, ligne, obligatoire: requis, conditionnel: Boolean(ctx.conditionnel), origine: balise };
          champs.push(champ);
          suivant = { ...suivant, enveloppe: champ };
        } else if (balise === 'label') {
          suivant = { ...suivant, label: n };
        } else if (CONTROLES.has(balise)) {
          const type = balise === 'input' ? (texteAttribut(attribut(n, 'type')) ?? 'text') : balise;
          const required = Boolean(attribut(n, 'required')) || texteAttribut(attribut(n, 'aria-required')) === 'true';
          if (type === 'hidden') { /* jamais saisi */ }
          else if (ctx.enveloppe) {
            ctx.enveloppe.controle ??= type;
            if (required) ctx.enveloppe.obligatoire = true;
          } else {
            const aria = texteAttribut(attribut(n, 'aria-label'));
            const libelle = (typeof aria === 'string' ? aria : null) ?? (ctx.label ? texteLabel(ctx.label) : null);
            if (libelle) {
              champs.push({ libelle, controle: type, ligne, obligatoire: required || /\*\s*$/.test(libelle), conditionnel: Boolean(ctx.conditionnel), origine: balise });
            }
          }
        }
      }
      ts.forEachChild(n, (c) => visiter(c, suivant));
    };
    visiter(racine, {});
    if (champs.length === 0) return;
    for (const c of champs) {
      c.deja_connu = CONNUS.filter(([, re]) => re.test(c.libelle)).map(([nomConnu]) => nomConnu);
    }
    composants.push({
      composant: nom,
      fichier: rel(chemin),
      ligne: source.getLineAndCharacterOfPosition(racine.getStart()).line + 1,
      conteneurs: [...conteneurs],
      champs_total: champs.length,
      obligatoires: champs.filter((c) => c.obligatoire).length,
      facultatifs: champs.filter((c) => !c.obligatoire).length,
      conditionnels: champs.filter((c) => c.conditionnel).length,
      deja_connus: champs.filter((c) => c.deja_connu.length > 0).length,
      pieces_jointes: pieces,
      champs,
    });
  };

  for (const instr of source.statements) {
    if (ts.isVariableStatement(instr)) {
      for (const decl of instr.declarationList.declarations) {
        if (decl.initializer && /^[A-Z]/.test(decl.name.getText())) visiterComposant(decl.name.getText(), decl.initializer);
      }
    } else if (ts.isFunctionDeclaration(instr) && instr.name && /^[A-Z]/.test(instr.name.getText())) {
      visiterComposant(instr.name.getText(), instr);
    }
  }
  return composants;
};

const tous = fichiers(join(RACINE, 'src', 'components'), (n) => n.endsWith('.tsx')).flatMap(analyser);
// Formulaires : composants dans une page de formulaire, une page d'action ou un <form>.
const formulaires = tous.filter((c) => c.conteneurs.length > 0).sort((a, b) => b.champs_total - a.champs_total);
const autres = tous.filter((c) => c.conteneurs.length === 0);

const resume = {
  methode: 'compte dans le code (statique) : arbre syntaxique des fichiers src/components/**/*.tsx',
  genere_le: new Date().toISOString(),
  regles: 'voir l\'en-tete de docs/simplification/donnees/scripts/compter-formulaires.mjs',
  totaux: {
    composants_formulaires: formulaires.length,
    champs: formulaires.reduce((n, c) => n + c.champs_total, 0),
    obligatoires: formulaires.reduce((n, c) => n + c.obligatoires, 0),
    formulaires_de_plus_de_10_champs: formulaires.filter((c) => c.champs_total > 10).length,
    formulaires_de_plus_de_15_champs: formulaires.filter((c) => c.champs_total > 15).length,
  },
  formulaires,
  composants_avec_champs_hors_formulaire: autres.map(({ champs, ...reste }) => ({ ...reste, libelles: champs.map((c) => c.libelle) })),
};
console.log(`${resume.totaux.composants_formulaires} composants de formulaire, ${resume.totaux.champs} champs (${resume.totaux.obligatoires} obligatoires)`);
for (const c of formulaires.slice(0, 25)) {
  console.log(`${String(c.champs_total).padStart(3)} champs (${String(c.obligatoires).padStart(2)} oblig., ${String(c.conditionnels).padStart(2)} cond.) ${c.composant}  ${c.fichier}:${c.ligne}`);
}
console.log(`Ecrit : ${ecrireJson('formulaires-statique.json', resume)}`);
