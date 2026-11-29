// Carte des evenements (D-242, lot M9) : fonctions pures (sans React ni
// client Supabase), testees par vitest. Une position affichee est TOUJOURS
// celle de l'heure de la declaration (declaration terrain, ou derniere
// position GPS anterieure a la declaration d'une immobilisation, calculee par
// le serveur dans v_carte_immobilisations) ; jamais une position en direct,
// jamais une position estimee. Sans position : liste a part.

export type Categorie = 'panne' | 'pneu' | 'accident' | 'securite' | 'arret' | 'aide' | 'autre' | 'immobilisation';

/** Types d'evenements terrain portes sur la carte (D-159, D-216, D-231, D-234, D-215). */
export const CATEGORIE_DU_TYPE: Record<string, Categorie> = {
  panne: 'panne', probleme_freinage: 'panne', probleme_direction: 'panne', probleme_electrique: 'panne',
  probleme_moteur: 'panne', fuite: 'panne', immobilisation_signalee: 'panne', immobilisation_debut: 'panne',
  probleme_pneumatique: 'pneu',
  accident: 'accident',
  anomalie_securite: 'securite',
  arret_debut: 'arret',
  demande_assistance: 'aide',
  anomalie: 'autre', probleme_chargement: 'autre',
};
export const TYPES_CARTE = Object.keys(CATEGORIE_DU_TYPE);

/** Legende : libelle et couleur du marqueur (couleurs fixes de la carte, comme COULEURS_DEFAUT). */
export const CATEGORIES: Record<Categorie, { libelle: string; couleur: string }> = {
  panne: { libelle: 'Panne', couleur: '#dc2626' },
  pneu: { libelle: 'Pneu', couleur: '#ea580c' },
  accident: { libelle: 'Accident', couleur: '#7f1d1d' },
  securite: { libelle: 'Sécurité', couleur: '#9333ea' },
  arret: { libelle: 'Arrêt', couleur: '#2563eb' },
  aide: { libelle: 'Demande d\'aide', couleur: '#db2777' },
  autre: { libelle: 'Autre anomalie', couleur: '#64748b' },
  immobilisation: { libelle: 'Immobilisation ouverte', couleur: '#111827' },
};

export const STATUTS_EVENEMENT: Record<string, string> = {
  a_qualifier: 'À qualifier', qualifie: 'Qualifié', rattache: 'Rattaché', non_requise: 'Information',
  rejete: 'Rejeté', doublon: 'Doublon', ouverte: 'Immobilisation ouverte',
};

export const CAUSES_IMMOBILISATION: Record<string, string> = {
  panne: 'panne', maintenance_planifiee: 'maintenance planifiée', pneumatique: 'pneumatique', accident: 'accident',
  attente_piece: 'attente de pièce', autre: 'autre cause',
};

export interface EvenementCarte {
  id: string;
  type: string;
  type_libelle: string;
  statut: string;
  vehicle_id: string | null;
  immatriculation: string | null;
  site_id: string | null;
  site_nom: string | null;
  description: string | null;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  position_capture_le: string | null;
  position_fournie: boolean;
  capture_le: string | null;
  recu_le: string;
  objet_type: string | null;
  objet_id: string | null;
}

export interface ImmobilisationCarte {
  id: string;
  vehicle_id: string;
  immatriculation: string | null;
  site_id: string | null;
  site_nom: string | null;
  cause: string;
  description: string;
  statut: string;
  debut: string;
  declare_le: string;
  evenement_id: string | null;
  evenement_statut: string | null;
  position_source: 'declaration' | 'gps' | null;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  position_capture_le: string | null;
  position_qualite: string | null;
  position_masquee: boolean;
}

export interface DefautCarte {
  id: string;
  vehicle_id: string;
  libelle: string;
  bloquant: boolean;
  dernier_constat_le: string;
  nb_constats: number;
  immobilisation_id: string | null;
  immatriculation?: string | null;
}

export interface PointCarte {
  cle: string;
  nature: 'evenement' | 'immobilisation';
  id: string;
  categorie: Categorie;
  libelle: string;
  statut: string;
  vehicle_id: string | null;
  immatriculation: string | null;
  site_id: string | null;
  site_nom: string | null;
  description: string | null;
  /** Heure du fait (capture de la declaration, ou declaration de l'immobilisation). */
  fait_le: string | null;
  latitude: number | null;
  longitude: number | null;
  precision_m: number | null;
  position_capture_le: string | null;
  /** Origine de la position : declaration terrain ou GPS anterieur a la declaration. */
  origine_position: 'declaration' | 'gps' | null;
  /** Position jointe mais masquee (D-151), a distinguer d'une absence. */
  position_masquee: boolean;
}

/** Statut affiche : un evenement rattache a un objet metier est « rattache ». */
export const statutEvenement = (e: Pick<EvenementCarte, 'statut' | 'objet_type'>): string =>
  e.objet_type && e.statut === 'qualifie' ? 'rattache' : e.statut;

export const pointDEvenement = (e: EvenementCarte): PointCarte | null => {
  const categorie = CATEGORIE_DU_TYPE[e.type];
  if (!categorie) return null;
  const avecPosition = e.latitude !== null && e.longitude !== null;
  return {
    cle: `e:${e.id}`, nature: 'evenement', id: e.id, categorie, libelle: e.type_libelle, statut: statutEvenement(e),
    vehicle_id: e.vehicle_id, immatriculation: e.immatriculation, site_id: e.site_id, site_nom: e.site_nom, description: e.description,
    fait_le: e.capture_le, latitude: avecPosition ? e.latitude : null, longitude: avecPosition ? e.longitude : null,
    precision_m: e.precision_m, position_capture_le: avecPosition ? e.position_capture_le : null,
    origine_position: avecPosition ? 'declaration' : null, position_masquee: e.position_fournie && !avecPosition,
  };
};

export const pointDImmobilisation = (i: ImmobilisationCarte): PointCarte => {
  const avecPosition = i.latitude !== null && i.longitude !== null;
  return {
    cle: `i:${i.id}`, nature: 'immobilisation', id: i.id, categorie: 'immobilisation',
    libelle: `Immobilisation : ${CAUSES_IMMOBILISATION[i.cause] ?? i.cause}`, statut: i.statut,
    vehicle_id: i.vehicle_id, immatriculation: i.immatriculation, site_id: i.site_id, site_nom: i.site_nom, description: i.description,
    fait_le: i.declare_le, latitude: avecPosition ? i.latitude : null, longitude: avecPosition ? i.longitude : null,
    precision_m: i.precision_m, position_capture_le: avecPosition ? i.position_capture_le : null,
    origine_position: avecPosition ? i.position_source : null, position_masquee: i.position_masquee,
  };
};

/**
 * Evenements et immobilisations reunis. Une declaration deja rattachee a une
 * immobilisation affichee n'est pas dessinee deux fois : l'immobilisation la
 * represente (meme position d'origine).
 */
export const assemblerPoints = (evenements: EvenementCarte[], immobilisations: ImmobilisationCarte[]): PointCarte[] => {
  const immos = new Set(immobilisations.map((i) => i.id));
  const pts = evenements
    .filter((e) => !(e.objet_type === 'immobilisation' && e.objet_id && immos.has(e.objet_id)))
    .map(pointDEvenement)
    .filter((p): p is PointCarte => p !== null);
  return [...pts, ...immobilisations.map(pointDImmobilisation)];
};

export const aPosition = (p: PointCarte): p is PointCarte & { latitude: number; longitude: number } =>
  p.latitude !== null && p.longitude !== null;

export interface FiltresCarte { categorie: string; statut: string; site: string; camion: string }

export const filtrerPoints = (points: PointCarte[], f: FiltresCarte): PointCarte[] => points.filter((p) =>
  (!f.categorie || p.categorie === f.categorie)
  && (!f.statut || p.statut === f.statut)
  && (!f.site || p.site_id === f.site)
  && (!f.camion || p.vehicle_id === f.camion));

/** Debut de la periode (heures en arriere depuis `maintenant`). */
export const debutPeriode = (heures: number, maintenant: Date): string => new Date(maintenant.getTime() - heures * 3600_000).toISOString();

/** Age en secondes de l'heure de capture ; null si inconnue (jamais « maintenant » par defaut). */
export const ageSecondes = (iso: string | null, maintenant: Date): number | null =>
  iso ? Math.max(0, Math.round((maintenant.getTime() - new Date(iso).getTime()) / 1000)) : null;

/** Libelle de l'origine de la position : jamais « en direct ». */
export const libelleOrigine = (p: PointCarte): string => {
  if (p.origine_position === 'declaration') return 'Position à l\'heure de la déclaration (jointe par la source)';
  if (p.origine_position === 'gps') return 'Position à l\'heure de la déclaration (dernier point GPS du camion avant la déclaration)';
  if (p.position_masquee) return 'Position non visible avec vos droits (D-151)';
  return 'Aucune position à l\'heure de la déclaration ; aucune position n\'est estimée';
};

/** Defauts ouverts regroupes par camion. */
export const defautsParCamion = (defauts: DefautCarte[]): Map<string, DefautCarte[]> => {
  const m = new Map<string, DefautCarte[]>();
  for (const d of defauts) m.set(d.vehicle_id, [...(m.get(d.vehicle_id) ?? []), d]);
  return m;
};
