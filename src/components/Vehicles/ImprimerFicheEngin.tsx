import { useEffect, useState } from 'react';
import { Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { ApercuFeuilles } from '../Fiches/socle/ApercuFeuilles';
import { imprimerFiche, routeImpressionFicheCarburant } from '../Fiches/socle/socle';
import { routeImpressionRemise } from '../Maintenance/fret';
import { TYPES_CAMION, TYPES_ENGIN } from '../Dispatch/recommandation';
import { routeImpressionFicheFlotte } from './fichesFlotte';
import { routeImpressionFichePneu } from '../Pneus/socle';
import { routeImpressionFicheHse } from '../Incidents/routesHse';
import { routeImpressionDemandeNeemba } from '../Maintenance/fm';
import { VUE_IMMOBILISATIONS, loueurPeutIntervenir, motifSansInterventionLoueur } from '../Maintenance/immobilisations';
import { ecrireRoute } from '../ui/routeur';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau } from '../ui/Panneau';
import { NomFiche } from '../ui/NomFiche';
import { TexteErreur } from '../ui/Etats';

// « Imprimer une fiche » depuis la fiche de l'engin (D-143, catalogue D-144) :
// remplace les boutons « Preparer : ... » herites. Ne propose que les fiches
// branchees sur le socle des quatre gestes (D-138) : FR, FC, FRET, FP, FAV,
// FKM (D-171, selon le type de l'engin), FPN, FPM et FACC (D-172 ; la FEV,
// feuille du poste, s'imprime depuis Incidents), FIMM et FM (D-173). Toutes les fiches
// d'engin du catalogue D-144 y sont. Le serveur reste seul juge (droits, perimetre, etat).

interface Shift { id: string; display_name: string }
const aujourdhui = () => new Date().toISOString().slice(0, 10);

export const ImprimerFicheEngin = ({ vehicleId, siteId, typeEngin = null }: { vehicleId: string; siteId: string | null; typeEngin?: string | null }) => {
  const { hasPermission } = useAuth();
  const peutVehicules = hasPermission('vehicles', 'create') || hasPermission('vehicles', 'edit');
  const enginChargement = TYPES_ENGIN.includes(typeEngin ?? '');
  const camion = TYPES_CAMION.includes(typeEngin ?? '');
  const peutTrips = hasPermission('trips', 'create') || hasPermission('trips', 'edit');
  const peutMaintenance = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit');
  const [ouvert, setOuvert] = useState(false);
  const [shifts, setShifts] = useState<Shift[]>([]);
  const [immo, setImmo] = useState<{ id: string; imputation: string } | null | undefined>(undefined);
  const [date, setDate] = useState(aujourdhui);
  const [shift, setShift] = useState('');
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);

  useEffect(() => {
    if (!ouvert) return;
    supabase.from('work_shifts').select('id, display_name').eq('is_active', true).order('shift_order')
      .then(({ data }) => setShifts((data ?? []) as Shift[]));
    supabase.from('immobilisations').select('id, imputation').eq('vehicle_id', vehicleId).eq('statut', 'ouverte').maybeSingle()
      .then(({ data, error }) => { setImmo(error ? null : ((data as { id: string; imputation: string } | null) ?? null)); if (error) setErreur(error.message); });
  }, [ouvert, vehicleId]);

  const imprimerFr = async () => {
    if (!siteId) return;
    setOccupe(true); setErreur('');
    const r = await imprimerFiche({ type: 'rotations', vehicleId, siteId, date, shiftId: shift || undefined, objetType: 'engin', objetId: vehicleId });
    setOccupe(false);
    if (r.erreur || !r.ficheId) { setErreur(r.erreur || 'Impression refusée.'); return; }
    setApercu(r.ficheId);
  };

  if (apercu) return <ApercuFeuilles ids={[apercu]} onFermer={() => setApercu(null)} />;
  return (
    <Panneau titre="Imprimer une fiche">
      <button onClick={() => setOuvert((o) => !o)} aria-expanded={ouvert}
        className="flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white">
        <Printer className="h-4 w-4" /> Imprimer une fiche
      </button>
      {ouvert && (
        <div className="mt-3 space-y-3 text-sm">
          {erreur && <p role="alert" className="rounded-lg bg-red-50 p-2 text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FR" /></p>
            {!siteId ? <p className="text-stone-500">Engin sans site : le rattacher à un site avant d'imprimer sa fiche.</p> : (
              <div className="mt-2 flex flex-wrap items-end gap-2">
                <label className="flex flex-col text-stone-700">Date
                  <input type="date" value={date} max={aujourdhui()} onChange={(e) => setDate(e.target.value)} className={CHAMP_FENETRE} />
                </label>
                <label className="flex flex-col text-stone-700">Poste (shift)
                  <select value={shift} onChange={(e) => setShift(e.target.value)} className={CHAMP_FENETRE} aria-label="Poste">
                    <option value="">Tous les shifts du jour</option>
                    {shifts.map((s) => <option key={s.id} value={s.id}>{s.display_name}</option>)}
                  </select>
                </label>
                <button onClick={imprimerFr} disabled={!peutTrips || occupe} className="rounded-lg border border-orange-200 bg-orange-50 px-3 py-2 font-semibold text-orange-900 disabled:opacity-50">Imprimer la fiche de rotation</button>
              </div>
            )}
            {!peutTrips && <p className="mt-1 text-xs text-stone-500">Droit d'écriture sur les voyages requis.</p>}
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FC" /></p>
            <p className="text-stone-500">Une feuille par cuve et par poste : elle s'imprime depuis le Carburant.</p>
            <a href={routeImpressionFicheCarburant()} className="mt-1 inline-block font-semibold text-orange-800 hover:underline">Imprimer une fiche de distribution</a>
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FRET" /></p>
            {immo === undefined ? <p role="status" className="text-stone-500">Chargement…</p>
              : immo ? (
                <a href={routeImpressionRemise(immo.id)} className={`mt-1 inline-block font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>
                  Imprimer / Saisir la fiche de remise en service de l'immobilisation ouverte
                </a>
              ) : <p className="text-stone-500">Aucune immobilisation ouverte : la fiche de remise en service ne s'imprime que pour un engin immobilisé.</p>}
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FAV" /></p>
            <p className="text-stone-500">Une feuille par engin, points de contrôle du paramétrage.</p>
            <a href={routeImpressionFicheFlotte('FAV', vehicleId)} className={`mt-1 inline-block font-semibold ${peutVehicules ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>Imprimer une fiche de contrôle</a>
            {!peutVehicules && <p className="mt-1 text-xs text-stone-500">Droit d'écriture sur les véhicules requis.</p>}
          </section>
          {enginChargement && (
            <section className="rounded-lg border border-stone-200 p-3">
              <p className="font-semibold text-stone-800"><NomFiche code="FP" /></p>
              <p className="text-stone-500">Une feuille par poste : horamètre, heures productives, arrêts.</p>
              <a href={routeImpressionFicheFlotte('FP', vehicleId)} className={`mt-1 inline-block font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>Imprimer une fiche de pointage</a>
              {!peutMaintenance && <p className="mt-1 text-xs text-stone-500">Droit d'écriture sur la maintenance requis.</p>}
            </section>
          )}
          {camion && (
            <section className="rounded-lg border border-stone-200 p-3">
              <p className="font-semibold text-stone-800"><NomFiche code="FKM" /></p>
              <p className="text-stone-500">Atelier, repositionnement : les relevés d'une rotation vont sur la fiche de rotation.</p>
              <a href={routeImpressionFicheFlotte('FKM', vehicleId)} className={`mt-1 inline-block font-semibold ${peutTrips ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>Imprimer une fiche de relevé</a>
            </section>
          )}
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FPN" /> · <NomFiche code="FPM" /></p>
            <p className="text-stone-500">Feuilles du module Pneus, préremplies avec cet engin.</p>
            <div className="mt-1 flex flex-wrap gap-3">
              <a href={routeImpressionFichePneu('fpn', vehicleId)} className={`font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>Imprimer la fiche d'inspection de l'engin</a>
              <a href={routeImpressionFichePneu('fpm', vehicleId)} className={`font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>Imprimer une fiche de mouvement de pneu</a>
            </div>
            {!peutMaintenance && <p className="mt-1 text-xs text-stone-500">Droit d'écriture sur la maintenance requis.</p>}
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FACC" /></p>
            <p className="text-stone-500">Rapport du module Incidents (HSE), prérempli avec cet engin.</p>
            <a href={routeImpressionFicheHse('facc', vehicleId)} className="mt-1 inline-block font-semibold text-orange-800 hover:underline">Imprimer un rapport d'accident</a>
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FIMM" /></p>
            {immo === undefined ? <p role="status" className="text-stone-500">Chargement…</p>
              : immo ? <p className="text-stone-500">Immobilisation déjà ouverte pour cet engin : une nouvelle fiche serait refusée à la validation.</p>
                : (
                  <a href={ecrireRoute({ vue: VUE_IMMOBILISATIONS, mode: 'action', id: 'fiche', action: 'imprimer', requete: { engin: vehicleId } })}
                    className={`mt-1 inline-block font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>
                    Imprimer une fiche d'immobilisation pour cet engin
                  </a>
                )}
          </section>
          <section className="rounded-lg border border-stone-200 p-3">
            <p className="font-semibold text-stone-800"><NomFiche code="FM" /></p>
            {immo === undefined ? <p role="status" className="text-stone-500">Chargement…</p>
              : immo && loueurPeutIntervenir(immo.imputation) ? (
                <a href={routeImpressionDemandeNeemba(immo.id)} className={`mt-1 inline-block font-semibold ${peutMaintenance ? 'text-orange-800 hover:underline' : 'pointer-events-none text-stone-400'}`}>
                  Imprimer / Saisir la demande d'intervention de l'immobilisation ouverte
                </a>
              ) : <p className="text-stone-500">{immo ? motifSansInterventionLoueur(immo.imputation) : "Aucune immobilisation ouverte : la demande s'imprime pour un engin immobilisé."}</p>}
          </section>
        </div>
      )}
    </Panneau>
  );
};
