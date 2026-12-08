import type { TeintePuce } from '../ui/Panneau';

// Registre des appareils (D-152) : tablettes, boitiers GPS, traceurs et
// capteurs herites. Lecture par la vue `v_appareils` (droits de l'appelant,
// sans aucune colonne secrete) ; ecriture par les fonctions serveur seules.

export const VUE_APPAREILS = 'appareils';

export type StatutAppareil = 'en_attente' | 'actif' | 'suspendu' | 'revoque' | 'remplace';
export type TypeAppareil = 'tablette' | 'boitier_gps' | 'traceur' | 'capteur';

export interface Appareil {
  id: string;
  identifiant_materiel: string;
  type_appareil: TypeAppareil;
  device_type: string | null;
  manufacturer: string | null;
  model: string | null;
  numero_serie: string | null;
  version_android: string | null;
  version_application: string | null;
  site_id: string | null;
  site_nom: string | null;
  statut: StatutAppareil;
  motif_statut: string | null;
  derniere_communication: string | null;
  niveau_batterie: number | null;
  derniere_erreur: string | null;
  derniere_erreur_le: string | null;
  jeton_emis_le: string | null;
  jeton_expire_le: string | null;
  revoque_le: string | null;
  vehicle_id: string | null;
  immatriculation: string | null;
  association_id: string | null;
  associe_depuis: string | null;
  created_at: string | null;
}

export const COLONNES_APPAREIL = 'id, identifiant_materiel, type_appareil, device_type, manufacturer, model, numero_serie, '
  + 'version_android, version_application, site_id, site_nom, statut, motif_statut, derniere_communication, niveau_batterie, '
  + 'derniere_erreur, derniere_erreur_le, jeton_emis_le, jeton_expire_le, revoque_le, vehicle_id, immatriculation, '
  + 'association_id, associe_depuis, created_at';

export const LIBELLES_TYPE: Record<TypeAppareil, string> = {
  tablette: 'Tablette', boitier_gps: 'Boîtier GPS', traceur: 'Traceur', capteur: 'Capteur (hérité)',
};

export const STATUTS: Record<StatutAppareil, { libelle: string; teinte: TeintePuce }> = {
  en_attente: { libelle: 'En attente', teinte: 'orange' },
  actif: { libelle: 'Actif', teinte: 'vert' },
  suspendu: { libelle: 'Suspendu', teinte: 'rouge' },
  revoque: { libelle: 'Révoqué', teinte: 'gris' },
  remplace: { libelle: 'Remplacé', teinte: 'gris' },
};

export const libelleType = (t: string) => LIBELLES_TYPE[t as TypeAppareil] ?? t;
export const statutAppareil = (s: string) => STATUTS[s as StatutAppareil] ?? { libelle: s, teinte: 'gris' as TeintePuce };

/** Seuil au-dela duquel une communication n'est plus presentee comme recente (CDC 15). */
export const SEUIL_COMMUNICATION_MIN = 15;

/** Etat de communication : jamais, recente (< seuil) ou ancienne avec l'age. Jamais « en direct ». */
export const etatCommunication = (le: string | null, maintenant: Date = new Date()): { libelle: string; teinte: TeintePuce } => {
  if (!le) return { libelle: 'Jamais', teinte: 'gris' };
  const minutes = Math.floor((maintenant.getTime() - new Date(le).getTime()) / 60000);
  if (Number.isNaN(minutes)) return { libelle: 'Illisible', teinte: 'gris' };
  if (minutes < SEUIL_COMMUNICATION_MIN) return { libelle: `il y a ${Math.max(minutes, 0)} min`, teinte: 'vert' };
  if (minutes < 60 * 24) return { libelle: `il y a ${Math.floor(minutes / 60)} h ${minutes % 60} min`, teinte: 'orange' };
  return { libelle: `il y a ${Math.floor(minutes / 1440)} j`, teinte: 'rouge' };
};

export type ActionAppareil = 'associer' | 'dissocier' | 'suspendre' | 'reactiver' | 'revoquer' | 'remplacer';

/** Actions permises par le statut (miroir des refus du serveur). */
export const actionPermise = (a: ActionAppareil, ap: Pick<Appareil, 'statut' | 'vehicle_id' | 'type_appareil'>): boolean => {
  switch (a) {
    case 'associer': return ap.statut === 'en_attente' || ap.statut === 'actif';
    case 'dissocier': return ap.vehicle_id !== null;
    case 'suspendre': return ap.statut === 'en_attente' || ap.statut === 'actif';
    case 'reactiver': return ap.statut === 'suspendu';
    case 'revoquer': return ap.statut !== 'revoque' && ap.statut !== 'remplace';
    case 'remplacer': return ap.vehicle_id !== null && ap.statut !== 'revoque' && ap.statut !== 'remplace';
    default: return false;
  }
};

/** Adresse de l'ecran de reenregistrement d'un appareil (invitation liee a l'appareil, D-220). */
export const ACTION_REENREGISTRER = 'reenregistrer';

/**
 * Reenregistrement (invitation avec p_appareil, D-220) : miroir des refus
 * d'`appareil_creer_invitation`. Permis pour revoque, en_attente et actif
 * (reinstallation de l'application) ; refuse pour suspendu et remplace.
 * Renvoie null si permis, sinon l'explication et la marche a suivre.
 */
export const refusReenregistrement = (statut: string): string | null => {
  switch (statut) {
    case 'revoque': case 'en_attente': case 'actif': return null;
    case 'suspendu': return 'Appareil suspendu : le serveur refuse son réenregistrement. Réactivez-le d\'abord (action « Réactiver »), puis réenregistrez-le.';
    case 'remplace': return 'Appareil remplacé : retrait définitif, le serveur refuse son réenregistrement et son identifiant matériel reste réservé à cette fiche. Une remise en service exige une décision consignée.';
    default: return `Statut « ${statut} » inconnu : réenregistrement non proposé.`;
  }
};

/** Libelle pre-rempli de l'invitation : celui de la derniere invitation de l'appareil, sinon son identifiant materiel. */
export const libelleReenregistrement = (ap: Pick<Appareil, 'identifiant_materiel'>, derniereInvitation: string | null | undefined): string =>
  (derniereInvitation ?? '').trim() || ap.identifiant_materiel;

/** Filtre de la liste des appareils revoques (encadre de l'invitation d'un nouvel appareil). */
export const REQUETE_REVOQUES: Record<string, string> = { 'f.statut': 'revoque' };

export const appareilCorrespond =(a: Appareil, q: string) => {
  const t = q.trim().toLowerCase();
  return !t || [a.identifiant_materiel, a.model, a.numero_serie, a.immatriculation, a.site_nom]
    .some((v) => (v ?? '').toLowerCase().includes(t));
};

export const dateHeure = (d: string | null) => (d ? new Date(d).toLocaleString('fr-FR') : null);

/** Identifiant d'un terminal relie par Traccar (uniqueId) : 3 a 128 caracteres, comme le serveur (R5, D-282). */
export const identifiantTerminalValide = (v: string) => v.trim().length >= 3 && v.trim().length <= 128;
