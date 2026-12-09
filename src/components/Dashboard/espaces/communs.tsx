import type { ReactNode } from 'react';
import type { Lecture } from './donnees';
import { Panneau, Provenance, SansDonnees } from '../../ui/Panneau';

// Briques communes des espaces de la tour de controle (maquette « Control
// Tower », D-286) : filtres partages, lecture avec etat explicite (en cours,
// echec, vide), panneau avec sa source et son heure. Aucun chiffre n'est
// affiche sans sa source ; un echec de lecture ne montre aucun chiffre.

export const PanneauEspace = ({ titre, sousTitre, icone, action, className = '', source, heure, children }: {
  titre: string; sousTitre?: string; icone?: ReactNode; action?: ReactNode; className?: string; source: string; heure: Date | null; children: ReactNode;
}) => (
  <Panneau className={className} icone={icone} action={action} titre={<span>{titre}{sousTitre && <span className="mt-0.5 block text-xs font-normal text-texte-3">{sousTitre}</span>}</span>}>
    {children}
    <Provenance source={source} heure={heure} />
  </Panneau>
);

/** Rendu commun des trois etats d'une lecture. */
export const Etat = <T,>({ l, vide, children }: { l: Lecture<T>; vide: { message: string; detail?: string }; children: (lignes: T[]) => ReactNode }) => {
  if (l.lignes === undefined) return <div className="h-40 animate-pulse rounded-xl bg-surface-2" role="status" aria-label="Lecture en cours" />;
  if (l.lignes === null) return <SansDonnees message="Lecture impossible" detail={`Aucun chiffre affiché plutôt qu'un chiffre faux. ${l.erreur}`} />;
  if (l.lignes.length === 0) return <SansDonnees message={vide.message} detail={vide.detail} />;
  return <>{children(l.lignes)}</>;
};

/** Barre de progression d'une atteinte (0 a 100 %, au-dela plafonnee a l'affichage). */
export const BarreAtteinte = ({ pct }: { pct: number | null }) => (
  <div className="h-1.5 min-w-[80px] overflow-hidden rounded-full bg-surface-2" aria-hidden="true">
    {pct !== null && <div className={`h-full rounded-full ${pct >= 100 ? 'bg-succes' : pct >= 90 ? 'bg-info' : 'bg-attention'}`}
      style={{ width: `${Math.min(100, Math.max(0, pct))}%`, backgroundColor: pct >= 100 ? '#16a34a' : pct >= 90 ? '#2563eb' : '#d9942a' }} />}
  </div>
);
