import { useId, useState, type ReactNode } from 'react';
import { HelpCircle } from 'lucide-react';

// Info-bulle legere (lot S2 du mandat de simplification, D-261 proposee) :
// une question courte (« D'où vient ce chiffre ? ») ouvre un texte replie.
// Visible au survol, ou au toucher et au clavier (bouton bascule ; Echap
// referme). Le texte reste dans le document, masque tant que la bulle est
// fermee : rien n'est retire de l'information (source, regle, calcul), seule
// sa presentation change. Aucune fenetre, rien qui se repete.

export const InfoBulle = ({ question, children, className = '' }: {
  /** Libelle du bouton, une question courte. */
  question: string;
  /** Texte replie (source technique, regle de calcul). */
  children: ReactNode;
  className?: string;
}) => {
  const [ouvert, setOuvert] = useState(false);
  const id = useId();
  return (
    <span className={`group/bulle relative inline-flex max-w-full ${className}`}>
      <button type="button" aria-expanded={ouvert} aria-describedby={id}
        onClick={(e) => { e.preventDefault(); e.stopPropagation(); setOuvert((o) => !o); }}
        onKeyDown={(e) => { if (e.key === 'Escape') setOuvert(false); }}
        onBlur={() => setOuvert(false)}
        className="cible-telephone inline-flex items-center gap-1 rounded text-left underline decoration-dotted underline-offset-2 hover:text-texte focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-action">
        <HelpCircle className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
        {question}
      </button>
      <span id={id} role="tooltip" data-info-bulle=""
        className={`${ouvert ? 'block' : 'hidden'} group-hover/bulle:block absolute left-0 top-full z-30 mt-1 w-max max-w-[min(22rem,calc(100vw-2rem))] whitespace-normal break-words rounded-lg border border-bordure bg-surface p-2 text-left text-xs font-normal normal-case tracking-normal text-texte-2 shadow-flottant`}>
        {children}
      </span>
    </span>
  );
};

/** Source d'un indicateur, repliee sous « D'où vient ce chiffre ? ». */
export const OrigineChiffre = ({ source, question = 'D\'où vient ce chiffre ?', className }: {
  /** Table, vue, fonction ou regle d'origine, telle que le module la decrit. */
  source: ReactNode;
  question?: string;
  className?: string;
}) => <InfoBulle question={question} className={className}>Source : {source}</InfoBulle>;
