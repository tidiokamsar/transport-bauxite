import { useEffect, useState } from 'react';
import { ChevronLeft, ChevronRight } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { chargerTonnages, type TonnageVoyage } from '../../lib/tonnage';
import { Panneau, Provenance, Puce, SansDonnees, type TeintePuce } from '../ui/Panneau';
import { TonnageVerite } from '../ui/Verite';
import { classesBouton } from '../ui/classesBouton';
import { routeDetail, routeListe } from '../ui/routeur';
import { tonnageVoyage } from './indicateurs';
import { plagePage, TAILLE_PAGE_VOYAGES } from './tableauRole';

// Voyages de la periode filtree (D-223 proposee) : pagination serveur
// (range + compte exact), page dans l'adresse (?p=), tonnage lu a la source
// unique v_tonnage_voyages (D-192) avec son niveau de verite.

interface Voyage {
  id: string; reference: string | null; vehicle_id: string | null; departure_site_id: string | null; arrival_site_id: string | null;
  accepted_tonnage: number | null; net_weight_reception: number | null; status: string; planned_date?: string | null;
  tonnage_source?: number | null; tonnage_nature?: string;
}

const STATUT: Record<string, { libelle: string; teinte: TeintePuce }> = {
  planned: { libelle: 'Planifié', teinte: 'gris' },
  in_progress: { libelle: 'En cours', teinte: 'bleu' },
  completed: { libelle: 'Livré', teinte: 'vert' },
  cancelled: { libelle: 'Annulé', teinte: 'rouge' },
};

export const DerniersVoyages = ({ debut, fin, site, engin, page, onPage, nomSite, className = '' }: {
  debut: string; fin: string; site: string; engin: string; page: number;
  onPage: (p: number) => void; nomSite: (id: string | null) => string; className?: string;
}) => {
  const [lu, setLu] = useState<{ voyages: Voyage[] | null; total: number | null; immat: Map<string, string>; erreur: string; heure: Date } | null>(null);

  useEffect(() => {
    let actif = true;
    (async () => {
      let q = supabase.from('trips')
        .select('id, reference, vehicle_id, departure_site_id, arrival_site_id, accepted_tonnage, net_weight_reception, status, planned_date', { count: 'exact' })
        .gte('planned_date', debut).lte('planned_date', fin);
      if (site) q = q.or(`departure_site_id.eq.${site},arrival_site_id.eq.${site}`);
      if (engin) q = q.eq('vehicle_id', engin);
      const [de, a] = plagePage(page);
      const r = await q.order('planned_date', { ascending: false }).order('created_at', { ascending: false }).range(de, a);
      const voyages = (r.data ?? []) as Voyage[];
      let tonnages = new Map<string, TonnageVoyage>();
      try { tonnages = await chargerTonnages(voyages.map((v) => v.id)); } catch { /* source illisible : badge « sans poids » */ }
      const ids = [...new Set(voyages.map((v) => v.vehicle_id).filter((x): x is string => !!x))];
      const ve = ids.length ? await supabase.from('vehicles').select('id, registration').in('id', ids) : { data: [] };
      if (!actif) return;
      setLu({
        voyages: r.error ? null : voyages.map((v) => (tonnages.has(v.id) ? { ...v, tonnage_source: tonnages.get(v.id)!.valeur, tonnage_nature: tonnages.get(v.id)!.niveau } : v)),
        total: r.count ?? null,
        immat: new Map(((ve.data ?? []) as { id: string; registration: string }[]).map((x) => [x.id, x.registration])),
        erreur: r.error ? `Voyages indisponibles : ${r.error.message}` : '',
        heure: new Date(),
      });
    })();
    return () => { actif = false; };
  }, [debut, fin, site, engin, page]);

  const pages = lu?.total ? Math.ceil(lu.total / TAILLE_PAGE_VOYAGES) : 1;
  return (
    <Panneau titre={`Voyages de la période${lu?.total ? ` (${lu.total})` : ''}`} className={className}>
      {lu?.erreur && <p role="alert" className="mb-2 text-sm text-danger-texte">{lu.erreur}</p>}
      {!lu ? <div className="h-40 animate-pulse rounded-xl bg-surface-2" aria-label="Chargement des voyages" />
        : !lu.voyages ? (
          <SansDonnees message="Voyages indisponibles" detail="La lecture des voyages a échoué : la liste ne peut pas être affichée." />
        ) : lu.voyages.length === 0 ? (
          <SansDonnees message="Aucun voyage enregistré." detail="Aucun voyage prévu sur la période et le périmètre choisis."
            action={<a href={routeListe('dispatch')} className="font-semibold text-lien underline">Créer un voyage au Dispatch</a>} />
        ) : (
          <div className="overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="border-b border-bordure text-left text-texte-3">
                  <th className="py-2 font-medium">Voyage</th>
                  <th className="py-2 font-medium">Véhicule</th>
                  <th className="py-2 font-medium">Origine → Destination</th>
                  <th className="py-2 text-right font-medium">Tonnage</th>
                  <th className="py-2 pl-3 font-medium">Statut</th>
                </tr>
              </thead>
              <tbody>
                {lu.voyages.map((v) => {
                  const statut = STATUT[v.status] ?? { libelle: v.status, teinte: 'gris' as const };
                  const t = tonnageVoyage(v);
                  return (
                    <tr key={v.id} className="border-b border-bordure/60 last:border-0">
                      <td className="py-2.5 font-medium"><a href={routeDetail('trips', v.id)} className="text-lien">{v.reference ?? '—'}</a></td>
                      <td className="py-2.5 text-texte-2">{lu.immat.get(v.vehicle_id ?? '') ?? '—'}</td>
                      <td className="py-2.5 text-texte-2">{nomSite(v.departure_site_id)} → {nomSite(v.arrival_site_id)}</td>
                      <td className="py-2.5 text-right">{t === null && !v.tonnage_nature ? <span className="text-texte-3">—</span> : <TonnageVerite valeur={t} nature={v.tonnage_nature ?? 'provisoire'} />}</td>
                      <td className="py-2.5 pl-3"><Puce teinte={statut.teinte}>{statut.libelle}</Puce></td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      {lu && pages > 1 && (
        <nav aria-label="Pagination des voyages" className="mt-3 flex items-center justify-between text-sm text-texte-2">
          <button type="button" disabled={page <= 1} onClick={() => onPage(page - 1)} className={classesBouton('secondaire', 'sm')}><ChevronLeft className="h-4 w-4" aria-hidden="true" /> Précédents</button>
          <span>Page {page} sur {pages}</span>
          <button type="button" disabled={page >= pages} onClick={() => onPage(page + 1)} className={classesBouton('secondaire', 'sm')}>Suivants <ChevronRight className="h-4 w-4" aria-hidden="true" /></button>
        </nav>
      )}
      {lu && <Provenance source="trips (date prévue, pagination serveur) ; tonnage : v_tonnage_voyages" heure={lu.heure} />}
    </Panneau>
  );
};
