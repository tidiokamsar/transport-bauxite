import type { ReactNode } from 'react';
import { AlertOctagon, Ban, ShieldQuestion } from 'lucide-react';

// Badge de statut (lot T4, doc 18 section 2.4). Sept teintes semantiques ;
// l'orange de marque n'est plus une couleur de statut (KD-12) : « attention »
// est en ambre. Jamais la couleur seule : un libelle toujours, et une icone
// pour danger, controle et annule.

export type TeinteStatut = 'neutre' | 'info' | 'attention' | 'controle' | 'succes' | 'danger' | 'annule';

export const TEINTES_STATUT: Record<TeinteStatut, string> = {
  neutre: 'bg-neutre-doux text-neutre-texte ring-neutre-point/40',
  info: 'bg-info-doux text-info-texte ring-info-point/30',
  attention: 'bg-attention-doux text-attention-texte ring-attention-point/50',
  controle: 'bg-controle-doux text-controle-texte ring-controle-point/30',
  succes: 'bg-succes-doux text-succes-texte ring-succes-point/30',
  danger: 'bg-danger-doux text-danger-texte ring-danger-point/30',
  annule: 'bg-annule-doux text-annule-texte ring-annule-point/40',
};

const ICONES: Partial<Record<TeinteStatut, typeof Ban>> = {
  danger: AlertOctagon,
  controle: ShieldQuestion,
  annule: Ban,
};

export const Badge = ({ teinte, children, className = '' }: { teinte: TeinteStatut; children: ReactNode; className?: string }) => {
  const Icone = ICONES[teinte];
  return (
    <span className={`inline-flex items-center gap-1.5 rounded-full px-2.5 py-0.5 text-xs font-semibold ring-1 ring-inset ${TEINTES_STATUT[teinte]} ${className}`}>
      {Icone ? <Icone className="h-3 w-3 shrink-0" aria-hidden="true" /> : <span className="h-1.5 w-1.5 shrink-0 rounded-full bg-current" aria-hidden="true" />}
      <span className={teinte === 'annule' ? 'line-through' : undefined}>{children}</span>
    </span>
  );
};
