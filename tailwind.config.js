import colors from 'tailwindcss/colors';

// Charte SIGTB (maquettes du proprietaire, 2026-11-09, D-018) :
//  - orange : orange bauxite des maquettes (actions, accents, marque) ;
//  - bauxite : bruns profonds du menu lateral et des bandeaux ;
//  - slate et gray : pierre chaude (neutres) ;
//  - blue, green, red, purple, yellow : couleurs semantiques standard
//    (indicateurs et statuts, comme sur les maquettes).
const orangeSigtb = {
  50: '#fff5ed',
  100: '#ffe8d5',
  200: '#fdcaa5',
  300: '#fba56b',
  400: '#f6853a',
  500: '#ec6b1b',
  600: '#d45513',
  700: '#ad4212',
  800: '#8a3616',
  900: '#702f16',
  950: '#3d1508',
};

const bauxite = {
  50: '#fbf4f1',
  100: '#f4e3dc',
  200: '#e7c3b3',
  300: '#d49a82',
  400: '#bb6f52',
  500: '#9c5236',
  600: '#7e3f28',
  700: '#62301f',
  800: '#4a2418',
  900: '#361a12',
  950: '#22100b',
};

// Roles de la charte (lot T4, doc 18 section 8 ; docs/SIGTB_CHARTE_GRAPHIQUE.md) :
// variables CSS de src/index.css en triplets RGB, pour garder l'opacite
// Tailwind (bg-action/90).
const role = (nom) => `rgb(var(--${nom}) / <alpha-value>)`;
const semantique = (nom) => ({ doux: role(`${nom}-doux`), texte: role(`${nom}-texte`), point: role(`${nom}-point`) });
// Meme liste que NIVEAUX_VERITE (src/components/ui/niveauxVerite.ts).
const NIVEAUX_VERITE = ['officiel', 'valide', 'saisi', 'provisoire', 'estime', 'calcule', 'en_file', 'ancien', 'simule', 'absent'];
const verite = Object.fromEntries(NIVEAUX_VERITE.flatMap((n) => [
  [`${n}-texte`, role(`verite-${n}-texte`)],
  [`${n}-doux`, role(`verite-${n}-doux`)],
]));

/** @type {import('tailwindcss').Config} */
export default {
  content: ['./index.html', './src/**/*.{js,ts,jsx,tsx}'],
  // Mode sombre prepare, non active : classe `sombre` sur <html> (doc 18, 2.7).
  darkMode: ['selector', '.sombre'],
  theme: {
    extend: {
      colors: {
        orange: orangeSigtb,
        bauxite,
        slate: colors.stone,
        gray: colors.stone,
        sable: '#faf6f2',
        // Roles de la charte (lot T4) : composants communs et ecrans migres.
        fond: role('fond'),
        surface: { DEFAULT: role('surface'), 2: role('surface-2') },
        bordure: { DEFAULT: role('bordure'), forte: role('bordure-forte') },
        texte: { DEFAULT: role('texte'), 2: role('texte-2'), 3: role('texte-3') },
        focus: role('focus'),
        lien: role('lien'),
        entete: role('entete'),
        menu: {
          haut: role('menu-haut'), milieu: role('menu-milieu'), bas: role('menu-bas'), texte: role('menu-texte'),
          'texte-2': role('menu-texte-2'), survol: role('menu-survol'), accent: role('menu-accent'),
        },
        action: {
          DEFAULT: role('action'),
          survol: role('action-survol'),
          texte: role('action-texte'),
          doux: role('action-doux'),
          'doux-texte': role('action-doux-texte'),
        },
        neutre: semantique('neutre'),
        info: semantique('info'),
        attention: semantique('attention'),
        controle: semantique('controle'),
        succes: semantique('succes'),
        danger: { DEFAULT: role('danger'), survol: role('danger-survol'), ...semantique('danger') },
        annule: semantique('annule'),
        verite,
      },
      fontFamily: {
        sans: ['"Segoe UI"', 'Roboto', '"Helvetica Neue"', 'Arial', 'system-ui', 'sans-serif'],
      },
      boxShadow: {
        // Refonte visuelle : ombre courte et nette (cartes bordees), au lieu
        // du halo diffus de l'ancienne charte.
        carte: '0 1px 2px rgba(15, 23, 42, 0.05), 0 4px 14px rgba(15, 23, 42, 0.06)',
        flottant: '0 10px 30px -8px rgba(24, 23, 22, 0.25), 0 2px 6px rgba(24, 23, 22, 0.08)',
      },
    },
  },
  plugins: [],
};
