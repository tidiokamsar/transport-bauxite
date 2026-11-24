import { ecrireRoute, lireRoute, routeDetail } from '../ui/routeur';
import { VUE_STOCK, idRouteStock, lireIdRouteStock } from '../Stock/stock';

// Etiquettes QR et lecture des codes (D-219, lot mobile M6). Logique pure,
// sans acces au serveur : contenu du QR imprime, analyse d'un code lu par la
// camera ou saisi a la main, et choix de la recherche a lancer. Aucun code
// n'est invente : un pneu est designe par son code SIGTB (PN-NNNNNN) ou son
// numero de serie, un article par son item_code ; le QR porte l'adresse de
// la fiche dans SIGTB.

/** Identifiant interne de l'ecran Pneus (table src/routes/catalogue.ts, meme valeur que VUE_PNEUS). */
export const VUE_PNEUS_SCAN = 'tires';

export type ObjetScan = 'pneu' | 'article';

/** Format du code SIGTB permanent d'un pneu (PN-NNNNNN). */
export const MOTIF_CODE_PNEU = /^PN-\d{6}$/;

export const LIBELLE_OBJET: Record<ObjetScan, string> = { pneu: 'pneu', article: 'article' };

// ---------------------------------------------------------------- adresses

/** Adresse (chemin) de la fiche d'un pneu. */
export const cheminFichePneu = (id: string) => routeDetail(VUE_PNEUS_SCAN, id);
/** Adresse (chemin) de la fiche d'un article de stock. */
export const cheminFicheArticle = (id: string) => routeDetail(VUE_STOCK, idRouteStock('article', id));

/** Page d'impression des etiquettes des pneus : un pneu, ou la planche (selection). */
export const routeEtiquettesPneus = (pneu?: string) =>
  ecrireRoute({ vue: VUE_PNEUS_SCAN, mode: 'action', id: 'etiquettes', action: 'imprimer', requete: pneu ? { pneu } : {} });
/** Page d'impression des etiquettes des articles : un article, ou la planche (selection). */
export const routeEtiquettesArticles = (article?: string) =>
  ecrireRoute({ vue: VUE_STOCK, mode: 'action', id: 'etiquettes', action: 'imprimer', requete: article ? { article } : {} });

/**
 * Contenu du QR : adresse absolue et stable de la fiche (origine de
 * l'instance qui imprime). Un telephone sans SIGTB ouvert l'ouvre dans le
 * navigateur ; le lecteur de SIGTB en tire l'objet et l'identifiant.
 */
export const contenuQr = (origine: string, objet: ObjetScan, id: string) => {
  if (!id) throw new Error('Identifiant vide : aucune étiquette sans fiche.');
  const base = origine.replace(/\/+$/, '');
  return `${base}${objet === 'pneu' ? cheminFichePneu(id) : cheminFicheArticle(id)}`;
};

// ---------------------------------------------------------------- analyse

export type CodeAnalyse =
  | { type: 'vide' }
  /** Adresse d'une fiche SIGTB : l'identifiant est connu, la fiche s'ouvre directement. */
  | { type: 'fiche'; objet: ObjetScan; id: string }
  /** Code SIGTB d'un pneu (PN-NNNNNN), cherche dans les pneus. */
  | { type: 'code'; objet: ObjetScan; code: string }
  /** Code sans forme reconnaissable : cherche dans l'objet de l'ecran (code-barres fabricant, numero de serie, item_code). */
  | { type: 'texte'; code: string }
  /** Adresse etrangere ou fiche SIGTB d'un autre type : jamais suivie. */
  | { type: 'refuse'; raison: string };

const MOTIF_UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const estAdresse = (t: string) => /^https?:\/\//i.test(t);

/**
 * Analyse un code lu ou saisi. Une adresse n'est jamais suivie telle quelle :
 * seul son chemin est lu, et seulement s'il designe la fiche d'un pneu ou
 * d'un article ; l'application navigue ensuite vers sa propre adresse.
 */
export const analyserCode = (brut: string): CodeAnalyse => {
  const texte = brut.trim();
  if (!texte) return { type: 'vide' };
  if (estAdresse(texte)) {
    let chemin: string;
    try {
      chemin = new URL(texte).pathname;
    } catch {
      return { type: 'refuse', raison: 'Adresse illisible.' };
    }
    const route = lireRoute(chemin);
    if (route.mode === 'detail' && route.id) {
      // Fiche d'un pneu : identifiant UUID nu (les ecrans annexes portent un prefixe engin-, configuration-...).
      if (route.vue === VUE_PNEUS_SCAN && MOTIF_UUID.test(route.id)) return { type: 'fiche', objet: 'pneu', id: route.id.toLowerCase() };
      if (route.vue === VUE_STOCK) {
        const cible = lireIdRouteStock(route.id);
        if (cible?.objet === 'article' && MOTIF_UUID.test(cible.id)) return { type: 'fiche', objet: 'article', id: cible.id.toLowerCase() };
      }
    }
    return { type: 'refuse', raison: 'Ce code n’est pas une étiquette SIGTB de pneu ou d’article.' };
  }
  const code = texte.toUpperCase();
  if (MOTIF_CODE_PNEU.test(code)) return { type: 'code', objet: 'pneu', code };
  return { type: 'texte', code: texte };
};

// ---------------------------------------------------------------- decision

export type PlanScan =
  | { action: 'ouvrir'; objet: ObjetScan; id: string }
  | { action: 'chercher'; objet: ObjetScan; code: string }
  | { action: 'message'; message: string };

/** Ce que fait l'ecran (objet par defaut `contexte`) d'un code analyse. */
export const planifier = (analyse: CodeAnalyse, contexte: ObjetScan): PlanScan => {
  switch (analyse.type) {
    case 'vide': return { action: 'message', message: 'Aucun code lu : visez le QR ou saisissez le code.' };
    case 'refuse': return { action: 'message', message: analyse.raison };
    case 'fiche': return { action: 'ouvrir', objet: analyse.objet, id: analyse.id };
    case 'code': return { action: 'chercher', objet: analyse.objet, code: analyse.code };
    default: return { action: 'chercher', objet: contexte, code: analyse.code };
  }
};

export const messageIntrouvable = (objet: ObjetScan, code: string) =>
  `Aucun ${LIBELLE_OBJET[objet]} avec ce code : « ${code} » (dans votre périmètre).`;

// ---------------------------------------------------------------- correspondance

/**
 * Ligne dont l'un des champs vaut exactement le code (casse ignoree), dans
 * l'ordre de priorite des champs. Verification cote client du resultat du
 * serveur : jamais de « premiere ligne » prise au hasard.
 */
export const choisirCorrespondance = <T extends { id: string }>(lignes: readonly T[], code: string, champs: readonly (keyof T)[]): T | null => {
  const c = code.trim().toUpperCase();
  if (!c) return null;
  for (const champ of champs) {
    const trouve = lignes.find((l) => {
      const v = l[champ];
      return typeof v === 'string' && v.trim().toUpperCase() === c;
    });
    if (trouve) return trouve;
  }
  return null;
};
