// Rapports standard (D-058) : logique pure de l'ecran Rapports et de
// l'ecran Couts. Les valeurs viennent des fonctions serveur ; ici on ne
// calcule que des bornes de periode, des regroupements et des libelles.
// Une valeur absente reste absente : jamais remplacee par 0.

export type TypeRapport = 'journalier' | 'shift' | 'hebdomadaire' | 'mensuel' | 'direction' | 'periode' | 'loueur' | 'client' | 'tickets' | 'disponibilite' | 'couts';

/** Contenu de `rapport_periodique` (D-253) : exploitation, ou direction (J1 + J2). */
export type PorteeRapport = 'exploitation' | 'direction';

export interface LigneRapport {
  rang: number;
  section: string;
  indicateur: string;
  valeur: number | null;
  unite: string | null;
  manquants: number | null;
  source: string | null;
  remarque: string | null;
}

export const RAPPORTS: Record<TypeRapport, { libelle: string; description: string; fonction: string }> = {
  journalier: { libelle: 'Rapport journalier', description: 'Exploitation d\'un jour : rotations, tonnage provisoire et retenu, temps de cycle, tickets CBG, carburant, incidents et immobilisations', fonction: 'rapport_periodique' },
  shift: { libelle: 'Rapport de shift', description: 'Bilan figé du poste, équipe, événements et voyages du shift', fonction: 'rapport_shift' },
  hebdomadaire: { libelle: 'Rapport hebdomadaire', description: 'Exploitation d\'une semaine du lundi au dimanche : mêmes indicateurs que le rapport journalier', fonction: 'rapport_periodique' },
  mensuel: { libelle: 'Rapport mensuel', description: 'Indicateurs du mois et tableau jour par jour', fonction: 'rapport_mensuel' },
  direction: { libelle: 'Rapport mensuel de direction', description: 'Mois civil, J1 et J2 : production, tonnage retenu, cycle, registre carburant, facturation CBG, encaissements et créances, Neemba, coût par tonne', fonction: 'rapport_periodique' },
  periode: { libelle: 'Rapport sur période libre', description: 'Exploitation ou direction sur une période choisie (un an au plus)', fonction: 'rapport_periodique' },
  loueur: { libelle: 'Rapport loueur (Neemba)', description: 'Heures pointées, immobilisations, interventions et factures contrôlées', fonction: 'rapport_loueur' },
  client: { libelle: 'Rapport client (CBG)', description: 'Tonnes livrées et acceptées, tickets, relevés et écarts, factures émises', fonction: 'rapport_client' },
  tickets: { libelle: 'Tickets non rapprochés', description: 'Voyages livrés sans ticket CBG, écarts du relevé CBG non décidés ou en litige, voyages sans tare', fonction: 'rapport_tickets_non_rapproches' },
  disponibilite: { libelle: 'Disponibilité des engins', description: 'Disponibilité mécanique et opérationnelle sur les heures des postes, utilisation, MTBF et MTTR sur heures de marche', fonction: 'rapport_disponibilite' },
  couts: { libelle: 'Coût par engin', description: 'Coûts par poste, nature et devise ; total et ratios publiés seulement sur données mesurées', fonction: 'rapport_couts_engin' },
};

/** Periode [debut, fin] couverte par les parametres du rapport, ou null. */
export const periodeRapport = (
  type: TypeRapport,
  p: { jour: string; mois: string; debut: string; fin: string; semaine?: string },
): { debut: string; fin: string } | null => {
  switch (type) {
    case 'journalier': return /^\d{4}-\d{2}-\d{2}$/.test(p.jour) ? { debut: p.jour, fin: p.jour } : null;
    case 'hebdomadaire': return bornesSemaine(p.semaine ?? '');
    case 'mensuel':
    case 'direction': return bornesMois(p.mois);
    case 'shift': return null;
    default: return periodeValide(p.debut, p.fin) ? { debut: p.debut, fin: p.fin } : null;
  }
};

/** Rapports calcules sur une periode du ... au ... */
export const rapportSurPeriode = (type: TypeRapport) =>
  type === 'periode' || type === 'loueur' || type === 'client' || type === 'tickets' || type === 'disponibilite' || type === 'couts';

/** Rapports que `figer_rapport` accepte (contrainte de `rapports_figes`). */
export const rapportFigeable = (type: TypeRapport) =>
  type === 'journalier' || type === 'shift' || type === 'mensuel' || type === 'loueur' || type === 'client';

const deuxChiffres = (n: number) => String(n).padStart(2, '0');
const isoJour = (a: number, m: number, j: number) => `${a}-${deuxChiffres(m)}-${deuxChiffres(j)}`;

/** Premier et dernier jour d'un mois « AAAA-MM ». */
export const bornesMois = (mois: string): { debut: string; fin: string } | null => {
  const m = /^(\d{4})-(\d{2})$/.exec(mois);
  if (!m) return null;
  const annee = Number(m[1]);
  const numero = Number(m[2]);
  if (numero < 1 || numero > 12) return null;
  const dernier = new Date(Date.UTC(annee, numero, 0)).getUTCDate();
  return { debut: isoJour(annee, numero, 1), fin: isoJour(annee, numero, dernier) };
};

const JOUR_MS = 86_400_000;
const lundiSemaine1 = (annee: number) => {
  // Le 4 janvier est toujours en semaine 1 (ISO 8601).
  const quatre = Date.UTC(annee, 0, 4);
  return quatre - ((new Date(quatre).getUTCDay() + 6) % 7) * JOUR_MS;
};
const isoDate = (t: number) => new Date(t).toISOString().slice(0, 10);

/** Lundi et dimanche d'une semaine ISO « AAAA-Www » (champ type="week"). */
export const bornesSemaine = (semaine: string): { debut: string; fin: string } | null => {
  const m = /^(\d{4})-W(\d{2})$/.exec(semaine);
  if (!m) return null;
  const annee = Number(m[1]);
  const numero = Number(m[2]);
  if (numero < 1 || numero > 53) return null;
  const lundi = lundiSemaine1(annee) + (numero - 1) * 7 * JOUR_MS;
  // Semaine 53 seulement pour une annee qui en compte 53.
  if (lundi >= lundiSemaine1(annee + 1)) return null;
  return { debut: isoDate(lundi), fin: isoDate(lundi + 6 * JOUR_MS) };
};

/** Semaine ISO « AAAA-Www » d'une date AAAA-MM-JJ. */
export const semaineDe = (jour: string): string => {
  const t = Date.parse(`${jour}T00:00:00Z`);
  const jeudi = t + (3 - ((new Date(t).getUTCDay() + 6) % 7)) * JOUR_MS;
  const annee = new Date(jeudi).getUTCFullYear();
  const numero = 1 + Math.floor((jeudi - Date.UTC(annee, 0, 1)) / (7 * JOUR_MS));
  return `${annee}-W${String(numero).padStart(2, '0')}`;
};

/** Nombre de jours entre deux dates AAAA-MM-JJ (fin - debut). */
export const dureeJours = (debut: string, fin: string) =>
  Math.round((Date.parse(`${fin}T00:00:00Z`) - Date.parse(`${debut}T00:00:00Z`)) / JOUR_MS);

/** Periode valide : deux dates AAAA-MM-JJ, debut <= fin. */
export const periodeValide = (debut: string, fin: string) =>
  /^\d{4}-\d{2}-\d{2}$/.test(debut) && /^\d{4}-\d{2}-\d{2}$/.test(fin) && debut <= fin;

/** Arguments de la fonction serveur du rapport, ou null si incomplets. */
export const argumentsRapport = (
  type: TypeRapport,
  p: { jour: string; mois: string; debut: string; fin: string; site: string; poste: string; semaine?: string; portee?: PorteeRapport },
): Record<string, string | null> | null => {
  const site = p.site || null;
  switch (type) {
    case 'journalier':
      return /^\d{4}-\d{2}-\d{2}$/.test(p.jour) ? { p_debut: p.jour, p_fin: p.jour, p_site: site, p_portee: 'exploitation' } : null;
    case 'hebdomadaire': {
      const b = bornesSemaine(p.semaine ?? '');
      return b ? { p_debut: b.debut, p_fin: b.fin, p_site: site, p_portee: 'exploitation' } : null;
    }
    case 'direction': {
      const b = bornesMois(p.mois);
      return b ? { p_debut: b.debut, p_fin: b.fin, p_site: site, p_portee: 'direction' } : null;
    }
    case 'periode':
      return periodeValide(p.debut, p.fin) && dureeJours(p.debut, p.fin) <= 366
        ? { p_debut: p.debut, p_fin: p.fin, p_site: site, p_portee: p.portee ?? 'exploitation' } : null;
    case 'mensuel': {
      const b = bornesMois(p.mois);
      return b ? { p_mois: b.debut, p_site: site } : null;
    }
    case 'shift':
      return p.poste ? { p_poste: p.poste } : null;
    case 'loueur':
    case 'client':
    case 'tickets':
    case 'disponibilite':
    case 'couts':
      return periodeValide(p.debut, p.fin) ? { p_debut: p.debut, p_fin: p.fin, p_site: site } : null;
  }
};

const nombre = new Intl.NumberFormat('fr-FR', { maximumFractionDigits: 3 });

/** Valeur affichable : nombre et unite, ou la remarque du serveur. */
export const texteValeur = (l: LigneRapport): string => {
  if (l.valeur === null || l.valeur === undefined) return l.remarque ?? 'Sans données';
  const v = nombre.format(Number(l.valeur));
  return l.unite ? `${v} ${l.unite}` : v;
};

/** Rapport sans aucune donnee : aucune valeur renseignee et non nulle. */
export const rapportVide = (lignes: LigneRapport[] | null) =>
  !lignes || lignes.every((l) => l.valeur === null || Number(l.valeur) === 0);

/** Lignes regroupees par section, dans l'ordre des rangs. */
export const grouperParSection = (lignes: LigneRapport[]) => {
  const sections: { section: string; lignes: LigneRapport[] }[] = [];
  for (const l of [...lignes].sort((a, b) => a.rang - b.rang)) {
    const derniere = sections[sections.length - 1];
    if (derniere && derniere.section === l.section) derniere.lignes.push(l);
    else sections.push({ section: l.section, lignes: [l] });
  }
  return sections;
};

/** Lignes pour l'export CSV et l'impression (valeur brute, vide si absente). */
export const lignesExport = (lignes: LigneRapport[]) =>
  [...lignes].sort((a, b) => a.rang - b.rang).map((l) => ({
    Section: l.section,
    Indicateur: l.indicateur,
    Valeur: l.valeur === null || l.valeur === undefined ? '' : Number(l.valeur),
    Unité: l.unite ?? '',
    'Sans mesure': l.manquants ?? '',
    Remarque: l.remarque ?? '',
    Source: l.source ?? '',
  }));

const dateFr = (iso: string) => iso.split('-').reverse().join('/');

/** Titre du rapport pour l'ecran, l'impression et le nom de fichier. */
export const titreRapport = (
  type: TypeRapport,
  p: { jour: string; mois: string; debut: string; fin: string; site?: string | null; poste?: string | null; semaine?: string; portee?: PorteeRapport },
) => {
  const lieu = p.site ? ` · ${p.site}` : ' · tous les sites du périmètre';
  switch (type) {
    case 'journalier': return `${RAPPORTS.journalier.libelle} du ${dateFr(p.jour)}${lieu}`;
    case 'mensuel': return `${RAPPORTS.mensuel.libelle} ${p.mois.split('-').reverse().join('/')}${lieu}`;
    case 'direction': return `${RAPPORTS.direction.libelle} ${p.mois.split('-').reverse().join('/')}${lieu}`;
    case 'hebdomadaire': {
      const b = bornesSemaine(p.semaine ?? '');
      const [annee, numero] = (p.semaine ?? '').split('-W');
      return `${RAPPORTS.hebdomadaire.libelle} semaine ${numero ?? '?'} de ${annee || '?'}${b ? ` (du ${dateFr(b.debut)} au ${dateFr(b.fin)})` : ''}${lieu}`;
    }
    case 'periode':
      return `Rapport ${p.portee === 'direction' ? 'de direction' : 'd\'exploitation'} du ${dateFr(p.debut)} au ${dateFr(p.fin)}${lieu}`;
    case 'shift': return `${RAPPORTS.shift.libelle}${p.poste ? ` · ${p.poste}` : ''}`;
    default: return `${RAPPORTS[type].libelle} du ${dateFr(p.debut)} au ${dateFr(p.fin)}${lieu}`;
  }
};

/** Nom de fichier sans accent ni espace. */
export const nomFichier = (titre: string) =>
  titre.normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');

export interface Cout { amount: number; devise: string | null; statut: string; categorie: string | null }

/** Totaux des couts non annules, par devise (jamais additionnes entre devises). */
export const totauxParDevise = (couts: Cout[]) => {
  const totaux = new Map<string, { montant: number; nombre: number }>();
  for (const c of couts) {
    if (c.statut !== 'enregistre') continue;
    const cle = c.devise ?? 'Devise non renseignée';
    const t = totaux.get(cle) ?? { montant: 0, nombre: 0 };
    t.montant += Number(c.amount);
    t.nombre += 1;
    totaux.set(cle, t);
  }
  return [...totaux.entries()].map(([devise, t]) => ({ devise, ...t })).sort((a, b) => a.devise.localeCompare(b.devise));
};

/** Repartition par categorie et devise des couts non annules. */
export const repartitionParCategorie = (couts: Cout[]) => {
  const parts = new Map<string, { categorie: string; devise: string; montant: number }>();
  for (const c of couts) {
    if (c.statut !== 'enregistre') continue;
    const categorie = c.categorie ?? 'Sans catégorie';
    const devise = c.devise ?? 'Devise non renseignée';
    const cle = `${categorie}|${devise}`;
    const p = parts.get(cle) ?? { categorie, devise, montant: 0 };
    p.montant += Number(c.amount);
    parts.set(cle, p);
  }
  return [...parts.values()].sort((a, b) => a.devise.localeCompare(b.devise) || b.montant - a.montant);
};

/** Saisie d'une depense complete : date non future, montant positif, devise ISO. */
export const depenseValide = (d: { date: string; description: string; montant: string; devise: string }, aujourdhui: string) => {
  const montant = Number(d.montant.replace(',', '.'));
  return /^\d{4}-\d{2}-\d{2}$/.test(d.date) && d.date <= aujourdhui && d.description.trim() !== ''
    && Number.isFinite(montant) && montant > 0 && /^[A-Z]{3}$/.test(d.devise);
};
