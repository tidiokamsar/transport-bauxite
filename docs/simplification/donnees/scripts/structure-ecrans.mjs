// Audit de complexite, points 1 et 2 : profondeur des ecrans, comptee dans
// le code (statique). Pour chaque fichier d'ecran : nombre d'onglets
// (attribut JSX `onglets={[...]}` des pages standard, constantes ONGLETS*),
// d'indicateurs (<CarteIndicateur>), de tableaux et de colonnes declarees.
//
//   node docs/simplification/donnees/scripts/structure-ecrans.mjs
import ts from 'typescript';
import { join } from 'node:path';
import { RACINE, ecrireJson, fichiers, lireTexte, rel } from './outils.mjs';

const analyser = (chemin) => {
  const source = ts.createSourceFile(chemin, lireTexte(chemin), ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const r = { fichier: rel(chemin), onglets: [], indicateurs: 0, tableaux: 0, colonnes: [], etats: [] };
  const ligne = (n) => source.getLineAndCharacterOfPosition(n.getStart()).line + 1;
  const visiter = (n) => {
    if (ts.isJsxAttribute(n) && n.name.getText() === 'onglets' && n.initializer && ts.isJsxExpression(n.initializer)
      && n.initializer.expression && ts.isArrayLiteralExpression(n.initializer.expression)) {
      r.onglets.push({ ligne: ligne(n), nombre: n.initializer.expression.elements.length });
    }
    if (ts.isVariableDeclaration(n) && /^ONGLETS/.test(n.name.getText()) && n.initializer) {
      const init = ts.isAsExpression(n.initializer) || ts.isSatisfiesExpression?.(n.initializer) ? n.initializer.expression : n.initializer;
      if (ts.isArrayLiteralExpression(init)) r.onglets.push({ ligne: ligne(n), nombre: init.elements.length, constante: n.name.getText() });
    }
    if (ts.isJsxAttribute(n) && n.name.getText() === 'colonnes' && n.initializer && ts.isJsxExpression(n.initializer)
      && n.initializer.expression && ts.isArrayLiteralExpression(n.initializer.expression)) {
      r.colonnes.push({ ligne: ligne(n), nombre: n.initializer.expression.elements.length });
    }
    // Tables d'etats : objet litteral nomme ETATS* ou STATUTS* (un etat par cle).
    if (ts.isVariableDeclaration(n) && /^(ETATS|STATUTS)/.test(n.name.getText()) && n.initializer && ts.isObjectLiteralExpression(n.initializer)) {
      r.etats.push({ ligne: ligne(n), constante: n.name.getText(), nombre: n.initializer.properties.length });
    }
    if (ts.isJsxOpeningElement(n) || ts.isJsxSelfClosingElement(n)) {
      const b = n.tagName.getText();
      if (b === 'CarteIndicateur') r.indicateurs += 1;
      if (b === 'table') r.tableaux += 1;
    }
    ts.forEachChild(n, visiter);
  };
  visiter(source);
  return r;
};

const tous = fichiers(join(RACINE, 'src', 'components'), (n) => n.endsWith('.tsx') || (n.endsWith('.ts') && !n.endsWith('.test.ts'))).map(analyser);
const avecOnglets = tous.filter((f) => f.onglets.length).map((f) => ({ fichier: f.fichier, onglets_max: Math.max(...f.onglets.map((o) => o.nombre)), detail: f.onglets }))
  .sort((a, b) => b.onglets_max - a.onglets_max);
const etats = tous.flatMap((f) => f.etats.map((e) => ({ fichier: f.fichier, ...e }))).sort((a, b) => b.nombre - a.nombre);
const resultat = {
  methode: 'compte dans le code (statique) : arbre syntaxique de src/components',
  genere_le: new Date().toISOString(),
  ecrans_a_onglets: avecOnglets.length,
  ecrans_de_plus_de_5_onglets: avecOnglets.filter((f) => f.onglets_max > 5).length,
  onglets: avecOnglets,
  tables_d_etats: etats,
  indicateurs_par_fichier: tous.filter((f) => f.indicateurs > 3).map((f) => ({ fichier: f.fichier, cartes_indicateur: f.indicateurs })).sort((a, b) => b.cartes_indicateur - a.cartes_indicateur),
};
console.log(`${avecOnglets.length} ecrans a onglets, dont ${resultat.ecrans_de_plus_de_5_onglets} de plus de 5 onglets`);
for (const f of avecOnglets.slice(0, 15)) console.log(`${String(f.onglets_max).padStart(3)} onglets  ${f.fichier}:${f.detail[0].ligne}`);
for (const e of etats.slice(0, 12)) console.log(`${String(e.nombre).padStart(3)} etats    ${e.constante}  ${e.fichier}:${e.ligne}`);
console.log(`Ecrit : ${ecrireJson('structure-ecrans.json', resultat)}`);
