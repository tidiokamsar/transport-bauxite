// Theme d'affichage (D-252) : Systeme (suit le reglage de l'appareil), Clair
// ou Sombre. Le choix est garde dans le navigateur (preference de confort,
// acces protege : stockage indisponible = Systeme). Le mode sombre pose la
// classe `sombre` sur <html> (tailwind.config.js, darkMode ; jetons de
// src/index.css).

export type ChoixTheme = 'systeme' | 'clair' | 'sombre';

export const CLE_THEME = 'sigtb.theme';
export const ORDRE_THEMES: ChoixTheme[] = ['systeme', 'clair', 'sombre'];
export const LIBELLES_THEME: Record<ChoixTheme, string> = { systeme: 'Système', clair: 'Clair', sombre: 'Sombre' };
const REQUETE_SOMBRE = '(prefers-color-scheme: dark)';

export const lireChoixTheme = (stockage: Pick<Storage, 'getItem'> | undefined = globalThis.localStorage): ChoixTheme => {
  try {
    const v = stockage?.getItem(CLE_THEME);
    return v === 'clair' || v === 'sombre' || v === 'systeme' ? v : 'systeme';
  } catch {
    return 'systeme';
  }
};

export const ecrireChoixTheme = (choix: ChoixTheme, stockage: Pick<Storage, 'setItem'> | undefined = globalThis.localStorage) => {
  try { stockage?.setItem(CLE_THEME, choix); } catch { /* choix non garde, applique pour la session */ }
};

/** Theme effectif : le choix, ou celui de l'appareil pour « Systeme ». */
export const themeEffectif = (choix: ChoixTheme, appareilSombre: boolean): 'clair' | 'sombre' =>
  choix === 'systeme' ? (appareilSombre ? 'sombre' : 'clair') : choix;

export const themeSuivant = (choix: ChoixTheme): ChoixTheme =>
  ORDRE_THEMES[(ORDRE_THEMES.indexOf(choix) + 1) % ORDRE_THEMES.length];

const appareilSombre = () =>
  typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(REQUETE_SOMBRE).matches;

/** Applique le choix a <html> (classe `sombre`, color-scheme). */
export const appliquerTheme = (choix: ChoixTheme) => {
  if (typeof document === 'undefined') return;
  const sombre = themeEffectif(choix, appareilSombre()) === 'sombre';
  document.documentElement.classList.toggle('sombre', sombre);
  document.documentElement.style.colorScheme = sombre ? 'dark' : 'light';
};

/** Au demarrage : applique le choix garde et suit l'appareil tant que le choix est « Systeme ». */
export const initialiserTheme = () => {
  appliquerTheme(lireChoixTheme());
  if (typeof window === 'undefined' || typeof window.matchMedia !== 'function') return;
  window.matchMedia(REQUETE_SOMBRE).addEventListener('change', () => {
    if (lireChoixTheme() === 'systeme') appliquerTheme('systeme');
  });
};
