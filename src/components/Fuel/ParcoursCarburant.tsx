import { AlertCircle, ChevronRight, ClipboardCheck, FileText, LayoutGrid, FileCheck2, Fuel, Layers, LineChart, PackageCheck, Truck, Warehouse } from 'lucide-react';
import type { ReactNode } from 'react';
import { allerA } from '../ui/navigation';
import { ecrireRoute } from '../ui/routeur';

// Rappel du parcours d'un litre de carburant (demande du proprietaire du
// 2026-11-16) : affiche sous le titre de chaque ecran du menu Carburant,
// chaque etape ouvre l'ecran ou elle se fait. Refonte D-286, a l'identique de
// l'image « Carburant – Distribution aux engins » : sept onglets de meme
// largeur sur une ligne, puis le parcours deplie (six etapes a icone reliees
// par des chevrons, etape courante encadree). Les citernes sont au menu,
// sous Carburant (src/routes/niveaux.ts, MENU_MAQUETTE).

const ONGLETS_CARBURANT: { vue: string; onglet?: string; libelle: string; icone: ReactNode }[] = [
  { vue: 'fuel', libelle: "Vue d'ensemble", icone: <LayoutGrid /> },
  { vue: 'fuel', onglet: 'distributions', libelle: 'Distributions', icone: <Truck /> },
  { vue: 'livraisons-cbg', libelle: 'Livraisons CBG', icone: <Warehouse /> },
  { vue: 'fuel-stocks', libelle: 'Cuves & Inventaire', icone: <Layers /> },
  { vue: 'fuel-dashboard', libelle: 'Analyse carburant', icone: <LineChart /> },
  { vue: 'fuel-anomalies', libelle: 'Anomalies & Contrôles', icone: <AlertCircle /> },
  { vue: 'reports', libelle: 'Rapports', icone: <FileText /> },
];

const ETAPES_CARBURANT = [
  { numero: 1, titre: 'Livraison CBG', detail: 'Quantité et prix au litre du bon', vue: 'livraisons-cbg', Icone: Truck },
  { numero: 2, titre: 'Réception en cuve', detail: 'Volume mesuré, motif si écart', vue: 'fuel-stocks', Icone: PackageCheck },
  { numero: 3, titre: 'Validation', detail: 'Par une autre personne', vue: 'fuel-stocks', Icone: ClipboardCheck },
  { numero: 4, titre: 'Distribution aux engins', detail: 'Fiche de distribution FC, validée', vue: 'fuel', Icone: Fuel },
  { numero: 5, titre: 'Inventaire', detail: 'Volume compté, écart validé', vue: 'fuel-stocks', Icone: Layers },
  { numero: 6, titre: 'Contrôle facture CBG', detail: 'Facture contre livraisons', vue: 'livraisons-cbg', Icone: FileCheck2 },
] as const;

export const ParcoursCarburant = ({ vue, onglet }: { vue: string; onglet?: string }) => (
  <div className="space-y-3">
    <nav aria-label="Écrans du carburant" className="flex flex-wrap gap-3 xl:flex-nowrap">
      {ONGLETS_CARBURANT.map((o) => {
        const ici = o.vue === vue && (o.onglet ?? '') === (onglet ?? '');
        return (
          <a key={`${o.vue}-${o.onglet ?? ''}`} href={ecrireRoute({ vue: o.vue, mode: 'liste', requete: o.onglet ? { onglet: o.onglet } : {} })} aria-current={ici ? 'page' : undefined}
            className={`inline-flex h-[42px] min-w-0 flex-auto items-center justify-center gap-2 rounded-[10px] px-3 text-[15px] font-medium tracking-[-0.01em] transition [&>svg]:h-[22px] [&>svg]:w-[22px] [&>svg]:shrink-0 ${
              ici ? 'bg-action text-white shadow-[0_6px_14px_rgba(234,97,2,0.35)]' : 'bg-surface text-texte shadow-carte hover:bg-surface-2'}`}>
            {o.icone}<span className="truncate">{o.libelle}</span>
          </a>
        );
      })}
    </nav>
    <nav aria-label="Parcours du carburant" className="rounded-[14px] border border-[#f9d3bb] bg-gradient-to-r from-[#fdebdf] to-[#fff4ec] px-4 pb-2 pt-2 dark:border-bordure dark:from-action-doux dark:to-surface">
      <p className="text-[16px] font-bold text-[#9a3412] dark:text-action-doux-texte" title="Une erreur ne s'efface pas : elle s'annule par un contre-mouvement motivé, lui aussi validé. Le stock est la somme des mouvements validés, à partir d'un inventaire d'ouverture.">
        Parcours de gestion d'un litre de carburant
      </p>
      <ol className="mt-1 flex flex-wrap items-center gap-1 xl:flex-nowrap">
        {ETAPES_CARBURANT.map((e, i) => {
          const ici = e.vue === vue && ETAPES_CARBURANT.findIndex((x) => x.vue === vue) === i;
          return (
            <li key={e.numero} className={`flex min-w-[10rem] items-center gap-0.5 ${ici ? 'flex-[1.25]' : 'flex-1'}`}>
              <button type="button" onClick={() => allerA(e.vue)} aria-current={ici ? 'step' : undefined}
                className={`flex h-full w-full items-center gap-2.5 rounded-[10px] border px-2.5 py-1.5 text-left tracking-[-0.01em] transition ${ici ? 'border-[#f5a46f] bg-white shadow-sm dark:bg-surface' : 'border-transparent hover:border-[#f5a46f]/60 hover:bg-white/60 dark:hover:bg-surface/60'}`}>
                <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-[#fde3d1] text-action dark:bg-action-doux" aria-hidden="true"><e.Icone className="h-[22px] w-[22px]" strokeWidth={1.8} /></span>
                <span className="min-w-0"><span className="block text-[13.5px] font-bold leading-tight text-texte">{e.titre}</span><span className="block text-[13px] leading-tight text-texte-2">{e.detail}</span></span>
              </button>
              {i < ETAPES_CARBURANT.length - 1 && <ChevronRight className="hidden h-5 w-5 shrink-0 text-texte xl:block" strokeWidth={2.2} aria-hidden="true" />}
            </li>
          );
        })}
      </ol>
    </nav>
  </div>
);
