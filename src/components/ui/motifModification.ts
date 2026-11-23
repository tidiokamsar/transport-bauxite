// Motif d'une modification de referentiel deja enregistre (lot T2, D-195
// proposee) : exige par la fonction serveur, saisi par ui/SectionMotif.

export const ERREUR_MOTIF_MODIFICATION = 'Motif de la modification obligatoire (conservé au journal).';

/** Erreur a afficher quand un enregistrement existant est modifie sans motif. */
export const erreurMotif = (modification: boolean, motif: string) =>
  (modification && !motif.trim() ? [ERREUR_MOTIF_MODIFICATION] : []);
