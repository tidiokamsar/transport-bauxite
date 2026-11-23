import type { Priorite } from './centreControle';
import { VUE_CENTRE } from './centreControle';
import { adresseCanonique } from '../ui/routeur';

// Regles du centre de controle (D-160, D-161) : conversion entre la ligne
// regles_controle, la saisie de l'ecran et l'objet attendu par
// enregistrer_regle_controle ; controles de saisie (le serveur reste seul
// juge). Testees dans reglesCentre.test.ts.

export interface Regle {
  id: string; code: string; libelle: string; origine: 'evenement' | 'alerte'; type_evenement: string; source: string | null;
  conditions: Record<string, unknown>; seuil: number | null; unite_seuil: string | null; duree_minutes: number | null; site_id: string | null;
  priorite: Priorite; ouvrir_dossier: boolean; roles_destinataires: string[]; delai_prise_en_charge_minutes: number | null;
  escalade_roles: string[]; escalade_delai_minutes: number | null; validation_requise: boolean; separation_resolution_validation: boolean;
  actif: boolean; a_confirmer: boolean; decision: string;
}

export interface SaisieRegle {
  [cle: string]: unknown;
  code: string; libelle: string; origine: 'evenement' | 'alerte'; type_evenement: string; source: string; site_id: string;
  seuil: string; unite_seuil: string; duree_minutes: string; priorite: Priorite; ouvrir_dossier: boolean;
  roles_destinataires: string[]; delai_prise_en_charge_minutes: string; escalade_roles: string[]; escalade_delai_minutes: string;
  validation_requise: boolean; separation_resolution_validation: boolean; actif: boolean;
}

export const SAISIE_VIDE: SaisieRegle = {
  code: '', libelle: '', origine: 'evenement', type_evenement: '', source: '', site_id: '', seuil: '', unite_seuil: '', duree_minutes: '',
  priorite: 'moyenne', ouvrir_dossier: true, roles_destinataires: ['operations_manager'], delai_prise_en_charge_minutes: '',
  escalade_roles: [], escalade_delai_minutes: '', validation_requise: false, separation_resolution_validation: false, actif: true,
};

export const ACTIONS_REGLES = { nouvelle: 'nouvelle', modifier: 'modifier', desactiver: 'desactiver' } as const;

/** #/alerts/regles, #/alerts/regles/<action>?code=<code>. */
export const routeRegles = (action?: string, code?: string) =>
  adresseCanonique(`#/${VUE_CENTRE}/regles${action ? `/${action}` : ''}${code ? `?code=${encodeURIComponent(code)}` : ''}`);

const texte = (v: number | string | null) => (v === null || v === undefined ? '' : String(v));

export const regleVersSaisie = (r: Regle): SaisieRegle => ({
  code: r.code, libelle: r.libelle, origine: r.origine, type_evenement: r.type_evenement, source: r.source ?? '', site_id: r.site_id ?? '',
  seuil: texte(r.seuil), unite_seuil: r.unite_seuil ?? '', duree_minutes: texte(r.duree_minutes), priorite: r.priorite,
  ouvrir_dossier: r.ouvrir_dossier, roles_destinataires: [...r.roles_destinataires],
  delai_prise_en_charge_minutes: texte(r.delai_prise_en_charge_minutes), escalade_roles: [...r.escalade_roles],
  escalade_delai_minutes: texte(r.escalade_delai_minutes), validation_requise: r.validation_requise,
  separation_resolution_validation: r.separation_resolution_validation, actif: r.actif,
});

const entier = (v: string) => (v.trim() === '' ? null : Number(v.trim()));
const vide = (v: string) => (v.trim() === '' ? null : v.trim());

/** Objet pour enregistrer_regle_controle ; conserve les conditions de la regle existante. */
export const saisieVersRegle = (s: SaisieRegle, existante: Regle | null) => ({
  code: s.code.trim().toLowerCase(), libelle: s.libelle.trim(), origine: s.origine, type_evenement: s.type_evenement.trim(),
  source: vide(s.source), conditions: existante?.conditions ?? {}, seuil: s.seuil.trim() === '' ? null : Number(s.seuil.trim().replace(',', '.')),
  unite_seuil: vide(s.unite_seuil), duree_minutes: entier(s.duree_minutes), site_id: vide(s.site_id), priorite: s.priorite,
  ouvrir_dossier: s.ouvrir_dossier, roles_destinataires: s.roles_destinataires, delai_prise_en_charge_minutes: entier(s.delai_prise_en_charge_minutes),
  escalade_roles: s.escalade_roles, escalade_delai_minutes: entier(s.escalade_delai_minutes),
  validation_requise: s.validation_requise || s.separation_resolution_validation,
  separation_resolution_validation: s.separation_resolution_validation, actif: s.actif, a_confirmer: false,
  decision: existante?.decision ?? 'D-161',
});

const minutesInvalides = (v: string) => v.trim() !== '' && !(/^\d+$/.test(v.trim()) && Number(v.trim()) > 0);

/** Erreurs de saisie (memes contraintes que la table regles_controle). */
export const erreursRegle = (s: SaisieRegle, codesExistants: string[]): string[] => {
  const e: string[] = [];
  const code = s.code.trim().toLowerCase();
  if (!/^[a-z0-9_]{3,60}$/.test(code)) e.push('Code : 3 à 60 caractères (minuscules, chiffres, _).');
  else if (codesExistants.includes(code)) e.push('Code déjà utilisé par une autre règle.');
  if (s.libelle.trim().length < 3 || s.libelle.trim().length > 200) e.push('Libellé : 3 à 200 caractères.');
  if (!/^[a-z_]{3,60}$/.test(s.type_evenement.trim())) e.push('Type : 3 à 60 caractères (minuscules et _).');
  if (s.source.trim() !== '' && !/^[a-z_]{3,40}$/.test(s.source.trim())) e.push('Source : 3 à 40 caractères (minuscules et _), ou vide.');
  if (s.seuil.trim() !== '' && !(Number(s.seuil.trim().replace(',', '.')) > 0)) e.push('Seuil : nombre positif, ou vide.');
  if (minutesInvalides(s.duree_minutes)) e.push('Durée : nombre entier de minutes, ou vide.');
  if (minutesInvalides(s.delai_prise_en_charge_minutes)) e.push('Délai de prise en charge : nombre entier de minutes, ou vide.');
  if (minutesInvalides(s.escalade_delai_minutes)) e.push('Délai d\'escalade : nombre entier de minutes, ou vide.');
  if ((s.escalade_delai_minutes.trim() === '') !== (s.escalade_roles.length === 0)) e.push('Escalade : indiquer à la fois le délai et au moins un rôle, ou ni l\'un ni l\'autre.');
  if (s.ouvrir_dossier && s.roles_destinataires.length === 0) e.push('Destinataires : au moins un rôle quand un dossier est ouvert.');
  return e;
};
