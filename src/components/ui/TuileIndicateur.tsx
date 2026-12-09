import type { ReactNode } from 'react';
import { TEINTES_CARTE, styleCarte, type TeinteCarte } from './CarteIndicateur';

// Tuile de synthese des maquettes (D-286) pour les compteurs d'une liste
// (postes actifs, engins immobilises...) : meme dessin que CarteIndicateur
// (teinte, icone ronde, libelle en gras, grande valeur), sans la ligne de
// provenance, que l'ecran porte deja sous sa synthese. Valeur null =
// « Sans données », jamais 0 ; undefined = lecture en cours.

export const TuileIndicateur = ({ libelle, valeur, unite, detail, teinte, icone, vers, testId }: {
  libelle: string;
  valeur: ReactNode | null | undefined;
  unite?: string;
  detail?: ReactNode;
  teinte?: TeinteCarte;
  icone?: ReactNode;
  vers?: string;
  testId?: string;
}) => {
  const enCours = valeur === undefined;
  const absente = valeur === null || valeur === '';
  // Un texte (« Données insuffisantes ») s'affiche en taille courante, pas en chiffre.
  const texte = typeof valeur === 'string' && /[a-zA-ZÀ-ÿ]{4,}/.test(valeur.replace(/(GNF|USD|EUR)/g, ''));
  const deduit = styleCarte(libelle);
  const t = TEINTES_CARTE[teinte ?? deduit.teinte];
  const Icone = deduit.Icone;
  const corps = (
    <div className="flex items-center gap-3">
      <span className={`flex h-11 w-11 shrink-0 items-center justify-center rounded-full ${t.pastille} ${t.icone}`} aria-hidden="true">
        {icone ?? <Icone className="h-5 w-5" strokeWidth={2} />}
      </span>
      <div className="min-w-0">
        <p className="text-sm font-semibold leading-snug text-texte">{libelle}</p>
        <p className="flex items-baseline gap-1.5">
          {enCours
            ? <span className="h-7 w-16 animate-pulse rounded-lg bg-surface-2" role="status" aria-label="Lecture en cours" />
            : absente
            ? <span className="text-base font-semibold text-texte-3">Sans données</span>
            : texte ? <span className="text-sm font-bold text-texte-2">{valeur}</span>
            : <><span className="text-2xl font-extrabold tabular-nums tracking-tight text-texte">{valeur}</span>{unite && <span className="text-sm font-semibold text-texte-2">{unite}</span>}</>}
        </p>
        {detail && <div className="text-xs text-texte-3">{detail}</div>}
      </div>
    </div>
  );
  const classes = `block min-w-0 rounded-2xl border border-bordure p-4 shadow-carte ${t.fond}`;
  return vers
    ? <a href={vers} data-testid={testId} className={`${classes} transition hover:border-bordure-forte hover:shadow-flottant`}>{corps}</a>
    : <section data-testid={testId} aria-label={libelle} className={classes}>{corps}</section>;
};
