import { readFileSync } from 'node:fs';
import { describe, expect, it } from 'vitest';
import { CLASSES_VERITE, NIVEAUX_VERITE } from './niveauxVerite';
import { classesBouton } from './classesBouton';

// Charte T4 : les contrastes des tokens de src/index.css restent AA
// (WCAG 2.1, 4,5:1 pour le texte normal), et la grammaire de verite reste
// coherente avec tailwind.config.js (KD-21 : estime jamais facturable).

const css = readFileSync('src/index.css', 'utf-8');
const bloc = (selecteur: string) => {
  const debut = css.indexOf(selecteur === ':root' ? ':root,' : `${selecteur} {`);
  return css.slice(debut, css.indexOf('\n  }', debut));
};
const variables = (texte: string) => Object.fromEntries(
  [...texte.matchAll(/--([\w-]+):\s*(\d+) (\d+) (\d+);/g)].map((m) => [m[1], [Number(m[2]), Number(m[3]), Number(m[4])]]),
) as Record<string, [number, number, number]>;

const clair = variables(bloc(':root'));
const sombre = { ...clair, ...variables(bloc('.sombre')) };
const BLANC: [number, number, number] = [255, 255, 255];

const luminance = ([r, g, b]: [number, number, number]) => {
  const c = (v: number) => { const s = v / 255; return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4; };
  return 0.2126 * c(r) + 0.7152 * c(g) + 0.0722 * c(b);
};
const contraste = (a: [number, number, number], b: [number, number, number]) => {
  const [l1, l2] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (l1 + 0.05) / (l2 + 0.05);
};

describe('charte T4, contrastes AA des tokens', () => {
  const paires: [string, string][] = [
    ['action-texte', 'action'], ['action-texte', 'action-survol'], ['action-doux-texte', 'action-doux'], ['lien', 'surface'],
    ['texte', 'fond'], ['texte-2', 'fond'], ['texte-3', 'fond'], ['texte-3', 'surface'], ['texte-3', 'surface-2'], ['texte-2', 'surface-2'],
    ['menu-texte', 'menu-haut'], ['menu-texte', 'menu-bas'], ['menu-texte', 'menu-survol'], ['menu-texte-2', 'menu-haut'], ['menu-texte-2', 'menu-bas'],
    ['texte-2', 'surface'], ['lien', 'surface-2'], ['lien', 'action-doux'], ['texte', 'action-doux'],
    ...(['neutre', 'info', 'attention', 'controle', 'succes', 'danger', 'annule'] as const).map((t) => [`${t}-texte`, `${t}-doux`] as [string, string]),
    ...Object.keys(NIVEAUX_VERITE).map((n) => [`verite-${n}-texte`, `verite-${n}-doux`] as [string, string]),
  ];
  for (const [texte, fond] of paires) {
    it(`${texte} sur ${fond} >= 4,5:1 (clair)`, () => {
      expect(clair[texte], texte).toBeDefined();
      expect(clair[fond], fond).toBeDefined();
      expect(contraste(clair[texte], clair[fond])).toBeGreaterThanOrEqual(4.5);
    });
  }
  it('refonte : barre et icone actives du menu >= 3:1 (objet graphique, WCAG 1.4.11)', () => {
    expect(contraste(clair['menu-accent'], clair['menu-survol'])).toBeGreaterThanOrEqual(3);
    expect(contraste(clair['menu-accent'], clair['menu-haut'])).toBeGreaterThanOrEqual(3);
  });
  it('texte blanc sur le bouton danger >= 4,5:1', () => {
    expect(contraste(BLANC, clair.danger)).toBeGreaterThanOrEqual(4.5);
  });
  // Mode sombre active (D-252) : toutes les paires de texte restent AA.
  for (const [texte, fond] of paires) {
    it(`${texte} sur ${fond} >= 4,5:1 (sombre)`, () => {
      expect(contraste(sombre[texte], sombre[fond])).toBeGreaterThanOrEqual(4.5);
    });
  }
  it('sombre : texte blanc sur le bouton danger >= 4,5:1', () => {
    expect(contraste(BLANC, sombre.danger)).toBeGreaterThanOrEqual(4.5);
    expect(contraste(BLANC, sombre['danger-survol'])).toBeGreaterThanOrEqual(4.5);
  });
  it('sombre : texte des boutons inverses (bg-texte text-surface) >= 4,5:1', () => {
    expect(contraste(sombre.surface, sombre.texte)).toBeGreaterThanOrEqual(4.5);
    expect(contraste(clair.surface, clair.texte)).toBeGreaterThanOrEqual(4.5);
  });
  it('mode sombre : texte, action et semantiques AA', () => {
    for (const [t, f] of [['texte', 'fond'], ['texte-2', 'surface'], ['texte-3', 'surface'], ['action-texte', 'action'], ['info-texte', 'info-doux'], ['danger-texte', 'danger-doux'], ['attention-texte', 'attention-doux'], ['succes-texte', 'succes-doux']]) {
      expect(contraste(sombre[t], sombre[f]), `${t}/${f}`).toBeGreaterThanOrEqual(4.5);
    }
  });
  it('avant/apres consignes (T4_CHARTE.md) : ancien degrade 3,1:1, ancienne mention 2,5:1', () => {
    expect(contraste(BLANC, [0xec, 0x6b, 0x1b])).toBeLessThan(4.5);
    expect(contraste([0xa8, 0xa2, 0x9e], BLANC)).toBeLessThan(4.5);
  });
});

describe('charte T4, niveaux de verite', () => {
  it('dix niveaux, alignes sur tailwind.config.js', () => {
    const config = readFileSync('tailwind.config.js', 'utf-8');
    const liste = /NIVEAUX_VERITE = \[([^\]]+)\]/.exec(config)?.[1] ?? '';
    expect(liste.match(/'(\w+)'/g)?.map((s) => s.slice(1, -1))).toEqual(Object.keys(NIVEAUX_VERITE));
    expect(Object.keys(CLASSES_VERITE)).toEqual(Object.keys(NIVEAUX_VERITE));
  });
  it('estime visible, etiquete et jamais facturable (KD-21)', () => {
    expect(NIVEAUX_VERITE.estime.facturable).toBe(false);
    expect(NIVEAUX_VERITE.estime.libelle).toMatch(/non facturable/);
  });
  it('seuls officiel, valide et calcule peuvent entrer dans un total facturable', () => {
    expect(Object.entries(NIVEAUX_VERITE).filter(([, d]) => d.facturable).map(([n]) => n).sort()).toEqual(['calcule', 'officiel', 'valide']);
  });
});

describe('refonte visuelle, boutons historiques', () => {
  it('BOUTON_* de Fenetre.tsx egaux a classesBouton (une seule definition visuelle)', () => {
    const source = readFileSync('src/components/ui/Fenetre.tsx', 'utf-8');
    const constante = (nom: string) => new RegExp(`export const ${nom} = '([^']+)'`).exec(source)?.[1];
    expect(constante('BOUTON_PRINCIPAL')).toBe(classesBouton('principal'));
    expect(constante('BOUTON_SECONDAIRE')).toBe(classesBouton('secondaire'));
    expect(constante('BOUTON_DANGER')).toBe(classesBouton('danger'));
  });
});
