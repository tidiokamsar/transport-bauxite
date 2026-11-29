import { lazy, Suspense, useEffect, useRef, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { ETATS, estEtat } from '../Trips/cycle';
import { FRAICHEUR_POSITION_MINUTES } from '../Dashboard/indicateurs';
import { fraicheur, libelleAnciennete } from './controle';
import { usePlansCarte } from '../Carte/usePlansCarte';
import { CELLULE, ENTETE_COLONNE, LIGNE_TABLEAU, TABLEAU } from '../ui/tableau';
import { OrigineChiffre } from '../ui/InfoBulle';

// Supervision (D-087) : derniere transmission par voyage non termine, avec
// son anciennete et sa source (GPS ou evenement declare). Une position
// ancienne n'est jamais presentee comme en direct (CDC 15) : la carte ne
// montre que les positions de moins de FRAICHEUR_POSITION_MINUTES, et
// seulement s'il en existe. Aucun materiel GPS nouveau (extension a
// declencheur) : sans traceur, la source est l'evenement declare.
// Plans de site valides du site en surimpression (D-209 proposee) : la carte
// s'affiche aussi sans position recente des qu'un plan valide existe, sans
// aucun marqueur dans ce cas.

const CarteFlotte = lazy(() => import('../Dashboard/CarteFlotte').then((m) => ({ default: m.CarteFlotte })));

export interface LigneSupervision {
  trip_id: string;
  reference: string;
  etat: string | null;
  vehicle_id: string | null;
  driver_id: string | null;
  suspendu: boolean;
  position_le: string | null;
  latitude: number | null;
  longitude: number | null;
  evenement_le: string | null;
  dernier_evenement: string | null;
  transmission_le: string | null;
  source: 'gps' | 'evenement' | null;
  anciennete_min: number | null;
  depuis_etat_min: number | null;
  incidents: number;
}

export const SupervisionDispatch = ({
  date, site, shift, actualisation, camion, chauffeur,
}: {
  date: string;
  site: string;
  shift: string;
  actualisation: number;
  camion: (id: string | null) => string;
  chauffeur: (id: string | null) => string;
}) => {
  const [lignes, setLignes] = useState<LigneSupervision[] | null>(null);
  const [perte, setPerte] = useState('');
  const derniereLecture = useRef<Date | null>(null);
  const plansCarte = usePlansCarte(site, { zones: true });

  useEffect(() => {
    let actif = true;
    supabase.rpc('supervision_dispatch', { p_date: date, p_site_id: site, p_shift_id: shift }).then(({ data, error }) => {
      if (!actif) return;
      if (error) {
        // Perte de connexion ou refus : les dernieres donnees restent
        // affichees, explicitement datees, jamais comme actuelles.
        const h = derniereLecture.current;
        setPerte(`Liaison perdue (${error.message}). ${h ? `Données de ${h.toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' })}, non actualisées.` : 'Aucune donnée lue.'}`);
        setLignes((x) => x ?? []);
        return;
      }
      setPerte('');
      derniereLecture.current = new Date();
      setLignes(Array.isArray(data) ? (data as LigneSupervision[]) : []);
    });
    return () => { actif = false; };
  }, [date, site, shift, actualisation]);

  const recentes = (lignes ?? []).filter((l) => l.source === 'gps' && l.latitude !== null && l.longitude !== null
    && fraicheur(l.position_le ? (Date.now() - new Date(l.position_le).getTime()) / 60000 : null) === 'recente');
  const avecPosition = (lignes ?? []).some((l) => l.position_le !== null);

  return (
    <Panneau titre="Supervision des voyages en cours">
      {perte && <p className="mb-3 rounded-lg bg-attention-doux p-3 text-sm font-medium text-attention-texte" aria-live="polite">{perte}</p>}
      {lignes !== null && (recentes.length > 0 || plansCarte.plans.length > 0) && (
        <div className="mb-3 h-72" aria-label="Carte de supervision">
          <Suspense fallback={null}>
            <CarteFlotte plans={{ site, donnees: plansCarte }} positions={recentes.map((l) => ({
              vehiculeId: l.vehicle_id ?? l.trip_id, immatriculation: camion(l.vehicle_id), latitude: Number(l.latitude), longitude: Number(l.longitude),
              horodatage: l.position_le ?? '', vitesse: null, couleur: '#ea580c',
            }))} />
          </Suspense>
        </div>
      )}
      {plansCarte.erreur && recentes.length === 0 && (
        <p className="mb-3 text-sm text-attention-texte" role="alert">{plansCarte.erreur} La supervision reste disponible.</p>
      )}
      {lignes === null ? <p className="text-sm text-texte-3">Lecture…</p> : lignes.length === 0 ? (
        <SansDonnees message="Aucun voyage en cours" detail="Les voyages non terminés du shift apparaîtront ici avec leur dernière transmission." />
      ) : (
        <>
          {avecPosition && recentes.length === 0 && (
            <p className="mb-3 text-sm text-texte-2">Positions GPS toutes de plus de {FRAICHEUR_POSITION_MINUTES} min : {plansCarte.plans.length > 0 ? 'aucun camion placé sur la carte' : 'carte non affichée'}.</p>
          )}
          <div className="overflow-x-auto">
            <table className={TABLEAU} aria-label="Supervision">
              <thead>
                <tr className="border-b border-bordure text-left text-texte-3">
                  <th className={ENTETE_COLONNE}>Voyage</th>
                  <th className={ENTETE_COLONNE}>Statut</th>
                  <th className={ENTETE_COLONNE}>Camion · chauffeur</th>
                  <th className={ENTETE_COLONNE}>Dernière transmission</th>
                  <th className={ENTETE_COLONNE}>Source</th>
                  <th className={ENTETE_COLONNE}>Alertes</th>
                </tr>
              </thead>
              <tbody>
                {lignes.map((l) => {
                  const f = fraicheur(l.anciennete_min);
                  const alertes = [
                    ...(l.suspendu ? ['suspendu'] : []),
                    ...(f === 'ancienne' ? [`transmission ancienne (${libelleAnciennete(l.anciennete_min)})`] : []),
                    ...(f === 'aucune' ? ['aucune transmission'] : []),
                    ...(l.incidents > 0 ? [`${l.incidents} incident(s)`] : []),
                    ...(l.etat === 'INTERRUPTED' ? ['interrompu'] : []),
                  ];
                  return (
                    <tr key={l.trip_id} className={`${LIGNE_TABLEAU} align-top`}>
                      <td className={`${CELLULE} font-semibold text-texte`}>{l.reference}</td>
                      <td className={CELLULE}>{estEtat(l.etat) ? ETATS[l.etat].libelle : l.etat ?? '—'}
                        {l.depuis_etat_min !== null && <span className="block text-xs text-texte-3">depuis {libelleAnciennete(l.depuis_etat_min).replace('il y a ', '')}</span>}
                      </td>
                      <td className={`${CELLULE} text-texte-2`}>{camion(l.vehicle_id)} · {chauffeur(l.driver_id)}</td>
                      <td className={CELLULE}>
                        {l.transmission_le ? new Date(l.transmission_le).toLocaleTimeString('fr-FR', { hour: '2-digit', minute: '2-digit' }) : '—'}
                        <span className="block text-xs text-texte-3">{libelleAnciennete(l.anciennete_min)}</span>
                      </td>
                      <td className={CELLULE}>
                        {l.source === 'gps' ? <Puce teinte={f === 'recente' ? 'vert' : 'gris'}>{f === 'recente' ? 'GPS récent' : 'GPS ancien'}</Puce>
                          : l.source === 'evenement' ? <Puce teinte="bleu">Événement déclaré</Puce> : <Puce teinte="gris">Aucune</Puce>}
                        {l.dernier_evenement && <span className="block text-xs text-texte-3">{estEtat(l.dernier_evenement) ? ETATS[l.dernier_evenement].libelle : l.dernier_evenement}</span>}
                      </td>
                      <td className={`${CELLULE} text-xs`}>{alertes.length === 0 ? <span className="text-texte-3">—</span> : alertes.map((a) => <span key={a} className="mr-1 inline-block rounded bg-attention-doux px-1.5 py-0.5 font-medium text-attention-texte">{a}</span>)}</td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </>
      )}
      <p className="mt-2 text-xs text-texte-3">Positions GPS lues avec le droit de suivi, sinon dernier événement déclaré au journal du voyage <OrigineChiffre source="supervision_dispatch" />. Une position de plus de {FRAICHEUR_POSITION_MINUTES} min n'est jamais présentée comme en direct.</p>
    </Panneau>
  );
};
