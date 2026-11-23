import { useEffect, useState } from 'react';
import { offlineManager } from '../../lib/offline';
import { motifConnexionRequise } from '../../lib/connexionRequise';
import { copiesLecture, estCopiable, type CopieLecture } from '../../lib/copiesLecture';

// Crochets communs de l'etat hors connexion (lot T6) : une seule source,
// la file hors ligne (evenements `online` / `offline` du navigateur).

/** Vrai tant que le navigateur annonce une connexion. */
export function useEnLigne(): boolean {
  const [enLigne, setEnLigne] = useState(() => !offlineManager.estHorsLigne());
  useEffect(() => offlineManager.onConnectionChange((etat) => setEnLigne(etat.enLigne)), []);
  return enLigne;
}

/**
 * Motif « Necessite une connexion » (T6-06), ou null si l'action est possible.
 * `fonctionHorsLigne` : fonction de la liste blanche que l'action met en file
 * hors connexion (`saisirHorsLigne`) ; sans elle, l'action exige le reseau.
 */
export function useNecessiteConnexion(fonctionHorsLigne?: string): string | null {
  const enLigne = useEnLigne();
  return motifConnexionRequise(enLigne, fonctionHorsLigne, (f) => offlineManager.estAutorisee(f));
}

/**
 * Copie de lecture d'une liste (T6-05) : enregistre la derniere liste lue en
 * ligne et, hors connexion tant que la liste n'a pas pu etre lue, renvoie la
 * copie du compte avec son heure. Null en ligne, pour une liste non copiable,
 * ou sans copie sur ce poste.
 */
export function useCopieLecture<T>(vue: string, lignes: T[] | null | undefined): CopieLecture<T> | null {
  const enLigne = useEnLigne();
  const [copie, setCopie] = useState<CopieLecture<T> | null>(null);
  const copiable = estCopiable(vue);

  useEffect(() => {
    if (!copiable || !enLigne || !lignes) return;
    void copiesLecture.enregistrer(offlineManager.diagnostic().compte, vue, lignes);
  }, [copiable, enLigne, lignes, vue]);

  const besoin = copiable && !enLigne && !lignes;
  useEffect(() => {
    if (!besoin) { setCopie(null); return undefined; }
    let actif = true;
    void copiesLecture.lire<T>(offlineManager.diagnostic().compte, vue).then((c) => { if (actif) setCopie(c); });
    return () => { actif = false; };
  }, [besoin, vue]);

  return besoin ? copie : null;
}
