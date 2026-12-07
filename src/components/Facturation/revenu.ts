// Revenu admis et manque a gagner (D-280, kit 08). Les montants viennent des
// vues serveur v_revenu_admis et v_manque_a_gagner ; ce module ne fait que les
// additionner par devise et par motif, sans jamais convertir une devise ni
// valoriser un voyage sans tarif (montant absent = « — », jamais 0).

export type MotifManque = 'exclu' | 'ecart_tonnage' | 'en_examen' | 'non_rapproche';

export interface LigneManque {
  trip_id: string; reference: string | null; jour: string; site_id: string | null; shift_id: string | null;
  devise: string | null; motif: MotifManque; motif_decision: string | null;
  net_cbg_tonnes: number | null; tonnes_admissibles: number | null; tonnes_non_admises: number | null;
  prix_tonne: number | null; potentiel: number | null; revenu_admis: number | null; manque_a_gagner: number | null;
  /** false : le prix existe peut-etre mais vos droits ne couvrent pas le dossier contractuel (module contrats). */
  tarif_lisible: boolean;
}

export interface LigneRevenu {
  site_id: string | null; jour: string; shift_id: string | null; devise: string | null;
  voyages: number; voyages_admis: number; tonnes_admissibles: number | null;
  revenu_admis: number | null; voyages_admis_sans_tarif: number;
  /** Voyages admis dont le prix n'est pas lisible avec vos droits (distinct de « sans tarif »). */
  voyages_admis_tarif_non_lisible: number; tarif_lisible: boolean;
}

export const LIBELLES_MOTIF_MANQUE: Record<MotifManque, { texte: string; detail: string; perte: boolean }> = {
  exclu: { texte: 'Voyage exclu', detail: 'Ligne exclue au rapprochement : tout le net CBG est perdu.', perte: true },
  ecart_tonnage: { texte: 'Écart de tonnage', detail: 'Tonnage admis inférieur au net CBG du ticket.', perte: true },
  en_examen: { texte: 'En examen', detail: 'Ligne de rapprochement non décidée : perte possible.', perte: true },
  non_rapproche: { texte: 'Non rapproché', detail: 'Voyage pas encore en rapprochement : potentiel en attente, pas une perte.', perte: false },
};

const ajouter = (a: number | null, b: number | null) => (b === null || b === undefined ? a : (a ?? 0) + Number(b));

export interface TotalDevise {
  devise: string;
  voyages: number; voyagesAdmis: number; sansTarif: number; tarifNonLisible: number;
  tonnesAdmissibles: number | null; revenuAdmis: number | null;
  manque: Record<MotifManque, { voyages: number; tonnes: number | null; montant: number | null; sansTarif: number; tarifNonLisible: number }>;
}

const DEVISE_INCONNUE = '(devise inconnue)';

const totalVide = (devise: string): TotalDevise => ({
  devise, voyages: 0, voyagesAdmis: 0, sansTarif: 0, tarifNonLisible: 0, tonnesAdmissibles: null, revenuAdmis: null,
  manque: {
    exclu: { voyages: 0, tonnes: null, montant: null, sansTarif: 0, tarifNonLisible: 0 },
    ecart_tonnage: { voyages: 0, tonnes: null, montant: null, sansTarif: 0, tarifNonLisible: 0 },
    en_examen: { voyages: 0, tonnes: null, montant: null, sansTarif: 0, tarifNonLisible: 0 },
    non_rapproche: { voyages: 0, tonnes: null, montant: null, sansTarif: 0, tarifNonLisible: 0 },
  },
});

/** Totaux par devise : jamais de somme entre devises differentes. */
export const totauxParDevise = (revenus: LigneRevenu[], manques: LigneManque[]): TotalDevise[] => {
  const parDevise = new Map<string, TotalDevise>();
  const total = (d: string | null) => {
    const cle = d ?? DEVISE_INCONNUE;
    if (!parDevise.has(cle)) parDevise.set(cle, totalVide(cle));
    return parDevise.get(cle)!;
  };
  for (const r of revenus) {
    const t = total(r.devise);
    t.voyages += Number(r.voyages);
    t.voyagesAdmis += Number(r.voyages_admis);
    t.sansTarif += Number(r.voyages_admis_sans_tarif);
    t.tarifNonLisible += Number(r.voyages_admis_tarif_non_lisible ?? 0);
    t.tonnesAdmissibles = ajouter(t.tonnesAdmissibles, r.tonnes_admissibles);
    t.revenuAdmis = ajouter(t.revenuAdmis, r.revenu_admis);
  }
  for (const m of manques) {
    const c = total(m.devise).manque[m.motif];
    c.voyages += 1;
    c.tonnes = ajouter(c.tonnes, m.tonnes_non_admises);
    c.montant = ajouter(c.montant, m.manque_a_gagner);
    if (m.prix_tonne === null && m.tarif_lisible === false) c.tarifNonLisible += 1;
    else if (m.prix_tonne === null) c.sansTarif += 1;
  }
  return [...parDevise.values()].sort((a, b) => a.devise.localeCompare(b.devise));
};

/** Premier et dernier jour du mois de la date donnee (AAAA-MM-JJ). */
export const moisCourant = (d: Date): { du: string; au: string } => {
  const a = d.getUTCFullYear(); const m = d.getUTCMonth();
  const fin = new Date(Date.UTC(a, m + 1, 0));
  return { du: `${a}-${String(m + 1).padStart(2, '0')}-01`, au: fin.toISOString().slice(0, 10) };
};
