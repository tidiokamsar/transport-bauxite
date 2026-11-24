// Cycles et files d'attente (lot 12, D-162) : types des fonctions serveur
// `indicateurs_cycles`, `cycles_rotations` et `files_attente`, libelles des
// natures, formats et lignes d'export. Aucun calcul de duree ici : tout vient
// du serveur ; une valeur absente reste « inconnue », jamais estimee.

export type NatureCycle =
  | 'observee_gps' | 'declaree' | 'validee' | 'detectee' | 'ticket_cbg' | 'calculee' | 'inconnue' | 'masquee';

export const LIBELLES_NATURE: Record<string, string> = {
  observee_gps: 'Observée GPS',
  declaree: 'Déclarée',
  validee: 'Validée',
  detectee: 'Détectée',
  ticket_cbg: 'Ticket CBG',
  calculee: 'Calculée (sources différentes)',
  inconnue: 'Inconnue (sans source)',
  masquee: 'Masquée (positions non autorisées, D-151)',
};

export type Dimension = 'global' | 'camion' | 'chauffeur' | 'shift' | 'site' | 'point_chargement' | 'destination';

export const DIMENSIONS: { id: Dimension; libelle: string }[] = [
  { id: 'global', libelle: 'Ensemble' },
  { id: 'camion', libelle: 'Camion' },
  { id: 'chauffeur', libelle: 'Chauffeur' },
  { id: 'shift', libelle: 'Shift' },
  { id: 'site', libelle: 'Site de départ' },
  { id: 'point_chargement', libelle: 'Point de chargement' },
  { id: 'destination', libelle: 'Destination' },
];

export interface IndicateurCycle {
  dimension: Dimension;
  cle: string;
  libelle: string | null;
  indicateur: string;
  indicateur_libelle: string;
  ordre: number;
  definition: string;
  formule: string;
  source: string;
  unite: string;
  rotations: number;
  couvertes: number;
  fiabilite_pct: number | null;
  couvertes_gps: number;
  couvertes_declarees: number;
  couvertes_calculees: number;
  moyenne: number | null;
  mediane: number | null;
  minimum: number | null;
  maximum: number | null;
  periode_debut: string;
  periode_fin: string;
  calcule_le: string;
}

export interface Borne { le: string | null; nature: string | null }

export interface RotationCycle {
  trip_id: string;
  reference: string;
  planned_date: string;
  etat: string;
  immatriculation: string | null;
  chauffeur_nom: string | null;
  shift_nom: string | null;
  site_nom: string | null;
  destination_nom: string | null;
  point_chargement: string | null;
  bornes: Record<string, Borne>;
  affectation_s: number | null; affectation_nature: string;
  approche_s: number | null; approche_nature: string;
  attente_chargement_s: number | null; attente_chargement_nature: string;
  chargement_s: number | null; chargement_nature: string;
  transport_s: number | null; transport_nature: string;
  attente_dechargement_s: number | null; attente_dechargement_nature: string;
  dechargement_s: number | null; dechargement_nature: string;
  retour_s: number | null; retour_nature: string;
  rotation_s: number | null; rotation_nature: string;
  cycle_s: number | null; cycle_nature: string;
  km_vide: number | null; km_vide_complet: boolean | null;
  phases_connues: number;
  positions_visibles: boolean;
  calcule_le: string;
}

export interface FileAttente {
  zone_id: string;
  zone_code: string;
  zone_libelle: string;
  zone_type: string;
  site_id: string | null;
  site_nom: string | null;
  capacite: number | null;
  unite_capacite: string | null;
  presents: number;
  presents_sans_position_recente: number;
  saturation_pct: number | null;
  attente_max_s: number | null;
  attente_moyenne_s: number | null;
  camions: { vehicle_id: string; immatriculation: string; entree_le: string; sans_position_recente: boolean }[] | null;
  camions_actifs_site: number;
  camions_suivis_site: number;
  fiabilite_pct: number | null;
  instant: string;
  source: string;
  positions_visibles: boolean;
  calcule_le: string;
}

/** Phases d'une rotation, dans l'ordre du cycle (colonnes de `cycles_rotations`). D-231 : AT_LOADING = arrivée au chargement ; mise en place = affectation -> arrivée ; route à vide = livraison précédente (ou affectation) -> arrivée. */
export const PHASES_ROTATION: { cle: string; libelle: string }[] = [
  { cle: 'affectation', libelle: 'Mise en place' },
  { cle: 'approche', libelle: 'Route à vide' },
  { cle: 'attente_chargement', libelle: 'Attente chargement' },
  { cle: 'chargement', libelle: 'Chargement' },
  { cle: 'transport', libelle: 'Transport chargé' },
  { cle: 'attente_dechargement', libelle: 'Attente destination' },
  { cle: 'dechargement', libelle: 'Déchargement' },
  { cle: 'retour', libelle: 'Retour' },
  { cle: 'cycle', libelle: 'Cycle' },
];

export const LIBELLES_ZONE_FILE: Record<string, string> = {
  zone_attente: 'Zone d\'attente',
  point_chargement: 'Point de chargement',
  depot_reception: 'Réception',
  pont_bascule: 'Pont-bascule',
};

const nombre = (v: number, decimales: number) =>
  v.toLocaleString('fr-FR', { minimumFractionDigits: decimales, maximumFractionDigits: decimales });

/** Duree en secondes affichee en minutes ; null = inconnue (jamais 0 par defaut). */
export const formaterDureeCycle = (s: number | null | undefined): string =>
  s === null || s === undefined ? 'inconnue' : `${nombre(s / 60, s % 60 === 0 ? 0 : 1)} min`;

/** Valeur d'un indicateur dans son unite ; null = sans donnees. */
export const formaterValeur = (v: number | null | undefined, unite: string): string =>
  v === null || v === undefined ? 'sans données' : `${nombre(Number(v), 1)} ${unite}`;

/** Duree d'une rotation pour une phase et sa nature. */
export const phaseDe = (r: RotationCycle, cle: string): { s: number | null; nature: string } => {
  const x = r as unknown as Record<string, number | string | null>;
  return { s: (x[`${cle}_s`] as number | null) ?? null, nature: (x[`${cle}_nature`] as string) ?? 'inconnue' };
};

/** Lignes d'export des indicateurs : chaque ligne porte definition, formule, source, unite, periode, fiabilite et heure. */
export const lignesExportIndicateurs = (lignes: IndicateurCycle[]): Record<string, unknown>[] => lignes.map((l) => ({
  dimension: l.dimension,
  valeur_dimension: l.libelle ?? l.cle,
  indicateur: l.indicateur_libelle,
  unite: l.unite,
  moyenne: l.moyenne ?? '',
  mediane: l.mediane ?? '',
  minimum: l.minimum ?? '',
  maximum: l.maximum ?? '',
  rotations: l.rotations,
  couvertes: l.couvertes,
  fiabilite_pct: l.fiabilite_pct ?? '',
  couvertes_gps: l.couvertes_gps,
  couvertes_declarees: l.couvertes_declarees,
  couvertes_calculees: l.couvertes_calculees,
  definition: l.definition,
  formule: l.formule,
  source: l.source,
  periode: `${l.periode_debut} au ${l.periode_fin}`,
  calcule_le: l.calcule_le,
}));

/** Lignes d'export des rotations : duree en minutes (vide si inconnue) et nature de chaque phase. */
export const lignesExportRotations = (lignes: RotationCycle[]): Record<string, unknown>[] => lignes.map((r) => {
  const sortie: Record<string, unknown> = {
    reference: r.reference, date: r.planned_date, etat: r.etat, camion: r.immatriculation ?? '', chauffeur: r.chauffeur_nom ?? '',
    shift: r.shift_nom ?? '', site: r.site_nom ?? '', destination: r.destination_nom ?? '', point_chargement: r.point_chargement ?? '',
  };
  for (const p of PHASES_ROTATION) {
    const { s, nature } = phaseDe(r, p.cle);
    sortie[`${p.cle}_min`] = s === null ? '' : Math.round((s / 60) * 10) / 10;
    sortie[`${p.cle}_nature`] = nature;
  }
  sortie.km_vide_estimes = r.km_vide ?? '';
  sortie.km_vide_complet = r.km_vide_complet === null ? '' : r.km_vide_complet ? 'oui' : 'non (trou GPS)';
  sortie.calcule_le = r.calcule_le;
  return sortie;
});

/** Valeurs d'un indicateur par dimension pour le graphique (moyenne connue seulement). */
export const serieIndicateur = (lignes: IndicateurCycle[], indicateur: string) =>
  lignes.filter((l) => l.indicateur === indicateur && l.moyenne !== null)
    .map((l) => ({ libelle: l.libelle ?? l.cle, valeur: Number(l.moyenne), fiabilite: l.fiabilite_pct, couvertes: l.couvertes, rotations: l.rotations }))
    .sort((a, b) => b.valeur - a.valeur);
