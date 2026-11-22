import { ImpressionFiche } from '../Fiches/socle/ImpressionFiche';
import { VUE_STOCK } from './stock';
import { FICHES_STOCK, estTypeFicheStock, routeImpressionFicheStock, type TypeFicheStock } from './typesFichesStock';

// « Imprimer une fiche » du magasin (D-174, socle D-138) : FRE, FST, FRS,
// FTR et FINV s'impriment depuis les Stocks ; saisie au meme gabarit, puis
// validation par une autre personne. Rien n'entre ni ne sort du registre
// avant la validation (le serveur reste seul juge).

export const ImpressionFicheStock = ({ typeInitial = '' }: { typeInitial?: string }) => {
  const type: TypeFicheStock = estTypeFicheStock(typeInitial) ? typeInitial : 'sortie_magasin';
  const f = FICHES_STOCK[type];
  return (
    <div className="space-y-4">
      <nav aria-label="Fiche du magasin" className="flex flex-wrap gap-2">
        {(Object.keys(FICHES_STOCK) as TypeFicheStock[]).map((t) => (
          <a key={t} href={routeImpressionFicheStock(t)} aria-current={t === type ? 'page' : undefined}
            className={`rounded-lg border px-3 py-1.5 text-sm font-semibold ${t === type ? 'border-orange-600 bg-orange-50 text-orange-900' : 'border-stone-200 bg-white text-stone-700 hover:bg-stone-50'}`}>
            {FICHES_STOCK[t].code} · {FICHES_STOCK[t].titre}
          </a>
        ))}
      </nav>
      <ImpressionFiche key={type} type={type} module="stock" vue={VUE_STOCK} titre={`Imprimer une fiche ${f.code} · ${f.titre}`}
        description={f.description} libelleAgent="Magasinier" />
    </div>
  );
};
