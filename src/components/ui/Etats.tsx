import type { ReactNode } from 'react';
import { AlertOctagon, AlertTriangle, CheckCircle2, Info, Loader2 } from 'lucide-react';
import { traduireErreur } from '../../lib/erreurs';
import { InfoBulle } from './InfoBulle';

// Etats communs de la charte (lot T4, doc 18 section 6.3) : chargement,
// erreur, bandeau. Jamais d'ecran blanc ; un message d'erreur est annonce
// (role="alert"), un chargement ou une annonce aussi (role="status").

/** Chargement d'une zone : texte annonce, spinner discret. */
export const Chargement = ({ message = 'Chargement…', className = 'py-8' }: { message?: string; className?: string }) => (
  <p role="status" className={`flex items-center justify-center gap-2 text-center text-sm text-texte-3 ${className}`}>
    <Loader2 className="h-4 w-4 animate-spin motion-reduce:animate-none" aria-hidden="true" />
    {message}
  </p>
);

/**
 * Chargement d'un tableau (refonte visuelle) : lignes grisees a la forme du
 * contenu attendu, annoncees « Chargement… » ; aucune valeur affichee.
 */
export const SqueletteTableau = ({ lignes = 6, colonnes = 4, message = 'Chargement…' }: { lignes?: number; colonnes?: number; message?: string }) => (
  <div role="status" aria-live="polite" className="space-y-2 py-2">
    <span className="sr-only">{message}</span>
    {Array.from({ length: lignes }, (_, i) => (
      <div key={i} className="flex gap-3" aria-hidden="true">
        {Array.from({ length: colonnes }, (_, j) => (
          <span key={j} className={`h-4 rounded bg-bordure/70 animate-pulse motion-reduce:animate-none ${j === 0 ? 'w-1/4' : 'flex-1'}`} />
        ))}
      </div>
    ))}
  </div>
);

export type NiveauBandeau = 'info' | 'succes' | 'attention' | 'danger';

const STYLES: Record<NiveauBandeau, { classes: string; Icone: typeof Info }> = {
  info: { classes: 'bg-info-doux text-info-texte', Icone: Info },
  succes: { classes: 'bg-succes-doux text-succes-texte', Icone: CheckCircle2 },
  attention: { classes: 'bg-attention-doux text-attention-texte', Icone: AlertTriangle },
  danger: { classes: 'bg-danger-doux text-danger-texte', Icone: AlertOctagon },
};

/**
 * Bandeau de message : `danger` est une alerte (role="alert"), les autres
 * niveaux une annonce (role="status"), sauf `role` explicite.
 */
export const Bandeau = ({ niveau, children, action, role, className = '' }: {
  niveau: NiveauBandeau;
  children: ReactNode;
  /** Action qui resout (Reessayer, lien vers le parametrage). */
  action?: ReactNode;
  role?: 'alert' | 'status' | 'note';
  className?: string;
}) => {
  const { classes, Icone } = STYLES[niveau];
  return (
    <div role={role ?? (niveau === 'danger' ? 'alert' : 'status')} className={`flex items-start gap-2 rounded-lg p-3 ring-1 ring-inset ring-black/5 text-sm ${classes} ${className}`}>
      <Icone className="mt-0.5 h-4 w-4 shrink-0" aria-hidden="true" />
      <div className="min-w-0 flex-1">{children}</div>
      {action && <div className="shrink-0">{action}</div>}
    </div>
  );
};

/** Detail technique d'une erreur (code, message d'origine), replie sous le message. */
const DetailTechnique = ({ detail }: { detail: string }) => (
  <details className="mt-1 text-xs">
    <summary className="cursor-pointer select-none opacity-80">Détail technique</summary>
    <p className="mt-1 break-words font-mono">{detail}</p>
  </details>
);

/**
 * Message d'erreur (serveur ou lecture) ; rien si vide. Un texte est rendu
 * lisible par lib/erreurs (lot S2, D-261 proposee) : un message brut de la
 * base devient une phrase du metier, son detail technique reste replie.
 */
export const MessageErreur = ({ children, className = '' }: { children: ReactNode; className?: string }) => {
  if (!children) return null;
  if (typeof children !== 'string') return <Bandeau niveau="danger" className={className}>{children}</Bandeau>;
  const e = traduireErreur(children);
  return <Bandeau niveau="danger" className={className}>{e.message}{e.detail && <DetailTechnique detail={e.detail} />}</Bandeau>;
};

/**
 * Texte d'erreur place dans une phrase (paragraphe role="alert") : meme traduction
 * que MessageErreur ; le detail technique est une info-bulle (contenu de
 * phrase, sans bloc).
 */
export const TexteErreur = ({ children }: { children: ReactNode }) => {
  if (typeof children !== 'string') return <>{children}</>;
  const e = traduireErreur(children);
  return <>{e.message}{e.detail && <> <InfoBulle question="Détail technique">{e.detail}</InfoBulle></>}</>;
};
