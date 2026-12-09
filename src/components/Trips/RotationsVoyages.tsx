import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { TexteErreur } from '../ui/Etats';
import { CELLULE, ENTETE_COLONNE, LIGNE_OUVRABLE, LIGNE_TABLEAU, TABLEAU, ligneOuvrable } from '../ui/tableau';
import { COLONNES_CHARGE, VUE_CHARGE, formatEcart, formatTaux, type ChargeRotation } from '../Operations/chargeRotation';
import { ETATS, PHASES, estEtat, phaseDe } from './cycle';
import { STATUTS_ADMIN, estStatutAdmin, motifsStatut, type StatutRotation } from './statutAdministratif';
import { parLots } from './sourcesChaine';
import { grouperParCamion } from './centreVoyages';
import type { Voyage } from './types';

// Onglet Rotations (R7-2) : le meme voyage lu comme un cycle. Les rotations du
// jour sont regroupees par camion, dans l'ordre du poste et du rang de
// rotation (trips.shift_sequence, D-088), avec le statut administratif
// (v_rotations_statut) et la charge comparee a la cible de l'engin
// (v_charge_rotations, D-234 : retenu seul, provisoire a part).

export const RotationsVoyages = ({ voyages, statuts, heure, nomVehicule, nomChauffeur, nomPoste, ordrePoste, ouvrir }: {
  voyages: Voyage[] | null;
  statuts: Map<string, StatutRotation>;
  heure: Date | null;
  nomVehicule: (id: string | null) => string;
  nomChauffeur: (id: string | null) => string;
  nomPoste: (id: string | null) => string;
  /** Rang du poste dans work_shifts.shift_order. */
  ordrePoste: (id: string | null) => number;
  ouvrir: (v: Voyage) => void;
}) => {
  const ids = useMemo(() => (voyages ?? []).map((v) => v.id).sort().join(','), [voyages]);
  const [charges, setCharges] = useState<Map<string, ChargeRotation>>(new Map());
  const [erreurCharge, setErreurCharge] = useState('');
  useEffect(() => {
    let actif = true;
    const liste = ids ? ids.split(',') : [];
    void parLots<ChargeRotation>(liste, (l) => supabase.from(VUE_CHARGE).select(COLONNES_CHARGE).in('trip_id', l))
      .then((c) => { if (actif) { setCharges(new Map(c.map((x) => [x.trip_id, x]))); setErreurCharge(''); } })
      .catch((e: unknown) => { if (actif) { setCharges(new Map()); setErreurCharge(`Charge par rotation indisponible : ${e instanceof Error ? e.message : String(e)}`); } });
    return () => { actif = false; };
  }, [ids]);

  const groupes = useMemo(() => grouperParCamion(voyages ?? [], ordrePoste)
    .sort((a, b) => nomVehicule(a.camion).localeCompare(nomVehicule(b.camion))), [voyages, ordrePoste, nomVehicule]);

  const charge = (id: string) => {
    const c = charges.get(id);
    if (!c) return <span className="text-texte-3">—</span>;
    const taux = formatTaux(c.taux_pct);
    if (taux) return <span title={`Cible ${c.charge_cible_tonnes} t ; écart ${formatEcart(c.ecart_tonnes) ?? '—'}`}>{taux} <span className="text-xs text-texte-3">(retenu)</span></span>;
    const provisoire = formatTaux(c.taux_provisoire_pct);
    if (provisoire) return <span className="italic text-texte-2" title="Tonnage provisoire, non retenu par une réconciliation">{provisoire} <span className="text-xs">(provisoire)</span></span>;
    return <span className="text-xs text-texte-3">{c.motif_sans_donnees ?? 'Sans données'}</span>;
  };

  return (
    <Panneau titre="Rotations du jour par camion">
      <p className="mb-3 text-sm text-texte-2">Une rotation est le cycle d'un voyage : chargement, transport, pesée CBG, déchargement. Elles s'enchaînent par camion dans le poste, sans retour à la base vie.</p>
      {erreurCharge && <p role="alert" className="mb-3 rounded-lg bg-attention-doux p-3 text-sm text-attention-texte"><TexteErreur>{erreurCharge}</TexteErreur></p>}
      {voyages === null ? <p className="text-sm text-texte-3">Lecture…</p> : groupes.length === 0 ? (
        <SansDonnees message="Aucune rotation" detail="Aucun voyage prévu à cette date pour ce périmètre." />
      ) : (
        <div className="space-y-5">
          {groupes.map((g) => {
            const livrees = g.rotations.filter((v) => phaseDe(v.etat) === 'livre').length;
            return (
              <section key={g.camion ?? 'sans-camion'} aria-label={`Rotations de ${nomVehicule(g.camion)}`}>
                <h3 className="mb-2 text-sm font-bold text-texte">
                  {g.camion ? nomVehicule(g.camion) : 'Camion non renseigné'}
                  <span className="ml-2 font-normal text-texte-3">{g.rotations.length} rotation(s), {livrees} livrée(s)</span>
                </h3>
                <div className="overflow-x-auto">
                  <table className={TABLEAU}>
                    <thead>
                      <tr className="border-b border-bordure text-left text-texte-3">
                        <th className={ENTETE_COLONNE}>Rang</th>
                        <th className={ENTETE_COLONNE}>Voyage</th>
                        <th className={ENTETE_COLONNE}>Poste</th>
                        <th className={ENTETE_COLONNE}>Chauffeur</th>
                        <th className={ENTETE_COLONNE}>État</th>
                        <th className={ENTETE_COLONNE}>Statut administratif</th>
                        <th className={ENTETE_COLONNE}>Charge / cible</th>
                      </tr>
                    </thead>
                    <tbody>
                      {g.rotations.map((v) => {
                        const st = statuts.get(v.id);
                        const motifs = motifsStatut(st);
                        return (
                          <tr key={v.id} {...ligneOuvrable(() => ouvrir(v))} className={`${LIGNE_TABLEAU} ${LIGNE_OUVRABLE}`}>
                            <td className={`${CELLULE} text-texte-2`}>{v.shift_sequence ?? '—'}</td>
                            <td className={`${CELLULE} font-semibold text-texte`}>{v.reference}</td>
                            <td className={`${CELLULE} text-texte-2`}>{nomPoste(v.shift_id)}</td>
                            <td className={`${CELLULE} text-texte-2`}>{nomChauffeur(v.driver_id)}</td>
                            <td className={CELLULE}><Puce teinte={PHASES[phaseDe(v.etat)].teinte}>{estEtat(v.etat) ? ETATS[v.etat].libelle : v.etat}</Puce></td>
                            <td className={CELLULE}>
                              {st && estStatutAdmin(st.statut_administratif)
                                ? <><Puce teinte={STATUTS_ADMIN[st.statut_administratif].teinte}>{STATUTS_ADMIN[st.statut_administratif].libelle}</Puce>
                                  {motifs && <span className="block max-w-[18rem] text-xs text-texte-3">{motifs}</span>}</>
                                : <span className="text-texte-3">—</span>}
                            </td>
                            <td className={CELLULE}>{charge(v.id)}</td>
                          </tr>
                        );
                      })}
                    </tbody>
                  </table>
                </div>
              </section>
            );
          })}
        </div>
      )}
      <Provenance source="voyages du jour (rang trips.shift_sequence) ; v_rotations_statut ; v_charge_rotations (retenu / charge cible de l'engin, provisoire à part)" heure={heure} />
    </Panneau>
  );
};
