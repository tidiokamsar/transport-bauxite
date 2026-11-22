import type { TeintePuce } from '../ui/Panneau';

// Centre de controle (D-160) : dossiers de v_file_controle (evenements
// operationnels D-159 et alertes D-068), cycle et actions permises. Le
// serveur reste seul juge (fonctions *_dossier) : ces fonctions pures ne
// font qu'afficher ce qui a un sens. Testees dans decisions.test.ts.

export const VUE_CENTRE = 'alerts';

export type Priorite = 'critique' | 'elevee' | 'moyenne' | 'information';
export type EtatDossier = 'a_qualifier' | 'ouvert' | 'acquitte' | 'affecte' | 'en_intervention' | 'resolu' | 'cloture' | 'rejete';
export type Capacite = 'qualifier' | 'acquitter' | 'affecter' | 'intervenir' | 'valider' | 'cloturer';

export interface Dossier {
  id: string; numero: string; origine: 'evenement' | 'alerte'; evenement_id: string | null; alerte_id: string | null;
  type: string; type_libelle: string; source: string; module: string; priorite: Priorite; priorite_rang: number; titre: string;
  etat: EtatDossier; regle_code: string | null; regle_libelle: string | null; regle_a_confirmer: boolean | null;
  site_id: string | null; site_nom: string | null; vehicle_id: string | null; immatriculation: string | null;
  driver_id: string | null; chauffeur_nom: string | null; trip_id: string | null; trip_reference: string | null;
  detecte_le: string | null; ouvert_le: string; echeance_prise_en_charge: string | null; delai_depasse: boolean;
  validation_requise: boolean; separation_requise: boolean; escalade_niveau: number;
  qualifie_le: string | null; acquitte_le: string | null; affecte_a: string | null; affecte_nom: string | null; affecte_role: string | null;
  affecte_le: string | null; consigne: string | null; intervention_le: string | null; resolu_par: string | null; resolu_nom: string | null;
  resolu_le: string | null; resolution: string | null; valide_le: string | null; cloture_le: string | null; motif_cloture: string | null;
  sans_action: boolean; pour_moi: boolean; description: string | null; evenement_statut: string | null;
  condition_levee_le: string | null; motif_levee: string | null; alerte_ecran: string | null;
  latitude: number | null; longitude: number | null; precision_m: number | null; position_capture_le: string | null;
  position_fournie: boolean; recu_le: string | null; nb_pieces: number; nb_objets: number;
}

export const PRIORITES_CENTRE: Record<Priorite, { libelle: string; teinte: TeintePuce }> = {
  critique: { libelle: 'Critique', teinte: 'rouge' },
  elevee: { libelle: 'Élevée', teinte: 'orange' },
  moyenne: { libelle: 'Moyenne', teinte: 'bleu' },
  information: { libelle: 'Information', teinte: 'gris' },
};

export const ETATS_DOSSIER: Record<EtatDossier, { libelle: string; teinte: TeintePuce }> = {
  a_qualifier: { libelle: 'À qualifier', teinte: 'orange' },
  ouvert: { libelle: 'Alerte ouverte', teinte: 'rouge' },
  acquitte: { libelle: 'Acquitté', teinte: 'violet' },
  affecte: { libelle: 'Affecté', teinte: 'violet' },
  en_intervention: { libelle: 'En intervention', teinte: 'bleu' },
  resolu: { libelle: 'Résolu, à valider', teinte: 'vert' },
  cloture: { libelle: 'Clôturé', teinte: 'gris' },
  rejete: { libelle: 'Rejeté', teinte: 'gris' },
};

export const ROLES_CENTRE: Record<string, string> = {
  operations_manager: 'Centre de contrôle (exploitation)', fleet_manager: 'Dispatch (parc)', maintenance_chief: 'Maintenance',
  director: 'Responsable d\'exploitation (direction)', admin: 'Administrateur', logistician: 'Logistique', accountant: 'Comptabilité',
  contract_manager: 'Contrats',
};

export const estTermine = (e: EtatDossier) => e === 'cloture' || e === 'rejete';

/** File : dossiers en cours d'abord, par priorite puis du plus ancien au plus recent ; dossiers clos ensuite, plus recents d'abord. */
export const trierFile = (liste: Dossier[]) => [...liste].sort((a, b) => {
  const ta = estTermine(a.etat) ? 1 : 0; const tb = estTermine(b.etat) ? 1 : 0;
  if (ta !== tb) return ta - tb;
  if (ta === 1) return (b.cloture_le ?? '').localeCompare(a.cloture_le ?? '');
  return a.priorite_rang - b.priorite_rang || (a.detecte_le ?? a.ouvert_le).localeCompare(b.detecte_le ?? b.ouvert_le);
});

export type ActionDossier = 'qualifier' | 'rejeter' | 'doublon' | 'priorite' | 'acquitter' | 'affecter' | 'demarrer' | 'resoudre'
  | 'valider' | 'refuser' | 'clore' | 'immobilisation' | 'incident' | 'intervention' | 'voyage';

/**
 * Actions affichees selon l'etat, les capacites du lecteur (mes_capacites_centre)
 * et l'affectation ; la separation masque la validation a celui qui a resolu.
 */
export const actionsPermises = (d: Dossier, capacites: Capacite[], moi: string | null): ActionDossier[] => {
  const a = (c: Capacite) => capacites.includes(c);
  const agir = a('intervenir') || d.pour_moi;
  const r: ActionDossier[] = [];
  if (estTermine(d.etat)) return r;
  if (d.etat === 'a_qualifier') {
    if (a('qualifier')) r.push('qualifier', 'rejeter');
    if (a('qualifier') && d.origine === 'evenement') r.push('doublon');
    return r;
  }
  if (a('qualifier')) r.push('priorite');
  if (d.etat === 'ouvert' && (a('acquitter') || d.pour_moi)) r.push('acquitter');
  if (['ouvert', 'acquitte', 'affecte', 'en_intervention'].includes(d.etat) && a('affecter')) r.push('affecter');
  if (['acquitte', 'affecte'].includes(d.etat) && agir) r.push('demarrer');
  if (['ouvert', 'acquitte', 'affecte', 'en_intervention'].includes(d.etat) && agir) r.push('immobilisation', 'incident', 'intervention', 'voyage');
  if (['acquitte', 'affecte', 'en_intervention'].includes(d.etat) && agir) r.push('resoudre');
  if (d.etat === 'resolu' && a('valider')) {
    if (!(d.separation_requise && d.resolu_par === moi)) r.push('valider');
    r.push('refuser');
  }
  if (d.etat !== 'resolu' && a('cloturer') && d.nb_objets === 0) r.push('clore');
  return r;
};

/** Delai restant ou depasse, en minutes entieres ; null sans echeance ou apres prise en charge. */
export const delaiMinutes = (d: Pick<Dossier, 'echeance_prise_en_charge' | 'acquitte_le' | 'etat'>, maintenant: Date) => {
  if (!d.echeance_prise_en_charge || d.acquitte_le || !['a_qualifier', 'ouvert'].includes(d.etat)) return null;
  return Math.round((new Date(d.echeance_prise_en_charge).getTime() - maintenant.getTime()) / 60000);
};
