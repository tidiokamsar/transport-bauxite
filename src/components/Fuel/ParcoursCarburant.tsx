import { ChevronRight, ClipboardCheck, FileText, LayoutGrid, Droplets, FileCheck2, Fuel, Layers, PackageCheck, Truck } from 'lucide-react';
import type { ReactNode } from 'react';
import { allerA } from '../ui/navigation';
import { ecrireRoute } from '../ui/routeur';

// Rappel du parcours d'un litre de carburant (demande du proprietaire du
// 2026-11-16) : affiche sous le titre de chaque ecran du menu Carburant,
// chaque etape ouvre l'ecran ou elle se fait. Refonte D-286 (maquette
// « Tableau de bord carburant ») : onglets du module en pastilles, etapes a
// icone reliees par des chevrons, etape courante encadree ; le parcours est
// replie par defaut pour laisser la place aux chiffres, comme la maquette.

const ONGLETS_CARBURANT: { vue: string; onglet?: string; libelle: string; icone: ReactNode }[] = [
  { vue: 'fuel', libelle: "Vue d'ensemble", icone: <LayoutGrid className="h-4 w-4" /> },
  { vue: 'fuel', onglet: 'distributions', libelle: 'Distributions', icone: <Fuel className="h-4 w-4" /> },
  { vue: 'livraisons-cbg', libelle: 'Livraisons CBG', icone: <Truck className="h-4 w-4" /> },
  { vue: 'fuel-stocks', libelle: 'Cuves & Inventaire', icone: <Layers className="h-4 w-4" /> },
  { vue: 'fuel-citernes', libelle: 'Citernes', icone: <Droplets className="h-4 w-4" /> },
  { vue: 'fuel-dashboard', libelle: 'Analyse carburant', icone: <FileCheck2 className="h-4 w-4" /> },
  { vue: 'fuel-anomalies', libelle: 'Anomalies & Contrôles', icone: <ClipboardCheck className="h-4 w-4" /> },
  { vue: 'reports', libelle: 'Rapports', icone: <FileText className="h-4 w-4" /> },
];

const ETAPES_CARBURANT = [
  { numero: 1, titre: 'Livraison CBG', detail: 'quantité et prix au litre du bon', vue: 'livraisons-cbg', Icone: Truck },
  { numero: 2, titre: 'Réception en cuve', detail: 'volume mesuré, motif si écart', vue: 'fuel-stocks', Icone: PackageCheck },
  { numero: 3, titre: 'Validation', detail: 'par une autre personne', vue: 'fuel-stocks', Icone: ClipboardCheck },
  { numero: 4, titre: 'Distribution aux engins', detail: 'fiche de distribution FC, validée', vue: 'fuel', Icone: Fuel },
  { numero: 5, titre: 'Inventaire', detail: 'volume compté, écart validé', vue: 'fuel-stocks', Icone: Layers },
  { numero: 6, titre: 'Contrôle facture CBG', detail: 'facture contre livraisons', vue: 'livraisons-cbg', Icone: FileCheck2 },
] as const;

export const ParcoursCarburant = ({ vue, onglet }: { vue: string; onglet?: string }) => (
  <div className="space-y-4">
    <nav aria-label="Écrans du carburant" className="flex flex-wrap gap-2">
      {ONGLETS_CARBURANT.map((o) => {
        const ici = o.vue === vue && (o.onglet ?? '') === (onglet ?? '');
        return (
          <a key={`${o.vue}-${o.onglet ?? ''}`} href={ecrireRoute({ vue: o.vue, mode: 'liste', requete: o.onglet ? { onglet: o.onglet } : {} })} aria-current={ici ? 'page' : undefined}
            className={`inline-flex items-center gap-2 rounded-xl px-4 py-2 text-sm font-semibold shadow-sm transition ${ici ? 'bg-action text-action-texte' : 'border border-bordure bg-surface text-texte-2 hover:bg-surface-2'}`}>
            {o.icone}{o.libelle}
          </a>
        );
      })}
    </nav>
    <details className="group rounded-2xl border border-action/25 bg-action-doux/50 px-4 py-2.5">
      <summary className="flex cursor-pointer list-none items-center gap-2 text-sm font-bold text-action-doux-texte">
        <ChevronRight className="h-4 w-4 transition group-open:rotate-90" aria-hidden="true" />Parcours de gestion d'un litre de carburant (6 étapes)
      </summary>
      <nav aria-label="Parcours du carburant" className="pt-3">
      <ol className="flex flex-wrap items-stretch gap-1">
        {ETAPES_CARBURANT.map((e, i) => {
          const ici = e.vue === vue && ETAPES_CARBURANT.findIndex((x) => x.vue === vue) === i;
          return (
            <li key={e.numero} className="flex min-w-[10rem] flex-1 items-center gap-1">
              <button type="button" onClick={() => allerA(e.vue)} aria-current={ici ? 'step' : undefined}
                className={`flex h-full w-full items-start gap-2.5 rounded-xl border px-3 py-2 text-left text-sm transition ${ici ? 'border-action/60 bg-surface shadow-sm' : 'border-transparent hover:border-action/40 hover:bg-surface/70'}`}>
                <span className="flex h-9 w-9 shrink-0 items-center justify-center rounded-full bg-surface text-action shadow-sm ring-1 ring-action/15" aria-hidden="true"><e.Icone className="h-4 w-4" /></span>
                <span><span className="block font-semibold text-texte">{e.titre}</span><span className="block text-xs text-texte-3">{e.detail}</span></span>
              </button>
              {i < ETAPES_CARBURANT.length - 1 && <ChevronRight className="hidden h-4 w-4 shrink-0 text-texte-3 xl:block" aria-hidden="true" />}
            </li>
          );
        })}
      </ol>
      <p className="mt-2 text-xs text-texte-3">Une erreur ne s'efface pas : elle s'annule par un contre-mouvement motivé, lui aussi validé. Le stock est la somme des mouvements validés, à partir d'un inventaire d'ouverture.</p>
      </nav>
    </details>
  </div>
);
