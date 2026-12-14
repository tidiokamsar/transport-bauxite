import type { ReactNode } from 'react';
import { Inbox } from 'lucide-react';
import { Badge, type TeinteStatut } from './Badge';
import { OrigineChiffre } from './InfoBulle';
import { styleCarte } from './CarteIndicateur';

// Briques d'interface de la charte SIGTB (maquettes du 2026-11-09 ; tokens
// du lot T4, docs/SIGTB_CHARTE_GRAPHIQUE.md).

// Maquettes D-286 : panneau blanc arrondi, titre en gras precede d'une icone orange.
export const Panneau = ({
  titre,
  action,
  icone,
  children,
  className = '',
}: {
  titre?: ReactNode;
  action?: ReactNode;
  /** Icone orange devant le titre. */
  icone?: ReactNode;
  children: ReactNode;
  className?: string;
}) => {
  // Sans icone fournie, une icone deduite du titre (meme regle que les cartes).
  const IconeAuto = !icone && typeof titre === 'string' ? styleCarte(titre).Icone : null;
  return (
  <section className={`min-w-0 rounded-[14px] border border-bordure/70 bg-surface p-4 shadow-carte ${className}`}>
    {(titre || action) && (
      <header className="mb-2.5 flex flex-wrap items-center justify-between gap-3">
        {titre && (
          <h2 className="flex items-center gap-2.5 text-[18px] font-bold leading-tight tracking-tight text-texte">
            {(icone || IconeAuto) && <span className="text-action [&>svg]:h-6 [&>svg]:w-6" aria-hidden="true">{icone ?? (IconeAuto && <IconeAuto />)}</span>}
            {titre}
          </h2>
        )}
        {action}
      </header>
    )}
    {children}
  </section>
  );
};

/**
 * Mention obligatoire d'un indicateur (CDC 8) : source et heure. L'heure
 * reste visible ; la source technique (table, vue, regle) est repliee sous
 * « D'où vient ce chiffre ? » (lot S2, D-261 proposee), jamais retiree.
 */
export const Provenance = ({ source, heure, question }: { source: string; heure?: Date | null; question?: string }) => (
  <p className="mt-3 flex flex-wrap items-center gap-x-2 gap-y-1 text-xs text-texte-3">
    {heure && <span>Mis à jour à {heure.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}</span>}
    {heure && <span aria-hidden="true">·</span>}
    <OrigineChiffre source={source} question={question} />
  </p>
);

/**
 * Referentiel vide (base sans site, shift, engin, contrat...) : dit quoi
 * creer et dans quel menu, au lieu d'un selecteur vide ou d'une erreur.
 */
export const ReferentielVide = ({ children }: { children: ReactNode }) => (
  <p role="status" className="rounded-lg bg-attention-doux p-3 text-sm text-attention-texte">{children}</p>
);

/**
 * Ecran herite non repris (D-139) : retire du menu ou garde sans garantie ;
 * dit pourquoi, pour que personne ne le prenne pour un ecran de production.
 */
export const BandeauNonRepris = ({ children }: { children: ReactNode }) => (
  <div role="note" className="rounded-xl border border-attention-point/60 bg-attention-doux p-4 text-sm text-attention-texte">
    <p className="font-bold">Écran non repris</p>
    <p className="mt-1">{children}</p>
  </div>
);

/** Etat vide : dit pourquoi ; `action` propose ce qui le resout (D-078). */
export const SansDonnees = ({ message = 'Sans données', detail, action }: { message?: string; detail?: string; action?: ReactNode }) => (
  <div className="flex min-h-[120px] flex-col items-center justify-center rounded-lg border border-dashed border-bordure-forte bg-surface-2/60 p-6 text-center">
    <span className="mb-2 flex h-9 w-9 items-center justify-center rounded-full bg-surface text-texte-3 ring-1 ring-bordure" aria-hidden="true">
      <Inbox className="h-4 w-4" />
    </span>
    <p className="text-sm font-semibold text-texte-2">{message}</p>
    {detail && <p className="mt-1 max-w-sm text-xs text-texte-3">{detail}</p>}
    {action && <div className="mt-3 text-sm">{action}</div>}
  </div>
);

// Teintes historiques de Puce, rapportees aux teintes semantiques (lot T4,
// KD-12) : l'orange devient « attention » (ambre), l'orange restant reserve
// aux actions. Nouveau code : utiliser Badge et TeinteStatut.
const SEMANTIQUE_PUCE = {
  vert: 'succes',
  bleu: 'info',
  orange: 'attention',
  rouge: 'danger',
  gris: 'neutre',
  violet: 'controle',
} as const satisfies Record<string, TeinteStatut>;

export type TeintePuce = keyof typeof SEMANTIQUE_PUCE;

export const Puce = ({ teinte, children }: { teinte: TeintePuce; children: ReactNode }) => (
  <Badge teinte={SEMANTIQUE_PUCE[teinte]}>{children}</Badge>
);
