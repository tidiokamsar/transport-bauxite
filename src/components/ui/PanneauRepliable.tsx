import { useEffect, useState, type ReactNode } from 'react';
import { ChevronDown } from 'lucide-react';

// Panneau repliable (lot S3, D-262 proposee ; audit, Mon travail fait 4,8
// ecrans sur telephone) : sur telephone, seul le panneau marque `ouvert`
// est deplie a l'arrivee, les autres se deplient d'un toucher (en-tete de
// 48 px). Au-dela de 768 px, tout est deplie, comme avant. Le contenu reste
// dans la page (repli natif <details>), rien n'est retire ni charge a part.

const TELEPHONE = '(max-width: 767px)';
const estTelephone = () => typeof window !== 'undefined' && typeof window.matchMedia === 'function' && window.matchMedia(TELEPHONE).matches;

export const PanneauRepliable = ({ titre, action, children, ouvert = false, className = '' }: {
  titre: ReactNode;
  action?: ReactNode;
  children: ReactNode;
  /** Deplie a l'arrivee sur telephone (toujours deplie sur un grand ecran). */
  ouvert?: boolean;
  className?: string;
}) => {
  const [deplie, setDeplie] = useState(() => ouvert || !estTelephone());
  useEffect(() => {
    if (typeof window.matchMedia !== 'function') return undefined;
    const m = window.matchMedia(TELEPHONE);
    const suivre = () => { if (!m.matches) setDeplie(true); };
    m.addEventListener?.('change', suivre);
    return () => m.removeEventListener?.('change', suivre);
  }, []);
  return (
    <details open={deplie} onToggle={(e) => setDeplie((e.currentTarget as HTMLDetailsElement).open)}
      className={`group min-w-0 rounded-xl border border-bordure bg-surface shadow-carte ${className}`}>
      <summary className="flex min-h-[48px] cursor-pointer list-none items-center justify-between gap-3 px-4 py-2 sm:px-5 [&::-webkit-details-marker]:hidden">
        <h2 className="text-base font-semibold tracking-tight text-texte">{titre}</h2>
        <ChevronDown className="h-5 w-5 shrink-0 text-texte-3 transition-transform group-open:rotate-180" aria-hidden="true" />
      </summary>
      <div className="px-4 pb-4 sm:px-5 sm:pb-5">
        {action && <div className="mb-3 flex justify-end">{action}</div>}
        {children}
      </div>
    </details>
  );
};
