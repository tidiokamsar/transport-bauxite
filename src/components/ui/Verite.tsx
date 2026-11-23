import type { ReactNode } from 'react';
import { BadgeCheck, CheckCircle2, CircleDashed, Clock, CloudOff, FlaskConical, Hourglass, Minus, Sigma, Waves } from 'lucide-react';
import { CLASSES_VERITE, NIVEAUX_VERITE, veriteTonnage, type NiveauVerite, type VeriteValeur } from './niveauxVerite';

// Rendu visible des niveaux de verite (lot T4, doc 18 section 2.5) : icone
// et libelle toujours, jamais la couleur seule. Le niveau « estime » est
// visible et toujours etiquete « non facturable » (KD-21).

const ICONES: Record<NiveauVerite, typeof Minus> = {
  officiel: BadgeCheck,
  valide: CheckCircle2,
  saisi: CircleDashed,
  provisoire: Hourglass,
  estime: Waves,
  calcule: Sigma,
  en_file: CloudOff,
  ancien: Clock,
  simule: FlaskConical,
  absent: Minus,
};

/** Pastille de niveau de verite, reutilisable dans une liste, une tuile ou une legende. */
export const BadgeVerite = ({ niveau, libelle, signification, className = '' }: {
  niveau: NiveauVerite;
  libelle?: string;
  /** Sens precis (infobulle) ; par defaut celui du niveau. */
  signification?: string;
  className?: string;
}) => {
  const Icone = ICONES[niveau];
  const def = NIVEAUX_VERITE[niveau];
  return (
    <span title={signification ?? def.signification} data-verite={niveau}
      className={`inline-flex items-center gap-1 rounded-md px-1.5 py-0.5 text-xs font-semibold ${CLASSES_VERITE[niveau]} ${niveau === 'simule' ? 'border border-dashed border-current' : ''} ${className}`}>
      <Icone className="h-3 w-3 shrink-0" aria-hidden="true" />
      {libelle ?? def.libelle}
    </span>
  );
};

/**
 * Valeur qualifiee : la valeur, puis sa pastille (sauf officiel et valide,
 * rendus normalement). `absent` affiche « Sans données », jamais 0.
 */
export const Verite = ({ niveau, source, heure, children }: {
  niveau: NiveauVerite;
  /** Table, vue ou regle d'origine (infobulle). */
  source?: string;
  heure?: Date | null;
  children?: ReactNode;
}) => {
  const def = NIVEAUX_VERITE[niveau];
  if (niveau === 'absent') return <BadgeVerite niveau="absent" />;
  const details = [def.signification, source && `Source : ${source}`, heure && `Heure : ${heure.toLocaleString('fr-FR')}`].filter(Boolean).join('\n');
  return (
    <span title={details} className={`inline-flex flex-wrap items-center gap-1.5 ${niveau === 'ancien' ? 'opacity-70' : ''}`}>
      <span className={`tabular-nums ${def.italique ? 'italic' : ''}`}>{children}</span>
      {niveau !== 'officiel' && niveau !== 'valide' && <BadgeVerite niveau={niveau} />}
    </span>
  );
};

/**
 * Tonnage qualifie (lot T4 restes) : la valeur et sa pastille (Retenu,
 * Provisoire) ; sans valeur, la pastille « Sans poids » ou « Exclu », jamais 0.
 */
export const TonnageVerite = ({ valeur, nature, decimales = 1, source = 'v_tonnage_voyages' }: {
  valeur: number | null | undefined;
  nature: string | null | undefined;
  decimales?: number;
  source?: string;
}) => {
  const v = veriteTonnage(valeur === null || valeur === undefined ? (nature === 'exclu' ? 'exclu' : null) : nature);
  if (valeur === null || valeur === undefined || v.niveau === 'absent') return <BadgeVerite niveau="absent" libelle={v.libelle} />;
  const texte = `${valeur.toLocaleString('fr-FR', { minimumFractionDigits: decimales, maximumFractionDigits: decimales })} t`;
  return (
    <span title={`${NIVEAUX_VERITE[v.niveau].signification}\nSource : ${source}`} className="inline-flex flex-wrap items-center gap-1.5">
      <span className="font-semibold tabular-nums text-texte">{texte}</span>
      <BadgeVerite niveau={v.niveau} libelle={v.libelle} />
    </span>
  );
};

/**
 * Valeur qualifiee generique (kilometrage, carburant ; lot T4, D-211
 * proposee) : la valeur, son unite et sa pastille, toujours affichee (la
 * validation fait partie de l'information). Sans valeur, ou niveau
 * `absent` : la pastille « Sans données », jamais 0 ni valeur supposee.
 */
export const ValeurVerite = ({ valeur, unite, verite, decimales = 0, source, gras = true }: {
  valeur: number | null | undefined;
  unite: string;
  verite: VeriteValeur;
  decimales?: number;
  /** Table, vue ou fonction d'origine (infobulle). */
  source?: string;
  gras?: boolean;
}) => {
  if (valeur === null || valeur === undefined || !Number.isFinite(Number(valeur)) || verite.niveau === 'absent') {
    const absent = verite.niveau === 'absent' ? verite : veriteAbsente(verite);
    return <BadgeVerite niveau="absent" libelle={absent.libelle} signification={source ? `${absent.signification}\nSource : ${source}` : absent.signification} />;
  }
  const texte = `${Number(valeur).toLocaleString('fr-FR', { minimumFractionDigits: decimales, maximumFractionDigits: decimales })} ${unite}`;
  const def = NIVEAUX_VERITE[verite.niveau];
  return (
    <span title={[verite.signification, source && `Source : ${source}`].filter(Boolean).join('\n')} className="inline-flex flex-wrap items-center gap-1.5">
      <span className={`tabular-nums text-texte ${gras ? 'font-semibold' : ''} ${def.italique ? 'italic' : ''}`}>{texte}</span>
      <BadgeVerite niveau={verite.niveau} libelle={verite.libelle} signification={verite.signification} />
    </span>
  );
};

const veriteAbsente = (v: VeriteValeur): VeriteValeur => ({ niveau: 'absent', libelle: 'Sans données', signification: `Aucune valeur (${v.libelle.toLowerCase()})` });
