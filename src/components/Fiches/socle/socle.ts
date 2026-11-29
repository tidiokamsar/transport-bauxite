// Socle commun des fiches (D-138) : les quatre gestes, partout pareils.
//   1. imprimer depuis le module (feuille numerotee, code-barres, trace) ;
//   2. l'agent remplit, son chef vise sur le papier ;
//   3. saisir au meme gabarit (numero tape ou scanne), scan joint a la fiche ;
//   4. valider par une autre personne ; avant, rien ne compte.
// Le serveur (migration 20261130100000) est seul juge : ce module lit le
// gabarit et met en forme ; il n'applique aucune regle metier.
import { supabase } from '../../../lib/supabase';
import type { TeintePuce } from '../../ui/Panneau';
import { horodater } from '../fiches';
import { adresseCanonique } from '../../ui/routeur';

/** Etats visibles, miroir de fiche_etat_visible (les seize etats D-089 restent en base). */
export type EtatVisible = 'imprimee' | 'saisie' | 'a_corriger' | 'validee' | 'annulee';

export const ETATS_VISIBLES: Record<EtatVisible, { libelle: string; teinte: TeintePuce }> = {
  imprimee: { libelle: 'Imprimée', teinte: 'bleu' },
  saisie: { libelle: 'Saisie, en attente de validation', teinte: 'orange' },
  a_corriger: { libelle: 'À corriger', teinte: 'rouge' },
  validee: { libelle: 'Validée', teinte: 'vert' },
  annulee: { libelle: 'Annulée', teinte: 'gris' },
};

/** Meme correspondance que public.fiche_etat_visible. */
export const etatVisible = (etat: string | null | undefined): EtatVisible => {
  if (etat === 'validee' || etat === 'archivee') return 'validee';
  if (etat === 'annulee') return 'annulee';
  if (etat === 'a_corriger') return 'a_corriger';
  if (etat === 'saisie_en_cours' || etat === 'saisie_terminee' || etat === 'a_controler') return 'saisie';
  return 'imprimee';
};

export interface ColonneGabarit {
  cle: string; libelle: string; type: string;
  etat_voyage?: string; moment?: string; heure?: string;
  /** Moteur generique (D-170) : liste fermee et champ obligatoire. */
  options?: { valeur: string; libelle: string }[]; obligatoire?: boolean;
}
export interface SectionGabarit {
  type: string; cle?: string; titre?: string; libelle?: string; texte?: string;
  champs?: (string | ChampGabarit)[]; colonnes?: ColonneGabarit[]; lignes_libres?: number;
  cases?: { role: string; libelle: string }[];
  /** Grille dont les lignes viennent d'un parametrage (D-171 : points_controle_depart pour la FAV). */
  prevues?: string;
}
/** Champ d'une section « formulaire » (FRET, D-143) : fiche a un seul objet, sans grille. */
export interface ChampFormulaire {
  cle: string; libelle: string; type: 'date_heure' | 'compteur' | 'case' | 'texte' | 'texte_long' | 'choix' | 'signature';
  options?: { valeur: string; libelle: string }[]; observation?: string; saisie_seule?: boolean;
  obligatoire?: boolean;
}
/** Champ d'une section « releves » ou « totaux » (FC : index de la pompe, totaux). */
export interface ChampGabarit { cle: string; libelle: string; type?: string }
/** Gabarit unique (fiche_gabarit) : derniere version active du modele du type de fiche. */
export interface Gabarit { code: string; version: number; nom: string; orientation: 'portrait' | 'paysage'; objectif: string | null; sections: SectionGabarit[] }

export interface LignePrevue { trip_id: string; reference: string; etat: string; origine: string | null; destination: string | null; chauffeur: string | null }
export interface LigneSaisie {
  id: string; rang: number; trip_id: string | null; reference: string | null;
  etapes: { cle?: string; quand?: string; gabarit?: string }[];
  km_depart?: number | null; km_arrivee?: number | null; ticket_cbg?: string | null; observations: string | null; socle: boolean;
  // FC (D-140) : cles de la grille du gabarit FC.
  vehicle_id?: string | null; engin?: string | null; beneficiaire?: string | null; compteur?: number | null;
  litres?: number | null; signature?: string; comptabilisee?: boolean;
  // FCBG (D-145) : pesees relevees par l'agent KOGON.
  immatriculation?: string | null; chauffeur?: string | null; ticket?: string | null;
  brut?: number | null; tare?: number | null; net?: number | null; observation?: string | null; anomalie?: string | null;
  releve_kogon_id?: string | null; rotation_par?: string | null;
}
export interface Ecart { code: string; gravite: 'info' | 'alerte'; libelle: string; objet: string | null; attendu: string | null; constate: string | null }
export interface FicheFeuille {
  id: string; numero: string; type: string; module: string; date_fiche: string; etat: string; etat_visible: EtatVisible; version: number;
  site_id: string; site: string | null; shift_id: string | null; shift: string | null; shift_debut: string | null;
  poste_id: string | null; poste_date: string | null; vehicle_id: string | null; engin: string | null;
  driver_id: string | null; chauffeur: string | null; agent: string | null; nb_impressions: number; imprime_le: string | null;
  note: string | null; nb_ecarts: number | null; saisie_le: string | null; valide_le: string | null; motif_renvoi: string | null;
  saisie_par_moi: boolean; peut_ecrire: boolean;
  stockage_id?: string | null; cuve?: string | null; index_pompe_debut?: number | null; index_pompe_fin?: number | null;
  // FRET (D-143) : immobilisation d'origine et intervention Neemba liee.
  immobilisation_id?: string | null; immobilisation_debut?: string | null; immobilisation_cause?: string | null;
  immobilisation_statut?: string | null; immobilisation_description?: string | null;
  intervention_numero?: string | null; intervention_travaux?: string | null; intervention_statut?: string | null;
  // FCBG (D-145) : signatures relevees sur la feuille de pesee de l'agent.
  pesee_agent_signe?: boolean | null; pesee_chef_poste?: string | null; pesee_visa_chef?: boolean | null;
  pesee_gabarit_version?: number | null; brouillon_le?: string | null;
}
/** Saisie de la remise en service (FRET), rangee sur la fiche jusqu'a la validation. */
export type RemiseSaisie = Record<string, string | number | boolean | null>;
export interface Societe { raison_sociale: string; rccm: string | null; nif: string | null; adresse: string | null; ville: string | null; pays: string | null; telephone: string | null; email: string | null }
/** Retour de fiche_feuille : ce que porte le papier et ce que reprend l'ecran de saisie. */
export interface Feuille {
  fiche: FicheFeuille; societe: Societe | null; gabarit: Gabarit | null; prevues: LignePrevue[]; lignes: LigneSaisie[]; ecarts: Ecart[];
  /** FC : engins du site, pour reconnaitre l'immatriculation lue sur la feuille. */
  engins?: { id: string; registration: string }[];
  /** FRET : saisie de la remise en service (null tant que rien n'est saisi). */
  remise?: RemiseSaisie | null;
  /** FCBG : brouillon serveur reprenable (lignes, en-tete, observations). */
  brouillon?: { lignes?: Record<string, string>[]; entete?: Record<string, string>; observations?: string } | null;
  /** Moteur generique (D-170) : en-tete et lignes saisies, telles que lues sur la feuille. */
  generique?: { entete: Record<string, unknown>; lignes: (Record<string, unknown> & { rang: number; appliquee: boolean })[] } | null;
  /** D-171 : lignes imprimees d'office, lues dans le parametrage (aucune valeur inventee : vide sans parametrage). */
  lignes_parametrees?: Record<string, string>[];
  /** Moteur generique : lignes preremplies avant toute saisie (FPN : positions de l'engin, D-172) et leur provenance. */
  preremplies?: Record<string, unknown>[];
  notePreremplissage?: string | null;
}

/** Types du moteur generique dont la feuille vierge est preremplie par une fonction serveur (D-172). */
const PREREMPLISSAGE: Record<string, string> = { intervention_pneumatique: 'fiche_pneus_positions' };

/** Champs d'une section (releves, totaux) au format objet. */
export const champsSection = (s: SectionGabarit | null | undefined): ChampGabarit[] =>
  (s?.champs ?? []).filter((c): c is ChampGabarit => typeof c !== 'string');

/** Total des litres d'une liste de valeurs saisies (virgule decimale admise) ; null si aucune. */
export const totalLitres = (valeurs: (string | number | null | undefined)[]): number | null => {
  const n = valeurs.map((v) => (v === null || v === undefined || String(v).trim() === '' ? null : Number(String(v).replace(',', '.'))))
    .filter((v): v is number => v !== null && Number.isFinite(v));
  return n.length ? Math.round(n.reduce((a, b) => a + b, 0) * 100) / 100 : null;
};

/** Champs d'une section « formulaire » (FRET). */
export const champsFormulaire = (s: SectionGabarit | null | undefined): ChampFormulaire[] =>
  ((s?.champs ?? []) as unknown[]).filter((c): c is ChampFormulaire => typeof c === 'object' && c !== null && 'cle' in c);

export const grilleDe = (g: Gabarit | null | undefined) => g?.sections.find((s) => s.type === 'grille') ?? null;
export const sectionDe = (g: Gabarit | null | undefined, type: string) => g?.sections.find((s) => s.type === type) ?? null;

/**
 * Lignes d'une grille lues dans un parametrage (D-171) : la FAV imprime les
 * points de controle actifs (liste tenue par l'administrateur, D-054). Sans
 * parametrage, aucune ligne : la feuille garde ses lignes libres.
 */
const LIGNES_PARAMETREES: Record<string, () => Promise<{ lignes: Record<string, string>[]; erreur: string }>> = {
  points_controle_depart: async () => {
    const { data, error } = await supabase.from('points_controle_depart').select('libelle').eq('actif', true).order('ordre').order('libelle');
    return { lignes: ((data ?? []) as { libelle: string }[]).map((p) => ({ point: p.libelle })), erreur: error?.message ?? '' };
  },
};

/** Lecture d'une feuille (droits et perimetre verifies par le serveur). */
export const lireFeuille = async (id: string): Promise<{ feuille: Feuille | null; erreur: string }> => {
  const { data, error } = await supabase.rpc('fiche_feuille', { p_id: id });
  if (error || !data) return { feuille: null, erreur: error?.message ?? '' };
  // Les listes propres a un type (FR, FC, FCBG) sont absentes pour les autres types.
  const f = data as Feuille;
  const source = grilleDe(f.gabarit)?.prevues;
  const parametrage = source && LIGNES_PARAMETREES[source] ? await LIGNES_PARAMETREES[source]() : null;
  const feuille: Feuille = { ...f, lignes: f.lignes ?? [], prevues: f.prevues ?? [], ecarts: f.ecarts ?? [], lignes_parametrees: parametrage?.lignes ?? [] };
  if (parametrage?.erreur) return { feuille, erreur: `Paramétrage indisponible : ${parametrage.erreur}` };
  const rpc = PREREMPLISSAGE[f.fiche.type];
  if (rpc && f.generique && !f.generique.lignes.length) {
    const p = await supabase.rpc(rpc, { p_fiche_id: id });
    if (p.error) return { feuille, erreur: `Préremplissage indisponible : ${p.error.message}` };
    const r = p.data as { lignes?: Record<string, unknown>[]; note?: string | null } | null;
    feuille.preremplies = r?.lignes ?? [];
    feuille.notePreremplissage = r?.note ?? null;
  }
  return { feuille, erreur: '' };
};

/** Numero tape ou scanne (douchette : numero puis Entree) vers l'identifiant de la fiche. */
export const trouverFiche = async (numero: string): Promise<{ id: string | null; erreur: string }> => {
  const { data, error } = await supabase.rpc('trouver_fiche', { p_numero: numero.trim() });
  if (error) return { id: null, erreur: error.message };
  return { id: (data as string | null) ?? null, erreur: data ? '' : `Aucune fiche n° ${numero.trim()} dans vos sites autorisés.` };
};

/** Geste 1 depuis un objet du module (voyage, engin, cuve, poste) : fiche reprise ou creee, impression tracee. */
export const imprimerFiche = async (p: {
  type: string; tripId?: string; date?: string; siteId?: string; shiftId?: string; vehicleId?: string; stockageId?: string;
  posteId?: string; agent?: string; objetType?: string; objetId?: string; motif?: string;
}): Promise<{ ficheId: string | null; numero: string; erreur: string }> => {
  const { data, error } = await supabase.rpc('imprimer_fiche', {
    p_type: p.type, p_trip_id: p.tripId ?? null, p_date: p.date ?? null, p_site_id: p.siteId ?? null, p_shift_id: p.shiftId ?? null,
    p_vehicle_id: p.vehicleId ?? null, p_stockage_id: p.stockageId ?? null, p_poste_id: p.posteId ?? null,
    p_agent: p.agent?.trim() || null, p_objet_type: p.objetType ?? null, p_objet_id: p.objetId ?? null, p_motif: p.motif?.trim() || null,
  });
  if (error) return { ficheId: null, numero: '', erreur: error.message };
  const r = data as { fiche_id: string; numero: string };
  return { ficheId: r.fiche_id, numero: r.numero, erreur: '' };
};

/** Lot de FR du poste (Dispatch) : une feuille par camion affecte. */
export const imprimerFichesPoste = async (date: string, siteId: string, shiftId: string, agent?: string) => {
  const { data, error } = await supabase.rpc('imprimer_fiches_rotation_poste', {
    p_date: date, p_site_id: siteId, p_shift_id: shiftId, p_agent: agent?.trim() || null,
  });
  return { ids: ((data ?? []) as { fiche_id: string }[]).map((l) => l.fiche_id), erreur: error?.message ?? '' };
};

/** Reimpression d'une fiche connue : copie identifiee, meme numero. */
export const reimprimerFiche = async (id: string, motif?: string) => {
  const { error } = await supabase.rpc('tracer_impression_fiche', { p_id: id, p_objet_type: 'fiche', p_objet_id: id, p_motif: motif?.trim() || null });
  return error?.message ?? '';
};

/** Heure HH:MM lue sur la feuille vers un instant ISO (shift passant minuit compris) ; vide ou illisible = null. */
export const heureVersIso = (date: string, heure: string, debutShift: string | null): string | null => {
  if (!/^\d{1,2}:\d{2}$/.test(heure.trim())) return null;
  return horodater(date, heure.trim(), debutShift ? debutShift.slice(0, 5) : null).toISOString();
};

/** Instant ISO vers HH:MM local (reprise d'une saisie). */
export const isoVersHeure = (iso: string | null | undefined) => {
  if (!iso) return '';
  const d = new Date(iso);
  return `${String(d.getHours()).padStart(2, '0')}:${String(d.getMinutes()).padStart(2, '0')}`;
};

/** Heure d'une etape d'une ligne saisie (gabarit unique). */
export const heureEtape = (l: LigneSaisie | undefined, cle: string) => l?.etapes.find((e) => e.cle === cle)?.quand ?? null;

export const dateFr = (d: string | null | undefined) => (d ? new Date(d.length === 10 ? `${d}T00:00:00` : d).toLocaleDateString('fr-FR') : '');
export const dateHeureFr = (d: string | null | undefined) => (d ? new Date(d).toLocaleString('fr-FR') : '');

/** Adresse de la page « Imprimer une fiche de distribution » du Carburant (cuve facultative, preremplie). */
export const routeImpressionFicheCarburant = (cuve?: string) =>
  adresseCanonique(`#/fuel/fiche/imprimer${cuve ? `?cuve=${encodeURIComponent(cuve)}` : ''}`);

/** Adresse de la page « Saisir une fiche » d'un module (numero facultatif, prerempli). */
export const routeSaisieFiche = (vue: string, numero?: string) =>
  adresseCanonique(`#/${vue}/fiche/saisir${numero ? `?numero=${encodeURIComponent(numero)}` : ''}`);

/** Geste 1 de la FRET (D-143) : depuis une immobilisation ouverte ; une seule fiche active par immobilisation (reimpression = copie). */
export const imprimerFicheRemiseService = async (immobilisationId: string, agent?: string, motif?: string) => {
  const { data, error } = await supabase.rpc('imprimer_fiche_remise_service', {
    p_immobilisation_id: immobilisationId, p_agent: agent?.trim() || null, p_motif: motif?.trim() || null,
  });
  if (error) return { ficheId: null, numero: '', erreur: error.message };
  const r = data as { fiche_id: string; numero: string };
  return { ficheId: r.fiche_id, numero: r.numero, erreur: '' };
};

/** Libelles des decisions de remise en service (FRET). */
export const DECISIONS_REMISE: Record<string, string> = { apte: 'Apte', apte_reserves: 'Apte avec réserves', inapte: 'Inapte' };

/** Geste 1 de la FCBG (D-145) : une feuille par agent, par site (depot) et par poste ; reimpression = copie. */
export const imprimerFichePeseeAgent = async (p: { date: string; siteId: string; shiftId?: string; agent: string; motif?: string }) => {
  const { data, error } = await supabase.rpc('imprimer_fiche_pesee_agent', {
    p_date: p.date, p_site_id: p.siteId, p_shift_id: p.shiftId || null, p_agent: p.agent.trim() || null, p_motif: p.motif?.trim() || null,
  });
  if (error) return { ficheId: null, numero: '', erreur: error.message };
  const r = data as { fiche_id: string; numero: string };
  return { ficheId: r.fiche_id, numero: r.numero, erreur: '' };
};

/** Mode de rattachement de la rotation d'une pesee (D-145). */
export const ROTATION_PAR: Record<string, string> = {
  ticket_fr: 'numéro de ticket de la FR validée', immatriculation_date_site: 'camion, date et site',
};
