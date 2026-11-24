import { VERSION_PWA } from './versionApplication';

/**
 * Version affichee dans l'en-tete et le menu du compte (refonte visuelle,
 * D-222 proposee) : numero de la PWA (D-210) et construction (commit court,
 * date UTC du build, injectes par vite.config.ts). Sans information de
 * construction, seul le numero est affiche : aucune valeur supposee.
 */
export interface VersionAffichee {
  numero: string;
  commit: string | null;
  date: string | null;
  /** Texte court : « 2.0.0 · abc1234 ». */
  court: string;
  /** Texte complet (infobulle, menu du compte). */
  detail: string;
}

const lireConstruction = () => (typeof __SIGTB_CONSTRUCTION__ !== 'undefined' ? __SIGTB_CONSTRUCTION__ : null);

/** Fonction pure (testee) : la construction est lue a l'appel par defaut. */
export function versionAffichee(construction: { commit?: string; date?: string } | null = lireConstruction()): VersionAffichee {
  const commit = construction?.commit && construction.commit !== 'inconnu' ? construction.commit : null;
  const date = construction?.date && /^\d{4}-\d{2}-\d{2}$/.test(construction.date) ? construction.date : null;
  return {
    numero: VERSION_PWA,
    commit,
    date,
    court: commit ? `${VERSION_PWA} · ${commit}` : VERSION_PWA,
    detail: `Version ${VERSION_PWA}${commit ? `, construction ${commit}` : ''}${date ? ` du ${date.split('-').reverse().join('/')}` : ''}`,
  };
}
