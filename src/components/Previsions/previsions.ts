// Previsions et optimisation (D-244) : lecture defensive des enveloppes
// renvoyees par le serveur (prevision_production, prevision_temps_cycle,
// prevision_maintenance, prevision_carburant, proposer_dispatch_optimise).
// Une forme inattendue ne fait jamais planter l'ecran ; aucune valeur n'est
// calculee ici : le serveur publie, l'ecran affiche.

export interface SeuilPrevision { requis: number; observe: number; unite: string; atteint: boolean }

export interface EnveloppePrevision {
  code: string;
  libelle: string;
  mode: 'reel' | 'exemple';
  etiquette: 'REEL' | 'EXEMPLE';
  periode: { debut: string | null; fin: string | null };
  source: string;
  calcule_le: string | null;
  seuil: SeuilPrevision;
  message: string | null;
  lignes: unknown;
  limites: string[];
}

const estObjet = (v: unknown): v is Record<string, unknown> => typeof v === 'object' && v !== null && !Array.isArray(v);
const texte = (v: unknown, defaut = ''): string => (typeof v === 'string' ? v : defaut);
const nombre = (v: unknown): number | null => (typeof v === 'number' && Number.isFinite(v) ? v : null);

export const normaliserEnveloppe = (v: unknown): EnveloppePrevision | null => {
  if (!estObjet(v) || typeof v.code !== 'string' || !estObjet(v.seuil)) return null;
  const s = v.seuil;
  const p = estObjet(v.periode) ? v.periode : {};
  return {
    code: v.code,
    libelle: texte(v.libelle, v.code),
    mode: v.mode === 'exemple' ? 'exemple' : 'reel',
    etiquette: v.etiquette === 'EXEMPLE' ? 'EXEMPLE' : 'REEL',
    periode: { debut: typeof p.debut === 'string' ? p.debut : null, fin: typeof p.fin === 'string' ? p.fin : null },
    source: texte(v.source, 'source non communiquee'),
    calcule_le: typeof v.calcule_le === 'string' ? v.calcule_le : null,
    seuil: { requis: nombre(s.requis) ?? 0, observe: nombre(s.observe) ?? 0, unite: texte(s.unite), atteint: s.atteint === true },
    message: typeof v.message === 'string' ? v.message : null,
    lignes: v.lignes ?? [],
    limites: Array.isArray(v.limites) ? v.limites.filter((l): l is string => typeof l === 'string') : [],
  };
};

/** Lignes d'une enveloppe (tableau direct ou sous-cle, ex. `cuves`). */
export const lignesDe = (e: EnveloppePrevision | null, cle?: string): Record<string, unknown>[] => {
  if (!e) return [];
  const brut = cle ? (estObjet(e.lignes) ? e.lignes[cle] : undefined) : e.lignes;
  return Array.isArray(brut) ? brut.filter(estObjet) : [];
};

/** Valeur affichable : un nombre absent (null) est « non publie », jamais 0. */
export const afficher = (v: unknown, unite = ''): string => {
  const n = nombre(v);
  if (n === null) return 'non publié';
  return `${n.toLocaleString('fr-FR', { maximumFractionDigits: 1 })}${unite ? ` ${unite}` : ''}`;
};

export const afficherIntervalle = (v: unknown, unite = ''): string => {
  if (!Array.isArray(v) || v.length !== 2) return '—';
  const [a, b] = v.map(nombre);
  if (a === null || b === null) return '—';
  return `${a.toLocaleString('fr-FR', { maximumFractionDigits: 1 })} à ${b.toLocaleString('fr-FR', { maximumFractionDigits: 1 })}${unite ? ` ${unite}` : ''}`;
};

export const LIBELLES_FIABILITE: Record<string, string> = {
  elevee: 'élevée', moyenne: 'moyenne', faible: 'faible', insuffisante: 'insuffisante',
};

export const LIBELLES_STATUT_ENTRETIEN: Record<string, string> = {
  depassee: 'Échéance dépassée',
  a_planifier: 'À planifier',
  a_jour: 'À jour',
  sans_intervalle: 'Intervalle non saisi',
  sans_entretien_reference: 'Aucun entretien de référence',
  sans_releve: 'Relevés manquants',
};

export interface PropositionOptimisee {
  proposition_id: string | null;
  trip_id: string;
  reference: string;
  destination: string | null;
  camion: string; chauffeur: string; engin: string | null;
  cout: number | null;
  approche_km: number | null;
  nb_shift: number | null;
  derogation_tare_requise: boolean;
  identique_recommandation: boolean;
  recommandation: { camion: string; chauffeur: string };
  explication: string;
}

export interface ResultatOptimise {
  etiquette: 'REEL' | 'EXEMPLE';
  journalise: boolean;
  calcule_le: string | null;
  source: string;
  poidsAConfirmer: boolean;
  poids: { attente: number | null; equilibre: number | null };
  propositions: PropositionOptimisee[];
  sans: { reference: string; raison: string }[];
  comparaison: { recommandation: Record<string, number | null>; optimisee: Record<string, number | null> };
  limites: string[];
}

const comparer = (v: unknown): Record<string, number | null> => {
  if (!estObjet(v)) return {};
  return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, nombre(x)]));
};

export const normaliserOptimise = (v: unknown): ResultatOptimise | null => {
  if (!estObjet(v) || !Array.isArray(v.propositions)) return null;
  const parametres = estObjet(v.parametres) ? v.parametres : {};
  const comp = estObjet(v.comparaison) ? v.comparaison : {};
  return {
    etiquette: v.etiquette === 'EXEMPLE' ? 'EXEMPLE' : 'REEL',
    journalise: v.journalise === true,
    calcule_le: typeof v.calcule_le === 'string' ? v.calcule_le : null,
    source: texte(v.source),
    poidsAConfirmer: parametres.a_confirmer === true,
    poids: { attente: nombre(parametres.poids_attente), equilibre: nombre(parametres.poids_equilibre) },
    propositions: v.propositions.filter(estObjet).filter((p) => typeof p.trip_id === 'string').map((p) => {
      const r = estObjet(p.recommandation) ? p.recommandation : {};
      return {
        proposition_id: typeof p.proposition_id === 'string' ? p.proposition_id : null,
        trip_id: p.trip_id as string,
        reference: texte(p.reference, '?'),
        destination: typeof p.destination === 'string' ? p.destination : null,
        camion: texte(p.camion, '?'), chauffeur: texte(p.chauffeur, '?'),
        engin: typeof p.engin === 'string' ? p.engin : null,
        cout: nombre(p.cout), approche_km: nombre(p.approche_km), nb_shift: nombre(p.nb_shift),
        derogation_tare_requise: p.derogation_tare_requise === true,
        identique_recommandation: p.identique_recommandation === true,
        recommandation: { camion: texte(r.camion, '?'), chauffeur: texte(r.chauffeur, '?') },
        explication: texte(p.explication),
      };
    }),
    sans: (Array.isArray(v.sans_proposition) ? v.sans_proposition : []).filter(estObjet)
      .map((s) => ({ reference: texte(s.reference, '?'), raison: texte(s.raison) })),
    comparaison: { recommandation: comparer(comp.recommandation), optimisee: comparer(comp.optimisee) },
    limites: Array.isArray(v.limites) ? v.limites.filter((l): l is string => typeof l === 'string') : [],
  };
};
