import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { ETATS, PHASES, estEtat, phaseDe } from '../Trips/cycle';
import { naviguer, routeAction, routeDetail } from '../ui/routeur';
import type { Voyage } from '../Trips/types';
import { VUES_VOYAGES, dansVue, type VueVoyages } from './controle';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';

// Voyages du shift par etat (D-087) : vues sur le cycle trips.etat existant
// (trips_garde_cycle inchangee), plus suspendus (suspensions_voyage) et a
// reaffecter (ressource indisponible). Un clic ouvre la fiche operationnelle
// du voyage (#/trips/<id>, D-088) : transitions, ticket CBG, incident,
// enchainement apres dechargement.

export const VoyagesParEtat = ({
  voyages, vue, setVue, suspendus, aReaffecter, peutEcrire, libelle,
}: {
  voyages: Voyage[];
  vue: VueVoyages | 'tous';
  setVue: (v: VueVoyages | 'tous') => void;
  suspendus: Set<string>;
  aReaffecter: Set<string>;
  peutEcrire: boolean;
  libelle: (v: Voyage) => { camion: string; chauffeur: string; chargeuse: string; origine: string; destination: string; shift: string };
  onModifie: () => void;
}) => {
  const liste = voyages.filter((v) => dansVue(vue, v, suspendus, aReaffecter));
  const compte = (c: VueVoyages) => voyages.filter((v) => dansVue(c, v, suspendus, aReaffecter)).length;
  const terminal = (e: string | null) => ['DELIVERED', 'ACCEPTED', 'CLOSED', 'DISPUTED', 'CANCELLED', 'REJECTED'].includes(e ?? '');

  return (
    <Panneau titre="Voyages du shift par état">
      <div role="tablist" aria-label="Vues des voyages" className="mb-3 flex flex-wrap gap-1.5">
        <button role="tab" aria-selected={vue === 'tous'} onClick={() => setVue('tous')}
          className={`rounded-full px-3 py-1 text-xs font-semibold ${vue === 'tous' ? 'bg-action text-action-texte' : 'bg-surface-2 text-texte-2'}`}>Tous ({voyages.length})</button>
        {VUES_VOYAGES.map((x) => (
          <button key={x.cle} role="tab" aria-selected={vue === x.cle} onClick={() => setVue(x.cle)}
            className={`rounded-full px-3 py-1 text-xs font-semibold ${vue === x.cle ? 'bg-action text-action-texte' : 'bg-surface-2 text-texte-2'}`}>
            {x.libelle} ({compte(x.cle)})
          </button>
        ))}
      </div>
      {liste.length === 0 ? <SansDonnees message="Aucun voyage dans cette vue" /> : (
        <div className="overflow-x-auto">
          <table className={TABLEAU} aria-label="Voyages par état">
            <thead>
              <tr className="border-b border-bordure text-left text-texte-3">
                <th className={ENTETE_COLONNE}>Voyage</th>
                <th className={ENTETE_COLONNE}>État</th>
                <th className={ENTETE_COLONNE}>Camion · chauffeur</th>
                <th className={ENTETE_COLONNE}>Destination</th>
                {peutEcrire && <th className={ENTETE_COLONNE}>Action</th>}
              </tr>
            </thead>
            <tbody>
              {liste.map((v) => {
                const l = libelle(v);
                const suspendu = suspendus.has(v.id);
                return (
                  <tr key={v.id} className={`${LIGNE_TABLEAU} cursor-pointer`} onClick={() => naviguer(routeDetail('trips', v.id))}>
                    <td className={`${CELLULE} font-semibold text-texte`}><a href={routeDetail('trips', v.id)} className="hover:underline">{v.reference}</a></td>
                    <td className={CELLULE}>
                      <Puce teinte={PHASES[phaseDe(v.etat)].teinte}>{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat ?? '—'}</Puce>
                      {suspendu && <span className="ml-1"><Puce teinte="rouge">Suspendu</Puce></span>}
                      {aReaffecter.has(v.id) && <span className="ml-1"><Puce teinte="orange">À réaffecter</Puce></span>}
                    </td>
                    <td className={`${CELLULE} text-texte-2`}>{l.camion} · {l.chauffeur}</td>
                    <td className={`${CELLULE} text-texte-2`}>{l.destination}</td>
                    {peutEcrire && (
                      <td className={CELLULE} onClick={(e) => e.stopPropagation()}>
                        {!terminal(v.etat) && (
                          <button type="button" onClick={() => naviguer(routeAction('dispatch', v.id, suspendu ? 'reprendre' : 'suspendre'))}
                            className="rounded-lg bg-attention-doux px-2.5 py-1 text-xs font-semibold text-attention-texte hover:bg-action-doux" aria-label={`${suspendu ? 'Reprendre' : 'Suspendre'} ${v.reference}`}>
                            {suspendu ? 'Reprendre' : 'Suspendre'}
                          </button>
                        )}
                      </td>
                    )}
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </Panneau>
  );
};
