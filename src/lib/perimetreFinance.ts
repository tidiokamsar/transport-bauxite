// Perimetre site des pieces financieres (D-225) : un compte affecte a un
// site (profiles.site_id) ou borne par des affectations
// (profiles.perimetre_affecte) ne lit que les pieces rattachees a un site
// permis. La RLS du serveur fait foi ; ce texte explique seulement a
// l'utilisateur pourquoi une liste peut etre vide ou incomplete.

export interface ProfilPerimetre {
  site_id: string | null;
  perimetre_affecte?: boolean | null;
}

export const perimetreBorne = (profil: ProfilPerimetre | null | undefined): boolean =>
  !!profil && (profil.site_id !== null || profil.perimetre_affecte === true);

export const MENTION_PERIMETRE_FINANCE =
  'Votre compte est limité à son site : les pièces des autres sites, et celles qui ne sont rattachées à aucun site (facture sans réconciliation de site, facture de clause), ne sont pas affichées.';

/** Factures Neemba : camions communs a tous les sites, aucun rattachement fiable (D-225). */
export const MENTION_PERIMETRE_NEEMBA =
  'Votre compte est limité à son site : les factures Neemba ne sont rattachées à aucun site (les camions servent tous les sites) et sont réservées aux comptes sans site.';

/** Detail d'un etat vide, complete de la mention de perimetre pour un compte borne. */
export const detailVidePerimetre = (detail: string, borne: boolean, mention: string = MENTION_PERIMETRE_FINANCE): string =>
  (borne ? `${detail} ${mention}` : detail);
