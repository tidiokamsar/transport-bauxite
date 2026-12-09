// Classes des tableaux de la charte (refonte visuelle, D-222 proposee),
// partagees par PageListe, Relation et les ecrans qui les reprennent :
// en-tete fixe au defilement, libelles de colonnes en petites capitales,
// lignes alternees, chiffres a chasse fixe. Hors du fichier composant
// (rafraichissement rapide de Vite).

/** Conteneur defilant : l'en-tete reste visible (sticky) dans la hauteur bornee. */
export const CONTENEUR_TABLEAU = 'max-h-[70vh] overflow-auto rounded-lg border border-bordure';
/** Conteneur sans hauteur bornee (tableaux courts d'une fiche). */
export const CONTENEUR_TABLEAU_LIBRE = 'overflow-x-auto rounded-lg border border-bordure';
export const TABLEAU = 'w-full border-separate border-spacing-0 text-sm tabular-nums';
/** Cellule d'en-tete : collee en haut du conteneur. */
export const ENTETE_COLONNE = 'sticky top-0 z-10 border-b border-bordure bg-surface-2 px-3 py-2.5 text-left text-xs font-semibold uppercase tracking-wide text-texte-2';
/** Ligne de corps : alternance et survol. */
export const LIGNE_TABLEAU = 'even:bg-surface-2/70 hover:bg-action-doux/70';
export const CELLULE = 'border-b border-bordure/70 px-3 py-2.5 align-middle text-texte [tr:last-child>&]:border-b-0';
/** Densite compacte d'un tableau (D-252, choix de l'utilisateur) : cellules resserrees. */
export const TABLEAU_COMPACT = '[&_td]:py-1 [&_th]:py-1.5';

/** Ligne ouvrable a la souris et au clavier (Entree ou Espace), avec anneau de focus. */
export const LIGNE_OUVRABLE = 'cursor-pointer focus:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-action';
export const ligneOuvrable = (ouvrir: () => void) => ({
  onClick: ouvrir,
  tabIndex: 0,
  onKeyDown: (e: { key: string; target: EventTarget | null; currentTarget: EventTarget | null; preventDefault: () => void }) => {
    if (e.target !== e.currentTarget) return;
    if (e.key === 'Enter' || e.key === ' ') { e.preventDefault(); ouvrir(); }
  },
});
