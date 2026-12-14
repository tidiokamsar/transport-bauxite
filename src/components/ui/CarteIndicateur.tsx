import type { ReactNode } from 'react';
import {
  AlertTriangle, BarChart3, Banknote, CalendarCheck, Clock, Fuel, Gauge, Package, Route, Scale, ShieldCheck, Target, Truck, Users, Wrench,
  type LucideIcon,
} from 'lucide-react';
import { OrigineChiffre } from './InfoBulle';
import { NIVEAUX_VERITE, type NiveauVerite } from './niveauxVerite';

// Carte d'indicateur commune (CDC 8) : chaque chiffre affiche sa periode, sa
// source, sa fiabilite et son heure. Valeur absente (null) = « Sans données »,
// jamais 0 ni une valeur supposee. Aucun calcul ici : le module fournit la
// valeur lue ou calculee par le serveur.
//
// Dessin des maquettes du proprietaire (D-286) : carte teintee, icone dans
// une pastille ronde a gauche, libelle en gras, grande valeur, source en
// pastille avec un point. Teinte et icone par defaut se deduisent du libelle
// (presentation seulement, aucune donnee) ; un ecart (accent) impose sa teinte.

export interface CarteIndicateurProps {
  libelle: string;
  /** Valeur deja formatee ; null ou undefined = sans donnees. */
  valeur: ReactNode | null | undefined;
  unite?: string;
  /** Periode couverte (ex. « Aujourd'hui », « 01/11 au 30/11/2026 »). */
  periode: string;
  /** Table, vue ou fonction serveur lue. */
  source: string;
  /** Heure de la lecture ; null = jamais lue. */
  heure?: Date | null;
  /** Niveau de verite de la valeur (doc 18, 2.5). */
  fiabilite?: NiveauVerite;
  /** Libelle du niveau, s'il differe du libelle par defaut. */
  libelleFiabilite?: string;
  icone?: ReactNode;
  /** Ligne d'explication sous la valeur. */
  detail?: ReactNode;
  /** Lien vers l'ecran de detail. */
  vers?: string;
  /** Mise en avant d'un ecart : teinte et bordure. */
  accent?: 'aucun' | 'attention' | 'danger' | 'succes';
  /** Teinte de la carte ; deduite du libelle si absente. */
  teinte?: TeinteCarte;
  testId?: string;
}

export type TeinteCarte = 'orange' | 'bleu' | 'vert' | 'violet' | 'rouge' | 'ambre' | 'ciel' | 'gris';

export const TEINTES_CARTE: Record<TeinteCarte, { fond: string; pastille: string; icone: string }> = {
  // Teintes echantillonnees sur les maquettes du proprietaire (D-286, image Carburant).
  orange: { fond: 'bg-[#fff1e6] dark:bg-surface', pastille: 'bg-orange-100 dark:bg-orange-500/15', icone: 'text-[#ea6102] dark:text-orange-400' },
  bleu: { fond: 'bg-[#e8f1fe] dark:bg-surface', pastille: 'bg-sky-100 dark:bg-sky-500/15', icone: 'text-[#1f6fe5] dark:text-sky-400' },
  vert: { fond: 'bg-[#e5faec] dark:bg-surface', pastille: 'bg-emerald-100 dark:bg-emerald-500/15', icone: 'text-[#16a34a] dark:text-emerald-400' },
  violet: { fond: 'bg-[#efeafd] dark:bg-surface', pastille: 'bg-violet-100 dark:bg-violet-500/15', icone: 'text-[#7c3aed] dark:text-violet-400' },
  rouge: { fond: 'bg-[#feeceb] dark:bg-surface', pastille: 'bg-rose-100 dark:bg-rose-500/15', icone: 'text-[#dc2626] dark:text-rose-400' },
  ambre: { fond: 'bg-[#fef4ea] dark:bg-surface', pastille: 'bg-amber-100 dark:bg-amber-500/15', icone: 'text-[#f59e0b] dark:text-amber-400' },
  ciel: { fond: 'bg-[#ecf1fd] dark:bg-surface', pastille: 'bg-blue-100 dark:bg-blue-500/15', icone: 'text-[#1f6fe5] dark:text-blue-400' },
  gris: { fond: 'bg-surface', pastille: 'bg-surface-2', icone: 'text-texte-2' },
};

const REGLES: [RegExp, LucideIcon, TeinteCarte][] = [
  [/alerte|anomal|écart|ecart|exception|litige|incident|risque|bloqu/i, AlertTriangle, 'rouge'],
  [/carburant|gasoil|litre|plein|cuve/i, Fuel, 'ambre'],
  [/co[uû]t|montant|factur|cr[ée]ance|recouvr|paiement|revenu|usd|gnf|prix|tarif/i, Banknote, 'violet'],
  [/tonn|pes[ée]e|net |cbg|rapproch|admissible|d[ée]clar/i, Scale, 'orange'],
  [/km|kilom|distance/i, Gauge, 'bleu'],
  [/voyage|rotation|trajet|livr/i, Route, 'bleu'],
  [/camion|engin|v[ée]hicule|flotte|parc|disponib/i, Truck, 'vert'],
  [/pneu|stock|pi[èe]ce|article/i, Package, 'ambre'],
  [/maintenance|immobil|panne|intervention|r[ée]par/i, Wrench, 'rouge'],
  [/chauffeur|agent|personnel|employ|pr[ée]sence/i, Users, 'violet'],
  [/temps|dur[ée]e|d[ée]lai|attente|heure|cycle/i, Clock, 'bleu'],
  [/taux|r[ée]alisation|objectif|%|couverture|performance/i, Target, 'vert'],
  [/valid|contr[ôo]l|conform|hse|s[ée]curit/i, ShieldCheck, 'vert'],
  [/plan|poste|shift/i, CalendarCheck, 'orange'],
];

/** Icone et teinte par defaut d'un indicateur, d'apres son libelle. */
export const styleCarte = (libelle: string): { Icone: LucideIcon; teinte: TeinteCarte } => {
  const r = REGLES.find(([re]) => re.test(libelle));
  return r ? { Icone: r[1], teinte: r[2] } : { Icone: BarChart3, teinte: 'orange' };
};

const TEINTE_ACCENT = { attention: 'ambre', danger: 'rouge', succes: 'vert' } as const;
const BORDURE_ACCENT = {
  aucun: 'border-bordure',
  attention: 'border-attention-point/70',
  danger: 'border-danger-point/70',
  succes: 'border-succes-point/70',
} as const;

const POINTS: Record<NiveauVerite, string> = {
  officiel: 'bg-succes-point', valide: 'bg-succes-point', calcule: 'bg-succes-point', saisi: 'bg-attention-point', provisoire: 'bg-attention-point',
  estime: 'bg-attention-point', en_file: 'bg-attention-point', ancien: 'bg-danger-point', simule: 'bg-info-point', absent: 'bg-texte-3',
};

const heureCourte = (d: Date) => d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });

export const CarteIndicateur = ({
  libelle, valeur, unite, periode, source, heure, fiabilite, libelleFiabilite, icone, detail, vers, accent = 'aucun', teinte, testId,
}: CarteIndicateurProps) => {
  const absente = valeur === null || valeur === undefined || valeur === '';
  const deduit = styleCarte(libelle);
  const t = TEINTES_CARTE[teinte ?? (accent !== 'aucun' ? TEINTE_ACCENT[accent] : deduit.teinte)];
  const Icone = deduit.Icone;
  const corps = (
    <>
      <div className="flex items-start gap-3">
        <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${t.pastille} ${t.icone}`} aria-hidden="true">
          {icone ?? <Icone className="h-5 w-5" strokeWidth={2} />}
        </span>
        <div className="min-w-0 flex-1">
          <p className="text-sm font-semibold leading-snug text-texte">{libelle}</p>
          <p className="mt-1 flex items-baseline gap-1.5">
            {absente
              ? <span className="text-base font-semibold text-texte-3">Sans données</span>
              : <><span className="text-2xl font-extrabold tabular-nums tracking-tight text-texte sm:text-[1.7rem]">{valeur}</span>{unite && <span className="text-sm font-semibold text-texte-2">{unite}</span>}</>}
          </p>
          {detail && <div className="mt-0.5 text-xs text-texte-3">{detail}</div>}
        </div>
      </div>
      <div className="mt-3 space-y-1 text-xs text-texte-3">
        <span className="inline-flex max-w-full items-center gap-1.5 rounded-full bg-surface px-2 py-0.5 font-medium text-texte-2 ring-1 ring-bordure"
          title={fiabilite ? NIVEAUX_VERITE[absente ? 'absent' : fiabilite].signification : undefined}>
          <span className={`h-2 w-2 shrink-0 rounded-full ${POINTS[absente ? 'absent' : fiabilite ?? 'calcule']}`} aria-hidden="true" />
          {fiabilite && <span>{absente ? 'Sans données' : libelleFiabilite ?? NIVEAUX_VERITE[fiabilite].libelle}</span>}
          {fiabilite && <span aria-hidden="true">·</span>}
          <OrigineChiffre source={source} question="Source" />
        </span>
        <p className="truncate" title={`${periode} · ${heure ? `lu à ${heureCourte(heure)}` : 'non lu'}`}>{periode} · {heure ? `lu à ${heureCourte(heure)}` : 'non lu'}</p>
      </div>
    </>
  );
  const classes = `block min-w-0 rounded-2xl border p-4 shadow-carte ${t.fond} ${BORDURE_ACCENT[accent]}`;
  return vers
    ? <a href={vers} data-testid={testId} className={`${classes} transition hover:border-bordure-forte hover:shadow-flottant`}>{corps}</a>
    : <section data-testid={testId} aria-label={libelle} className={classes}>{corps}</section>;
};
