import { readFileSync, readdirSync } from 'node:fs';
import { join } from 'node:path';
import ts from 'typescript';
import { describe, expect, it } from 'vitest';
import { ROUTES, ANCIENNES_VUES, DROITS_COMPLEMENTAIRES } from '../../routes/catalogue';

// Garde de l'audit des actions mortes (D-252, mandat partie 9 : « toutes les
// actions affichees doivent etre fonctionnelles »). Analyse statique de
// src/ : aucun bouton sans effet, aucun gestionnaire vide, aucune navigation
// vers un ecran inconnu, aucun appel a une fonction serveur ou a une table
// absente des migrations.

const fichiers = (dossier: string, motif: RegExp): string[] => readdirSync(dossier, { withFileTypes: true }).flatMap((e) => {
  const p = join(dossier, e.name);
  if (e.isDirectory()) return fichiers(p, motif);
  return motif.test(e.name) && !/\.test\./.test(e.name) ? [p] : [];
});

const SOURCES = fichiers('src', /\.tsx?$/).map((f) => ({
  f,
  sf: ts.createSourceFile(f, readFileSync(f, 'utf-8'), ts.ScriptTarget.Latest, true, f.endsWith('x') ? ts.ScriptKind.TSX : ts.ScriptKind.TS),
}));
const VUES = new Set([...ROUTES.map((r) => r.vue), ...Object.keys(ANCIENNES_VUES), ...Object.keys(DROITS_COMPLEMENTAIRES)]);

const MIGRATIONS = fichiers('supabase/migrations', /\.sql$/).map((f) => readFileSync(f, 'utf-8')).join('\n');
const FONCTIONS = new Set([...MIGRATIONS.matchAll(/create\s+(?:or\s+replace\s+)?function\s+(?:public\.)?"?([a-z0-9_]+)/gi)].map((m) => m[1].toLowerCase()));
const RELATIONS = new Set([
  ...[...MIGRATIONS.matchAll(/create\s+(?:or\s+replace\s+)?(?:materialized\s+)?(?:table|view)\s+(?:if\s+not\s+exists\s+)?(?:public\.)?"?([a-z0-9_]+)/gi)].map((m) => m[1].toLowerCase()),
  ...[...MIGRATIONS.matchAll(/rename\s+to\s+"?([a-z0-9_]+)/gi)].map((m) => m[1].toLowerCase()),
]);
/** Buckets du service storage, lus par supabase.storage.from(...). */
const BUCKETS = new Set(['pieces']);

const ligne = (sf: ts.SourceFile, n: ts.Node) => `${sf.fileName}:${sf.getLineAndCharacterOfPosition(n.getStart()).line + 1}`;

const parcourir = (visiteur: (n: ts.Node, sf: ts.SourceFile) => void) => {
  for (const { sf } of SOURCES) {
    const visiter = (n: ts.Node) => { visiteur(n, sf); ts.forEachChild(n, visiter); };
    visiter(sf);
  }
};

const attributs = (n: ts.JsxOpeningElement | ts.JsxSelfClosingElement) => {
  const a: Record<string, string> = {};
  n.attributes.properties.forEach((p) => {
    if (ts.isJsxAttribute(p)) a[p.name.getText()] = p.initializer ? p.initializer.getText() : 'true';
    else a['...'] = 'spread';
  });
  return a;
};

const dansFormulaire = (n: ts.Node) => {
  for (let p = n.parent; p; p = p.parent) if (ts.isJsxElement(p) && p.openingElement.tagName.getText() === 'form') return true;
  return false;
};

describe('audit des actions mortes (D-252)', { timeout: 60000 }, () => {
  it('aucun bouton sans effet (ni clic, ni envoi de formulaire), sauf bouton desactive', () => {
    const morts: string[] = [];
    parcourir((n, sf) => {
      if (!(ts.isJsxOpeningElement(n) || ts.isJsxSelfClosingElement(n)) || n.tagName.getText() !== 'button') return;
      const a = attributs(n);
      if (a.onClick || a['...'] || /submit|reset/.test(a.type ?? '') || a.disabled) return;
      if (!a.type && dansFormulaire(n)) return;
      morts.push(ligne(sf, n));
    });
    expect(morts).toEqual([]);
  });

  it('aucun gestionnaire de clic vide ni message natif a la place d\'une action', () => {
    const vides: string[] = [];
    parcourir((n, sf) => {
      if (ts.isJsxAttribute(n) && n.name.getText() === 'onClick' && n.initializer
        && /=>\s*\{\s*\}|=>\s*(undefined|null)\s*\}?$|console\.|alert\(/.test(n.initializer.getText())) vides.push(ligne(sf, n));
      if (ts.isJsxAttribute(n) && n.name.getText() === 'href' && n.initializer && /^["']#?["']$/.test(n.initializer.getText())) vides.push(ligne(sf, n));
    });
    expect(vides).toEqual([]);
  });

  it('toute navigation litterale vise un ecran de la table des routes', () => {
    const inconnues: string[] = [];
    parcourir((n, sf) => {
      if (!ts.isCallExpression(n)) return;
      const fn = n.expression.getText();
      const a0 = n.arguments[0];
      if (/^(allerA|onAllerA|routeDetail|routeListe)$/.test(fn) && a0 && ts.isStringLiteral(a0) && !VUES.has(a0.text)) inconnues.push(`${ligne(sf, n)} ${a0.text}`);
      if (/(^|\.)naviguer$|^ecrireRoute$/.test(fn) && a0 && ts.isObjectLiteralExpression(a0)) {
        a0.properties.forEach((p) => {
          if (ts.isPropertyAssignment(p) && p.name.getText() === 'vue' && ts.isStringLiteral(p.initializer) && !VUES.has(p.initializer.text)) inconnues.push(`${ligne(sf, n)} ${p.initializer.text}`);
        });
      }
    });
    expect(inconnues).toEqual([]);
  });

  it('toute fonction serveur appelee (.rpc) et toute table lue (.from) existent dans les migrations', () => {
    const absents: string[] = [];
    parcourir((n, sf) => {
      if (!ts.isCallExpression(n) || !ts.isPropertyAccessExpression(n.expression)) return;
      const methode = n.expression.name.getText();
      const a0 = n.arguments[0];
      if (!a0 || !ts.isStringLiteral(a0)) return;
      if (methode === 'rpc' && !FONCTIONS.has(a0.text)) absents.push(`${ligne(sf, n)} rpc ${a0.text}`);
      if (methode === 'from' && /supabase/.test(n.expression.expression.getText()) && !RELATIONS.has(a0.text) && !BUCKETS.has(a0.text)) absents.push(`${ligne(sf, n)} from ${a0.text}`);
    });
    expect(absents).toEqual([]);
  });
});
