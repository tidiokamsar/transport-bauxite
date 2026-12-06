import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, SansDonnees } from '../ui/Panneau';
import { routeListe } from '../ui/routeur';
import { formaterValeur, type IndicateurCycle } from './cycles';
import { TexteErreur } from '../ui/Etats';

// Command Center (CDC directeur 4.1, D-162) : indicateurs de cycle du jour
// et etats de la flotte, ajoutes au tableau de bord existant sans le
// refaire. Sources serveur : indicateurs_cycles (fiabilite = part des
// rotations couvertes) et v_etats_flotte (deplacement sur positions
// qualifiees, etat operationnel calcule par le serveur, D-277). Sans
// donnees : affiche.

interface Etat { etat_operationnel: string; deplacement: string; positions_visibles: boolean }

const INDICATEURS = ['temps_cycle', 'attente_chargement', 'attente_dechargement', 'transport'];

export const PanneauCyclesFlotte = ({ siteId }: { siteId: string | null }) => {
  const [kpi, setKpi] = useState<IndicateurCycle[] | null>(null);
  const [etats, setEtats] = useState<Etat[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [luLe, setLuLe] = useState<Date | null>(null);

  const charger = useCallback(async () => {
    const jour = new Date().toISOString().slice(0, 10);
    let qEtats = supabase.from('v_etats_flotte').select('etat_operationnel, deplacement, positions_visibles, site_id');
    if (siteId) qEtats = qEtats.eq('site_id', siteId);
    const [k, e] = await Promise.all([
      supabase.rpc('indicateurs_cycles', { p_debut: jour, p_fin: jour, p_dimension: 'global', p_site: siteId || null }),
      qEtats,
    ]);
    setErreur([k.error?.message, e.error?.message].filter(Boolean).join(' ; '));
    setKpi(k.error ? null : (k.data ?? []) as IndicateurCycle[]);
    setEtats(e.error ? null : (e.data ?? []) as Etat[]);
    setLuLe(new Date());
  }, [siteId]);
  useEffect(() => { charger(); }, [charger]);

  const compte = (f: (x: Etat) => boolean) => (etats ?? []).filter(f).length;
  const gpsVisible = (etats ?? []).some((x) => x.positions_visibles);

  return (
    <Panneau titre="Cycles et flotte (aujourd'hui)" action={<a href={routeListe('cycles')} className="text-sm text-info-texte underline">Détail des cycles</a>}>
      {erreur && <p role="alert" className="mb-2 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      <div className="grid grid-cols-2 gap-3 md:grid-cols-4 xl:grid-cols-8">
        <div className="rounded-xl border border-bordure p-3">
          <p className="text-xs text-texte-3">Camions en mouvement</p>
          <p className="text-xl font-black">{etats === null ? 'non lu' : gpsVisible ? compte((x) => x.deplacement === 'mouvement') : 'masqué'}</p>
          <p className="text-[11px] text-texte-3">positions qualifiées{gpsVisible ? '' : ' (D-151)'}</p>
        </div>
        <div className="rounded-xl border border-bordure p-3">
          <p className="text-xs text-texte-3">Immobilisés ou indisponibles</p>
          <p className="text-xl font-black">{etats === null ? 'non lu' : compte((x) => x.etat_operationnel === 'immobilise' || x.etat_operationnel === 'indisponible')}</p>
          <p className="text-[11px] text-texte-3">immobilisation ouverte, statut de flotte non actif</p>
        </div>
        <div className="rounded-xl border border-bordure p-3">
          <p className="text-xs text-texte-3">Bloqués HSE</p>
          <p className="text-xl font-black">{etats === null ? 'non lu' : compte((x) => x.etat_operationnel === 'bloque_hse')}</p>
          <p className="text-[11px] text-texte-3">défaut bloquant ouvert ou pneu critique</p>
        </div>
        <div className="rounded-xl border border-bordure p-3">
          <p className="text-xs text-texte-3">Disponibles</p>
          <p className="text-xl font-black">{etats === null ? 'non lu' : compte((x) => x.etat_operationnel === 'disponible')}</p>
          <p className="text-[11px] text-texte-3">ni blocage, ni rotation, ni poste, ni voyage affecté</p>
        </div>
        {INDICATEURS.map((code) => {
          const i = kpi?.find((x) => x.indicateur === code);
          return (
            <div key={code} className="rounded-xl border border-bordure p-3" title={i ? `${i.definition}. Formule : ${i.formule}. Source : ${i.source}` : ''}>
              <p className="text-xs text-texte-3">{i?.indicateur_libelle ?? code}</p>
              <p className="text-xl font-black">{i ? formaterValeur(i.moyenne, i.unite) : '—'}</p>
              <p className="text-[11px] text-texte-3">{i ? `fiabilité ${i.fiabilite_pct ?? '—'} % (${i.couvertes}/${i.rotations} rotations)` : 'aucune rotation aujourd\'hui'}</p>
            </div>
          );
        })}
      </div>
      {kpi !== null && kpi.length === 0 && <div className="mt-3"><SansDonnees message="Aucune rotation engagée aujourd'hui" /></div>}
      <Provenance source="indicateurs_cycles (moyenne du jour, date prévue des rotations) ; v_etats_flotte (état opérationnel calculé par le serveur, D-277)" heure={luLe} />
    </Panneau>
  );
};
