/**
 * Etat du reseau affiche dans l'en-tete (refonte visuelle, D-222 proposee).
 * Sources : `navigator.onLine` et l'etat de la file hors ligne (le voyant suit
 * la file reelle, D-154) ; « lent » seulement si le navigateur l'expose
 * (Network Information API : effectiveType ou saveData), sinon rien n'est
 * suppose. Fonction pure, testee.
 */

export type NiveauReseau = 'en_ligne' | 'lent' | 'file' | 'hors_ligne';

export interface EntreeReseau {
  enLigne: boolean;
  /** Saisies non confirmees par le serveur sur ce poste. */
  fileActive: boolean;
  /** navigator.connection.effectiveType, si expose. */
  typeEffectif?: string | null;
  /** navigator.connection.saveData, si expose. */
  economieDonnees?: boolean | null;
}

export interface EtatReseauAffiche {
  niveau: NiveauReseau;
  libelle: string;
  detail: string;
}

const LENTS = new Set(['slow-2g', '2g']);

export function etatReseau(e: EntreeReseau): EtatReseauAffiche {
  if (!e.enLigne) {
    return { niveau: 'hors_ligne', libelle: 'Hors connexion', detail: 'Aucune connexion au serveur : les données affichées ne sont pas actualisées.' };
  }
  if (e.fileActive) {
    return { niveau: 'file', libelle: 'Envoi en attente', detail: 'Des saisies de ce poste ne sont pas encore confirmées par le serveur.' };
  }
  if ((e.typeEffectif && LENTS.has(e.typeEffectif)) || e.economieDonnees) {
    return {
      niveau: 'lent',
      libelle: 'Réseau lent',
      detail: `Réseau lent signalé par le navigateur${e.typeEffectif ? ` (${e.typeEffectif})` : ''}${e.economieDonnees ? ', économie de données active' : ''} : les écrans peuvent mettre du temps à se charger.`,
    };
  }
  return { niveau: 'en_ligne', libelle: 'En ligne', detail: 'Connecté au serveur ; aucune saisie en attente sur ce poste.' };
}
