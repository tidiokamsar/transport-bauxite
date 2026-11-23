import { useEffect, useState } from 'react';
import {
  ANCIENNES_VUES, VUE_INTROUVABLE, correspondance, estPrefixeReserve, routeDeVue,
} from '../../routes/catalogue';

// Navigation par adresse (D-090, routeur maison v2 du lot T4, TD-02), sans
// dependance. Adresses francaises sans `#` (KD-11, mode historique) tirees
// de la table src/routes/catalogue.ts :
//   /<pilier>/<module>                     liste (filtres : ?q=...&f.statut=...)
//   /<pilier>/<module>/nouveau             creation en pleine page
//   /<pilier>/<module>/<id>                page detail (?onglet=historique)
//   /<pilier>/<module>/<id>/modifier       modification en pleine page
//   /<pilier>/<module>/<id>/<action>       action metier (desactiver, suspendre...)
// `vue` reste l'identifiant interne de l'ecran (menu, VUE_*), donc les
// appels routeDetail(vue, id) ne changent pas.
//
// Anciennes adresses `#/<vue>/...` (favoris, notifications et liens produits
// par le serveur, courriels, chaines encore ecrites dans le code) : lues par
// lireRoute, puis remplacees dans la barre d'adresse par la forme sans `#`.

export type ModeRoute = 'liste' | 'nouveau' | 'detail' | 'modifier' | 'action';

export interface RouteApp {
  vue: string;
  mode: ModeRoute;
  id?: string;
  action?: string;
  requete: Record<string, string>;
}

export type CibleRoute = Omit<RouteApp, 'requete'> & { requete?: Record<string, string> };

const decoder = (s: string) => {
  try { return decodeURIComponent(s); } catch { return s; }
};

const lireRequete = (qs: string): Record<string, string> => {
  const requete: Record<string, string> = {};
  new URLSearchParams(qs).forEach((v, k) => { requete[k] = v; });
  return requete;
};

const separer = (adresse: string) => {
  const i = adresse.indexOf('?');
  return { chemin: i < 0 ? adresse : adresse.slice(0, i), qs: i < 0 ? '' : adresse.slice(i + 1) };
};

/** Mode, identifiant et action a partir des segments qui suivent l'ecran. */
const lireSuite = (vue: string, [a, b]: string[], requete: Record<string, string>): RouteApp => {
  if (!a) return { vue, mode: 'liste', requete };
  if (a === 'nouveau' && !b) return { vue, mode: 'nouveau', requete };
  if (!b) return { vue, mode: 'detail', id: a, requete };
  if (b === 'modifier') return { vue, mode: 'modifier', id: a, requete };
  return { vue, mode: 'action', id: a, action: b, requete };
};

/** Ancienne vue retiree (D-139) : remplacee par l'ecran equivalent. */
const normaliser = (r: RouteApp): RouteApp => {
  const cible = ANCIENNES_VUES[r.vue];
  if (!cible || (cible.liste && r.mode !== 'liste')) return r;
  return { vue: cible.vue, mode: 'liste', requete: { ...r.requete, ...(cible.onglet ? { onglet: cible.onglet } : {}) } };
};

/** Forme D-090 : `#/vue/id/action?cle=valeur` (un fragment vide donne la vue ''). */
const lireFragment = (hash: string): RouteApp => {
  const { chemin, qs } = separer(hash.replace(/^#\/?/, ''));
  const [vue = '', ...suite] = chemin.split('/').filter(Boolean).map(decoder);
  return normaliser(lireSuite(vue, suite, lireRequete(qs)));
};

/**
 * Lit une adresse : chemin sans `#` (`/flotte/engins/v1?onglet=...`) ou
 * ancien fragment (`#/vehicles/v1`). Un chemin inconnu donne l'ecran
 * « introuvable » ; la chaine vide ou `/` donne l'accueil.
 */
export const lireRoute = (adresse: string): RouteApp => {
  if (adresse.startsWith('#')) return lireFragment(adresse);
  const { chemin, qs } = separer(adresse);
  const requete = lireRequete(qs);
  const segments = chemin.split('/').filter(Boolean).map(decoder);
  const c = correspondance(segments);
  if (!c) return { vue: VUE_INTROUVABLE, mode: 'liste', requete: { ...requete, adresse: chemin } };
  return lireSuite(c.vue, c.reste, { ...c.requete, ...requete });
};

const encoderRequete = (requete: Record<string, string> = {}) => {
  const params = new URLSearchParams();
  Object.entries(requete).forEach(([k, v]) => { if (v !== '' && v !== undefined && v !== null) params.set(k, v); });
  const qs = params.toString();
  return qs ? `?${qs}` : '';
};

/** Ecrit l'adresse d'une route ; les valeurs vides de la requete sont omises. */
export const ecrireRoute = (r: CibleRoute): string => {
  const cible = normaliser({ ...r, requete: r.requete ?? {} });
  const seg: string[] = [];
  if (cible.mode === 'nouveau') seg.push('nouveau');
  else if (cible.mode !== 'liste') {
    if (!cible.id) throw new Error(`Route ${cible.mode} sans identifiant`);
    seg.push(cible.id);
    if (cible.mode === 'modifier') seg.push('modifier');
    if (cible.mode === 'action') {
      if (!cible.action) throw new Error('Route action sans action');
      seg.push(cible.action);
    }
  }
  const def = routeDeVue(cible.vue);
  if (!def) {
    // Ecran absent de la table : jamais de page blanche, la page
    // « introuvable » nomme l'ecran demande.
    return `/introuvable${encoderRequete({ ecran: cible.vue })}`;
  }
  const suite = seg.map((s) => `/${encodeURIComponent(s)}`).join('');
  return `${def.chemin}${suite}${encoderRequete(cible.requete)}`;
};

/**
 * Adresse canonique (forme sans `#`) d'une cible exprimee sous l'une des deux
 * formes. Une adresse absolue d'une autre origine est rendue telle quelle.
 */
export const adresseCanonique = (cible: string): string => {
  if (cible.startsWith('#/') || cible === '#') return ecrireRoute(lireFragment(cible));
  if (/^https?:\/\//.test(cible)) {
    try {
      const u = new URL(cible);
      if (typeof window !== 'undefined' && u.origin === window.location.origin) {
        return u.hash.startsWith('#/') ? adresseCanonique(u.hash) : `${u.pathname}${u.search}`;
      }
    } catch { /* adresse illisible : rendue telle quelle */ }
    return cible;
  }
  return cible;
};

/** Adresse courante de la barre (forme sans `#`, ancien fragment converti). */
export const adresseCourante = (): string => {
  if (typeof window === 'undefined') return '/';
  const { hash, pathname, search } = window.location;
  if (hash.startsWith('#/')) return adresseCanonique(hash);
  return `${pathname}${search}`;
};

/** Route de l'adresse courante. */
export const routeCourante = (): RouteApp => lireRoute(adresseCourante());

// ---------------------------------------------------------------------------
// Garde unique des changements non enregistres (doc 20 section 2.4) :
// formulaires et actions s'y inscrivent par useGardeSortie(modifie). Elle
// couvre la navigation interne (menu, liens, boutons Retour), le bouton
// precedent du navigateur (popstate : l'adresse est remise puis la
// confirmation demandee) et la fermeture ou le rechargement (beforeunload).

const gardes = new Set<symbol>();
const EVENEMENT_ROUTE = 'sigtb:route';

export const QUITTER_SANS_ENREGISTRER = 'Quitter sans enregistrer ? Les modifications seront perdues.';

type Demandeur = (message: string) => Promise<boolean>;
let demandeur: Demandeur | null = null;

/** Branche la boite de confirmation commune (hote monte par l'application). */
export const brancherConfirmationSortie = (d: Demandeur | null) => { demandeur = d; };

const confirmerSortie = (): Promise<boolean> => (demandeur ? demandeur(QUITTER_SANS_ENREGISTRER) : Promise.resolve(true));

export const gardeActive = () => gardes.size > 0;

const avertirFermeture = (e: BeforeUnloadEvent) => {
  if (gardes.size === 0) return;
  e.preventDefault();
  e.returnValue = '';
};

/** Inscrit la page courante aupres de la garde tant que `modifie` est vrai. */
export const useGardeSortie = (modifie: boolean) => {
  useEffect(() => {
    if (!modifie) return undefined;
    const cle = Symbol('garde');
    gardes.add(cle);
    return () => { gardes.delete(cle); };
  }, [modifie]);
};

let adresseAffichee = '';
let passerGarde = false;
let installe = false;

const signaler = () => {
  adresseAffichee = adresseCourante();
  window.dispatchEvent(new Event(EVENEMENT_ROUTE));
};

const ecrireHistorique = (adresse: string, remplacer: boolean) => {
  if (remplacer) window.history.replaceState(window.history.state, '', adresse);
  else window.history.pushState(null, '', adresse);
  signaler();
};

/** Chemin de l'interface (lien interceptable) : ni API ni fichier statique. */
const estCheminInterface = (chemin: string) => {
  if (estPrefixeReserve(chemin)) return false;
  const dernier = chemin.split('/').filter(Boolean).pop() ?? '';
  return !dernier.includes('.');
};

/**
 * Ecouteurs globaux, poses une fois : retour du navigateur, ancien fragment
 * pose par le code ou un lien (`window.location.hash = '#/...'`), liens
 * `<a href>` internes (sans rechargement), fermeture avec saisie en cours.
 */
export const installerRouteur = () => {
  if (installe || typeof window === 'undefined') return;
  installe = true;
  // Ancienne adresse a l'ouverture (favori, courriel du serveur) : remplacee.
  if (window.location.hash.startsWith('#/')) window.history.replaceState(window.history.state, '', adresseCourante());
  adresseAffichee = adresseCourante();
  window.addEventListener('beforeunload', avertirFermeture);
  window.addEventListener('popstate', () => {
    if (passerGarde) { passerGarde = false; signaler(); return; }
    if (gardes.size === 0) { signaler(); return; }
    // Bouton precedent avec saisie en cours : l'adresse quittee est remise,
    // puis la confirmation decide.
    window.history.pushState(null, '', adresseAffichee);
    void confirmerSortie().then((ok) => {
      if (!ok) return;
      gardes.clear();
      passerGarde = true;
      window.history.back();
    });
  });
  window.addEventListener('hashchange', () => {
    if (!window.location.hash.startsWith('#/')) return;
    window.history.replaceState(window.history.state, '', adresseCourante());
    signaler();
  });
  document.addEventListener('click', (e) => {
    if (e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey) return;
    const lien = (e.target as Element | null)?.closest?.('a[href]') as HTMLAnchorElement | null;
    if (!lien || (lien.target && lien.target !== '_self') || lien.hasAttribute('download')) return;
    const brut = lien.getAttribute('href') ?? '';
    if (brut.startsWith('#/')) { e.preventDefault(); naviguer(brut); return; }
    if (brut.startsWith('#')) return;
    let url: URL;
    try { url = new URL(lien.href); } catch { return; }
    if (url.origin !== window.location.origin || !estCheminInterface(url.pathname)) return;
    e.preventDefault();
    naviguer(url.hash.startsWith('#/') ? url.hash : `${url.pathname}${url.search}`);
  });
};

/**
 * Ouvre une route. `remplacer` remplace l'entree courante de l'historique
 * (filtres d'une liste, retour apres enregistrement) au lieu d'en ajouter une.
 * `forcer` passe la garde des changements non enregistres (apres un
 * enregistrement reussi). Les deux formes d'adresse sont acceptees.
 */
export const naviguer = (cible: string | CibleRoute, { remplacer = false, forcer = false }: { remplacer?: boolean; forcer?: boolean } = {}) => {
  const adresse = typeof cible === 'string' ? adresseCanonique(cible) : ecrireRoute(cible);
  if (/^https?:\/\//.test(adresse)) { window.location.assign(adresse); return; }
  if (adresse === adresseCourante() && !window.location.hash.startsWith('#/')) return;
  if (forcer || gardes.size === 0) {
    if (forcer) gardes.clear();
    ecrireHistorique(adresse, remplacer);
    return;
  }
  void confirmerSortie().then((ok) => {
    if (!ok) return;
    gardes.clear();
    ecrireHistorique(adresse, remplacer);
  });
};

/** Route courante, mise a jour a chaque navigation (retour du navigateur compris). */
export const useRoute = (): RouteApp => {
  const [route, setRoute] = useState(routeCourante);
  useEffect(() => {
    installerRouteur();
    const suivre = () => setRoute((avant) => {
      const apres = routeCourante();
      return JSON.stringify(avant) === JSON.stringify(apres) ? avant : apres;
    });
    window.addEventListener(EVENEMENT_ROUTE, suivre);
    suivre();
    return () => window.removeEventListener(EVENEMENT_ROUTE, suivre);
  }, []);
  return route;
};

// Derniers filtres de chaque liste pendant la session : « retour a la liste »
// et le menu rouvrent la liste telle qu'elle a ete laissee.
const requetesListes = new Map<string, Record<string, string>>();

export const memoriserRequeteListe = (vue: string, requete: Record<string, string>) => {
  requetesListes.set(vue, { ...requete });
};

export const routeListe = (vue: string): string =>
  ecrireRoute({ vue, mode: 'liste', requete: requetesListes.get(vue) ?? {} });

export const routeDetail = (vue: string, id: string, onglet?: string): string =>
  ecrireRoute({ vue, mode: 'detail', id, requete: onglet ? { onglet } : {} });

export const routeModifier = (vue: string, id: string): string => ecrireRoute({ vue, mode: 'modifier', id });

export const routeNouveau = (vue: string): string => ecrireRoute({ vue, mode: 'nouveau' });

export const routeAction = (vue: string, id: string, action: string): string => ecrireRoute({ vue, mode: 'action', id, action });

// Message de confirmation affiche par la page suivante (apres creation,
// modification ou action), une seule fois.
let annonce = '';
export const poserAnnonce = (message: string) => { annonce = message; };
/** Lecture sans effacement (rendus repetes du mode strict) ; effacerAnnonce apres l'affichage. */
export const lireAnnonce = (): string => annonce;
export const effacerAnnonce = () => { annonce = ''; };
export const prendreAnnonce = (): string => { const m = annonce; effacerAnnonce(); return m; };
