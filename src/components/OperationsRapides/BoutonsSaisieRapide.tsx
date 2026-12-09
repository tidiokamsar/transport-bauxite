import { ChevronRight, ClipboardList, Fuel, Gauge, PackageCheck, Truck, Wrench, type LucideIcon } from 'lucide-react';
import { routeOperation, type IdOperation } from './operationsRapides';
import { useOperationsPermises } from './useOperationsPermises';

// Boutons des saisies rapides (lot S3, D-262 proposee) : sur Mon travail
// (sans contexte), sur la page « Saisies rapides » et sur la fiche d'un camion
// (camion repris dans l'adresse de chaque saisie). Seules les operations que
// le compte peut faire sont proposees ; le serveur reste seul juge.

const ICONES: Record<IdOperation, LucideIcon> = {
  chargement: Truck, dechargement: PackageCheck, 'releve-km': Gauge, panne: Wrench, plein: Fuel, pointage: ClipboardList,
};

export const BoutonsSaisieRapide = ({ camion, titre = 'Saisies rapides', exclure = [] }: { camion?: string; titre?: string; exclure?: IdOperation[] }) => {
  const ops = useOperationsPermises().filter((o) => !exclure.includes(o.id));
  if (ops.length === 0) return null;
  return (
    <section aria-label={titre} className="space-y-2">
      {titre && <h2 className="text-base font-bold text-texte">{titre}</h2>}
      <ul className="grid grid-cols-1 gap-2 sm:grid-cols-2 xl:grid-cols-3">
        {ops.map((o) => {
          const Icone = ICONES[o.id];
          return (
            <li key={o.id} data-saisie-rapide={o.id}>
              <a href={routeOperation(o.id, { camion })} className="flex min-h-[64px] items-center gap-3 rounded-2xl border border-bordure bg-surface p-3 shadow-sm hover:bg-surface-2 focus:outline-none focus-visible:ring-2 focus-visible:ring-action">
                <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-xl bg-action-doux text-action" aria-hidden="true"><Icone className="h-5 w-5" /></span>
                <span className="min-w-0 flex-1">
                  <span className="block font-bold text-texte">{o.libelle}</span>
                  <span className="block text-xs text-texte-3">{o.aide}</span>
                </span>
                <ChevronRight className="h-5 w-5 shrink-0 text-texte-3" aria-hidden="true" />
              </a>
            </li>
          );
        })}
      </ul>
    </section>
  );
};
