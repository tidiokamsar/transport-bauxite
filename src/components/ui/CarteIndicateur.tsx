import type { ReactNode } from 'react';
import { BadgeVerite } from './Verite';
import { OrigineChiffre } from './InfoBulle';
import type { NiveauVerite } from './niveauxVerite';

// Carte d'indicateur commune (refonte visuelle, D-222 proposee ; CDC 8) :
// chaque chiffre affiche sa periode, sa source, sa fiabilite et son heure
// (source repliee sous « D'où vient ce chiffre ? », lot S2, D-261 proposee).
// Valeur absente (null) = « Sans données », jamais 0 ni une valeur supposee.
// Aucun calcul ici : le module fournit la valeur lue ou calculee par le
// serveur. Utilisable par les tableaux de bord et les syntheses de liste.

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
  /** Mise en avant d'un ecart : bordure gauche de la teinte. */
  accent?: 'aucun' | 'attention' | 'danger' | 'succes';
  testId?: string;
}

const ACCENTS = {
  aucun: '',
  attention: 'border-l-4 border-l-attention-point',
  danger: 'border-l-4 border-l-danger-point',
  succes: 'border-l-4 border-l-succes-point',
} as const;

const heureCourte = (d: Date) => d.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' });

export const CarteIndicateur = ({
  libelle, valeur, unite, periode, source, heure, fiabilite, libelleFiabilite, icone, detail, vers, accent = 'aucun', testId,
}: CarteIndicateurProps) => {
  const absente = valeur === null || valeur === undefined || valeur === '';
  const corps = (
    <>
      <div className="flex items-start justify-between gap-2">
        <p className="text-xs font-semibold uppercase tracking-wide text-texte-2">{libelle}</p>
        {icone && <span className="shrink-0 text-texte-3" aria-hidden="true">{icone}</span>}
      </div>
      <p className="mt-2 flex items-baseline gap-1.5">
        {absente
          ? <span className="text-base font-semibold text-texte-3">Sans données</span>
          : <><span className="text-2xl font-bold tabular-nums tracking-tight text-texte sm:text-3xl">{valeur}</span>{unite && <span className="text-sm font-medium text-texte-3">{unite}</span>}</>}
      </p>
      {detail && <div className="mt-1 text-xs text-texte-3">{detail}</div>}
      <div className="mt-3 flex flex-wrap items-center gap-x-2 gap-y-1 border-t border-bordure pt-2 text-xs text-texte-3">
        {fiabilite && <BadgeVerite niveau={absente ? 'absent' : fiabilite} libelle={absente ? undefined : libelleFiabilite} />}
        <span>{periode}</span>
        <span aria-hidden="true">·</span>
        <OrigineChiffre source={source} />
        <span aria-hidden="true">·</span>
        <span>{heure ? `lu à ${heureCourte(heure)}` : 'non lu'}</span>
      </div>
    </>
  );
  const classes = `block min-w-0 rounded-xl border border-bordure bg-surface p-4 shadow-carte ${ACCENTS[accent]}`;
  return vers
    ? <a href={vers} data-testid={testId} className={`${classes} transition hover:border-bordure-forte hover:shadow-flottant`}>{corps}</a>
    : <section data-testid={testId} aria-label={libelle} className={classes}>{corps}</section>;
};
