import type { ReactNode } from 'react';
import { TEINTES_CARTE, styleCarte, type TeinteCarte } from './CarteIndicateur';

// Tuile d'indicateur des maquettes du proprietaire (D-286, image Carburant) :
// fond teinte, icone de couleur sans pastille, libelle en gras, grande
// valeur, une ligne de detail. La provenance (source, fiabilite, heure ;
// CDC 8) n'encombre pas la tuile : elle est portee par l'infobulle et lue
// par les lecteurs d'ecran (`source`). Valeur null = « Sans données », jamais
// 0 ; undefined = lecture en cours.

export const TuileIndicateur = ({ libelle, valeur, unite, detail, teinte, icone, vers, testId, source }: {
  libelle: string;
  valeur: ReactNode | null | undefined;
  unite?: string;
  detail?: ReactNode;
  teinte?: TeinteCarte;
  icone?: ReactNode;
  vers?: string;
  testId?: string;
  /** Provenance (source, fiabilite, heure), en infobulle et pour les lecteurs d'ecran. */
  source?: string;
}) => {
  const enCours = valeur === undefined;
  const absente = valeur === null || valeur === '';
  // Un texte (« Données insuffisantes ») s'affiche en taille courante, pas en chiffre.
  const texte = typeof valeur === 'string' && /[a-zA-ZÀ-ÿ]{4,}/.test(valeur.replace(/(GNF|USD|EUR)/g, ''));
  const deduit = styleCarte(libelle);
  const t = TEINTES_CARTE[teinte ?? deduit.teinte];
  const Icone = deduit.Icone;
  const corps = (
    <div className="flex items-center gap-3 tracking-[-0.01em]">
      <span className={`flex h-9 w-9 shrink-0 items-center justify-center ${t.icone} [&>svg]:h-[34px] [&>svg]:w-[34px]`} aria-hidden="true">
        {icone ?? <Icone strokeWidth={1.8} />}
      </span>
      <div className="min-w-0">
        <p className="text-[13.5px] font-semibold leading-snug text-texte">{libelle}</p>
        <p className="flex flex-wrap items-baseline gap-x-1.5">
          {enCours
            ? <span className="my-1 h-6 w-16 animate-pulse rounded-lg bg-white/70" role="status" aria-label="Lecture en cours" />
            : absente
            ? <span className="text-[17px] font-semibold leading-tight text-texte-3">Sans données</span>
            : texte ? <span className="text-sm font-bold text-texte-2">{valeur}</span>
            : <><span className="whitespace-nowrap text-[23px] font-extrabold leading-tight tabular-nums tracking-tight text-texte">{valeur}</span>{unite && <span className="text-sm font-semibold text-texte-2">{unite}</span>}</>}
        </p>
        {detail && <div className="text-[13px] leading-snug text-texte-2">{detail}</div>}
        {source && <span className="sr-only">Source : {source}</span>}
      </div>
    </div>
  );
  const classes = `block min-w-0 rounded-[14px] border border-white/70 px-3.5 py-3 shadow-carte ${t.fond}`;
  return vers
    ? <a href={vers} data-testid={testId} title={source} className={`${classes} transition hover:border-bordure-forte hover:shadow-flottant`}>{corps}</a>
    : <section data-testid={testId} aria-label={libelle} title={source} className={classes}>{corps}</section>;
};
