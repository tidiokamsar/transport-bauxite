import { useEffect, useMemo, useState } from 'react';
import { useAuth } from '../../contexts/AuthContext';
import { offlineManager } from '../../lib/offline';
import { motifConnexionRequise } from '../../lib/connexionRequise';
import { copiesLecture, estCopiable, type BorneCopie, type CopieLecture } from '../../lib/copiesLecture';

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

/** Contexte d'une liste copiee (D-210) : cle de la copie et libelle affiche avec elle. */
export interface ContexteCopie { cle: string; libelle: string }

/**
 * Copie de lecture d'une liste (T6-05, D-210) : enregistre la derniere liste
 * lue en ligne et, hors connexion tant que la liste n'a pas pu etre lue,
 * renvoie la copie du compte avec son heure. Bornee au perimetre site du
 * profil (site, ou « global ») et au contexte de la liste s'il y en a un.
 * Null en ligne, pour une liste non copiable, profil non lu, ou sans copie
 * sur ce poste.
 */
export function useCopieLecture<T>(vue: string, lignes: T[] | null | undefined, contexte?: ContexteCopie): CopieLecture<T> | null {
  const enLigne = useEnLigne();
  const { profile } = useAuth();
  const [copie, setCopie] = useState<CopieLecture<T> | null>(null);
  const copiable = estCopiable(vue);
  // Perimetre du profil lu ; sans profil (demarrage hors ligne), dernier perimetre memorise du compte (M-1).
  const perimetreProfil = profile ? (profile.site_id ?? 'global') : null;
  const [perimetreMemorise, setPerimetreMemorise] = useState<string | null>(null);
  useEffect(() => {
    const compte = offlineManager.diagnostic().compte;
    if (perimetreProfil) { void copiesLecture.memoriserPerimetre(compte, perimetreProfil); return undefined; }
    let actif = true;
    void copiesLecture.perimetreMemorise(compte).then((p) => { if (actif) setPerimetreMemorise(p); });
    return () => { actif = false; };
  }, [perimetreProfil]);
  const perimetre = perimetreProfil ?? perimetreMemorise;
  const cleContexte = contexte?.cle;
  const libelleContexte = contexte?.libelle;
  const borne = useMemo<BorneCopie | null>(
    () => (perimetre ? { perimetre, contexte: cleContexte, libelleContexte } : null),
    [perimetre, cleContexte, libelleContexte],
  );

  useEffect(() => {
    // Ecriture seulement avec le profil lu : une copie n'est jamais rangee sous un perimetre memorise.
    if (!copiable || !enLigne || !lignes || !borne || !perimetreProfil) return;
    void copiesLecture.enregistrer(offlineManager.diagnostic().compte, vue, lignes, borne);
  }, [copiable, enLigne, lignes, vue, borne, perimetreProfil]);

  const besoin = copiable && !enLigne && !lignes && !!borne;
  useEffect(() => {
    if (!besoin || !borne) { setCopie(null); return undefined; }
    let actif = true;
    void copiesLecture.lire<T>(offlineManager.diagnostic().compte, vue, borne).then((c) => { if (actif) setCopie(c); });
    return () => { actif = false; };
  }, [besoin, vue, borne]);

  return besoin ? copie : null;
}
