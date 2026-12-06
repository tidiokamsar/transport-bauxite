// Disponibilite des engins (T5-02) et cout par engin (T5-05, T5-07) :
// regroupements de l'ecran sur les lignes calculees par le serveur
// (`disponibilite_engins`, `ratios_couts_engin`). Les taux d'un groupe se
// recalculent sur les sommes d'heures (jamais une moyenne de taux) ; un
// groupe sans heures requises reste NULL, jamais 100 %.

export interface LigneDisponibilite {
  vehicle_id: string;
  registration: string;
  categorie: string | null;
  postes: number;
  heures_requises: number | null;
  heures_arret_technique: number | null;
  heures_arret_non_technique: number | null;
  heures_arret_non_classees: number | null;
  arrets_non_classes: number;
  heures_arret_total: number | null;
  heures_arret_loueur: number | null;
  dm_pct: number | null;
  do_pct: number | null;
  indisponibilite_loueur_pct: number | null;
  pointages: number;
  heures_marche: number | null;
  utilisation_pct: number | null;
  pannes: number;
  mtbf_heures: number | null;
  arrets_techniques_clos: number;
  mttr_heures: number | null;
  causes_non_classees: string[];
  fiabilite: 'mesure' | 'partielle' | 'sans_donnees';
  raison: string | null;
  periode: string;
  source: string;
  calcule_le: string;
  // D-278 : arrets imputables a CBG et partages, rendus en fin de ligne ; comptes
  // dans la DO (heures_arret_total), jamais dans les heures du loueur. NULL si
  // non lisible ; absents d'un serveur anterieur a D-278 (alors « sans donnees »).
  heures_arret_cbg: number | null;
  heures_arret_partagee: number | null;
}

export interface Synthese {
  engins: number;
  enginsAvecPostes: number;
  heuresRequises: number | null;
  dm: number | null;
  do: number | null;
  loueur: number | null;
  /** Heures d'arret imputables a CBG (D-278) ; null si aucune ligne ne les rend. */
  cbg: number | null;
  /** Heures d'arret partagees, part a arbitrer au rapprochement (D-278) ; null si aucune ligne ne les rend. */
  partagee: number | null;
  arretsNonClasses: number;
  heuresMarche: number | null;
  pannes: number;
  mtbf: number | null;
  mttr: number | null;
}

const arrondi = (v: number, d = 1) => Math.round(v * 10 ** d) / 10 ** d;
const num = (v: number | null | undefined) => (v === null || v === undefined ? null : Number(v));

/** Synthese d'un ensemble d'engins, sur les sommes d'heures. */
export const syntheseDisponibilite = (lignes: LigneDisponibilite[]): Synthese => {
  // Un engin sans arrets lisibles (immobilisations hors droits) n'entre pas dans les taux.
  const avec = lignes.filter((l) => (num(l.heures_requises) ?? 0) > 0 && num(l.heures_arret_total) !== null);
  const somme = (ls: LigneDisponibilite[], f: (l: LigneDisponibilite) => number | null) =>
    ls.reduce((s, l) => s + (f(l) ?? 0), 0);
  const req = somme(avec, (l) => num(l.heures_requises));
  const tech = somme(avec, (l) => num(l.heures_arret_technique));
  const tout = somme(avec, (l) => num(l.heures_arret_total));
  const loueur = somme(avec, (l) => num(l.heures_arret_loueur));
  // Heures a part (D-278) : sommees sur les seules lignes qui les rendent, jamais 0 par defaut.
  // La DO les contient deja (heures_arret_total) : elles ne s'y ajoutent pas une seconde fois.
  const aPart = (f: (l: LigneDisponibilite) => number | null | undefined) => {
    const ls = avec.filter((l) => num(f(l)) !== null);
    return ls.length ? arrondi(somme(ls, (l) => num(f(l))), 2) : null;
  };
  const pointes = lignes.filter((l) => num(l.heures_marche) !== null);
  const marche = pointes.length ? somme(pointes, (l) => num(l.heures_marche)) : null;
  const pannesMesurees = somme(pointes, (l) => l.pannes);
  const clos = somme(lignes, (l) => l.arrets_techniques_clos);
  const dureeClos = somme(lignes, (l) => (num(l.mttr_heures) ?? 0) * l.arrets_techniques_clos);
  return {
    engins: lignes.length,
    enginsAvecPostes: avec.length,
    heuresRequises: avec.length ? arrondi(req, 2) : null,
    dm: req > 0 ? arrondi(Math.max(0, 1 - tech / req) * 100) : null,
    do: req > 0 ? arrondi(Math.max(0, 1 - tout / req) * 100) : null,
    loueur: req > 0 ? arrondi((loueur / req) * 100) : null,
    cbg: aPart((l) => l.heures_arret_cbg),
    partagee: aPart((l) => l.heures_arret_partagee),
    arretsNonClasses: somme(lignes, (l) => l.arrets_non_classes),
    heuresMarche: marche === null ? null : arrondi(marche, 2),
    pannes: somme(lignes, (l) => l.pannes),
    mtbf: marche !== null && pannesMesurees > 0 ? arrondi(marche / pannesMesurees) : null,
    mttr: clos > 0 ? arrondi(dureeClos / clos) : null,
  };
};

/** Synthese par categorie d'engin (type du referentiel), triee par libelle. */
export const parCategorie = (lignes: LigneDisponibilite[]) => {
  const groupes = new Map<string, LigneDisponibilite[]>();
  for (const l of lignes) {
    const cle = l.categorie || 'Sans catégorie';
    groupes.set(cle, [...(groupes.get(cle) ?? []), l]);
  }
  return [...groupes.entries()].sort((a, b) => a[0].localeCompare(b[0]))
    .map(([categorie, ls]) => ({ categorie, ...syntheseDisponibilite(ls) }));
};

export interface LigneCout {
  vehicle_id: string | null;
  registration: string | null;
  poste: 'location' | 'autres_factures' | 'carburant' | 'pneus' | 'maintenance' | 'couts_directs' | 'budget';
  nature: 'reel' | 'contractuel' | 'estime' | 'budgete';
  statut: 'mesure' | 'sans_objet' | 'non_calculable';
  montant: number | null;
  devise: string | null;
  base: 'HT' | 'TTC' | null;
  quantite: number | null;
  unite: string | null;
  raison: string | null;
  source: string;
}

export const POSTES_COUT: Record<LigneCout['poste'], string> = {
  location: 'Location',
  autres_factures: 'Autres factures',
  carburant: 'Carburant',
  pneus: 'Pneus',
  maintenance: 'Maintenance KOGON',
  couts_directs: 'Coûts saisis',
  budget: 'Budget',
};

/** Cellule d'un poste : montant et devise, « sans objet » ou « non calculable ». */
export const texteCout = (lignes: LigneCout[], format: (n: number) => string) => {
  if (lignes.length === 0) return { texte: '—', detail: null as string | null, teinte: 'gris' as const };
  const nc = lignes.find((l) => l.statut === 'non_calculable');
  if (nc) return { texte: 'Non calculable', detail: nc.raison, teinte: 'orange' as const };
  const mesures = lignes.filter((l) => l.statut === 'mesure' && l.devise);
  if (mesures.length === 0) return { texte: 'Sans objet', detail: lignes[0].raison, teinte: 'gris' as const };
  return {
    texte: mesures.map((l) => `${format(Number(l.montant))} ${l.devise} ${l.base ?? ''}`.trim()).join(' · '),
    detail: null,
    teinte: 'vert' as const,
  };
};

/** Dates AAAA-MM-JJ des `jours` derniers jours, aujourd'hui compris. */
export const bornesJours = (jours: number, aujourdhui = new Date()) => {
  const fin = aujourdhui.toISOString().slice(0, 10);
  const debut = new Date(aujourdhui.getTime() - (jours - 1) * 86_400_000).toISOString().slice(0, 10);
  return { debut, fin };
};
