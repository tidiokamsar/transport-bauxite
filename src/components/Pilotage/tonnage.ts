import { supabase } from '../../lib/supabase';

// Tonnage provisoire / retenu (D-149, I7) : lecture paginee de
// v_production_tonnage et cumuls (sommes de lignes deja agregees par le
// serveur ; aucune valeur estimee).

export interface LigneTonnage {
  jour: string; departure_site_id: string | null; dimension: string; cle: string; libelle: string;
  retenu_lisible: boolean; voyages: number; tonnes_provisoires: number | null; voyages_provisoires: number;
  tonnes_retenues: number | null; voyages_retenus: number; voyages_exclus: number; voyages_sans_poids: number;
  maj_le: string | null;
}

export interface CumulTonnage {
  cle: string; libelle: string; dimension: string; voyages: number;
  provisoires: number | null; voyagesProvisoires: number; retenues: number | null; voyagesRetenus: number;
  exclus: number; sansPoids: number; retenuLisible: boolean; majLe: string | null;
}

export const SOURCE_TONNAGE = 'v_production_tonnage (v_tonnage_voyages : reconciliation_lignes facturables ; '
  + 'sinon relevé CBG rapproché, ticket CBG saisi ou relevé KOGON ; aucune pesée au départ)';

const PAGE = 1000;
export const nombreTonnage = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 2 });
export const jourFr = (j: string) => j.split('-').reverse().join('/');
const plus = (a: number | null, b: number | null) => (b === null || b === undefined ? a : (a ?? 0) + Number(b));

/** Lit toutes les lignes de la periode (pagination : la limite du serveur n'ampute jamais un total). */
export const lireTonnage = async (debut: string, fin: string, site: string, dimensions: string[]): Promise<{ lignes: LigneTonnage[] | null; erreur: string }> => {
  const toutes: LigneTonnage[] = [];
  for (let depart = 0; ; depart += PAGE) {
    let q = supabase.from('v_production_tonnage').select('*').gte('jour', debut).lte('jour', fin).in('dimension', dimensions);
    if (site) q = q.eq('departure_site_id', site);
    const { data, error } = await q.order('jour').order('departure_site_id').order('dimension').order('cle').range(depart, depart + PAGE - 1);
    if (error) return { lignes: null, erreur: `Tonnage indisponible : ${error.message}` };
    const page = (data ?? []) as LigneTonnage[];
    toutes.push(...page);
    if (page.length < PAGE) return { lignes: toutes, erreur: '' };
  }
};

/** Cumule les lignes par cle (dimension + cle, ou jour pour la vue jour par jour). */
export const cumuler = (lignes: LigneTonnage[], cleDe: (l: LigneTonnage) => string, libelleDe: (l: LigneTonnage) => string): CumulTonnage[] => {
  const m = new Map<string, CumulTonnage>();
  for (const l of lignes) {
    const k = cleDe(l);
    const c = m.get(k) ?? { cle: k, libelle: libelleDe(l), dimension: l.dimension, voyages: 0, provisoires: null, voyagesProvisoires: 0,
      retenues: null, voyagesRetenus: 0, exclus: 0, sansPoids: 0, retenuLisible: true, majLe: null };
    c.voyages += l.voyages; c.provisoires = plus(c.provisoires, l.tonnes_provisoires); c.voyagesProvisoires += l.voyages_provisoires;
    c.retenues = plus(c.retenues, l.tonnes_retenues); c.voyagesRetenus += l.voyages_retenus; c.exclus += l.voyages_exclus;
    c.sansPoids += l.voyages_sans_poids; c.retenuLisible = c.retenuLisible && l.retenu_lisible;
    if (l.maj_le && (!c.majLe || l.maj_le > c.majLe)) c.majLe = l.maj_le;
    m.set(k, c);
  }
  return [...m.values()];
};

export const tonnes = (v: number | null) => (v === null ? 'Sans données' : `${nombreTonnage.format(v)} t`);
