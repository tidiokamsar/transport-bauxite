import { useCallback, useEffect, useMemo, useState } from 'react';
import { AlertTriangle, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Provenance, Puce, SansDonnees } from '../ui/Panneau';
import { ListePieces } from '../ui/PiecesJointes';
import { TexteErreur } from '../ui/Etats';
import { PAS_DE_DROIT_LECTURE, estRefusDeDroit } from '../ui/lecture';
import {
  COLONNES_DEFAUT, COLONNES_RELEVE, MOTIF_LEVEE_MIN, libelleCompteur, libelleIncoherence, libelleNiveau, motifLeveeValide,
  rattachementValide, type DefautVehicule, type ReleveCamion,
} from './defauts';

// Defauts ouverts du controle avant depart (D-232) : un point non conforme
// ouvre un defaut du camion, rappele a chaque controle (tablette et web)
// jusqu'a sa levee motivee par la maintenance ou la flotte. Ecritures par
// lever_defaut_vehicule et rattacher_defaut_vehicule ; aucune suppression.

const quand = (v: string) => new Date(v).toLocaleString('fr-FR', { dateStyle: 'short', timeStyle: 'short' });
interface Lib { id: string; libelle: string }
interface Cible { id: string; libelle: string; vehicle_id: string }

export const DefautsOuverts = ({ vehicleId, titre = 'Défauts ouverts' }: { vehicleId?: string; titre?: string }) => {
  const { hasPermission } = useAuth();
  const peutLever = hasPermission('maintenance', 'create') || hasPermission('maintenance', 'edit')
    || hasPermission('vehicles', 'create') || hasPermission('vehicles', 'edit');
  const [defauts, setDefauts] = useState<DefautVehicule[] | null>(null);
  const [engins, setEngins] = useState<Lib[]>([]);
  const [immos, setImmos] = useState<Cible[]>([]);
  const [ordres, setOrdres] = useState<Cible[]>([]);
  const [erreur, setErreur] = useState('');
  const [erreurLecture, setErreurLecture] = useState('');
  const [message, setMessage] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [levee, setLevee] = useState<{ id: string; motif: string; piece: string } | null>(null);
  const [rattachement, setRattachement] = useState<{ id: string; immobilisation: string; ordre: string; motif: string } | null>(null);
  const [pieces, setPieces] = useState<Lib[]>([]);
  const [busy, setBusy] = useState(false);

  const charger = useCallback(async () => {
    let q = supabase.from('defauts_vehicule').select(COLONNES_DEFAUT).eq('statut', 'ouvert').order('constate_le', { ascending: true });
    if (vehicleId) q = q.eq('vehicle_id', vehicleId);
    const { data, error } = await q;
    // Une lecture refusee n'est jamais presentee comme « aucun defaut ».
    if (error) {
      setErreurLecture(estRefusDeDroit(error) ? `${PAS_DE_DROIT_LECTURE} (défauts).` : `Lecture impossible (défauts) : ${error.message}`);
      setDefauts(null);
      return;
    }
    setErreurLecture('');
    const liste = (data ?? []) as unknown as DefautVehicule[];
    setDefauts(liste);
    setHeure(new Date());
    const ids = [...new Set(liste.map((d) => d.vehicle_id))];
    if (!ids.length) { setEngins([]); setImmos([]); setOrdres([]); return; }
    const [v, i, m] = await Promise.all([
      supabase.from('vehicles').select('id, registration').in('id', ids),
      supabase.from('immobilisations').select('id, debut, cause, statut, vehicle_id').in('vehicle_id', ids).eq('statut', 'ouverte'),
      supabase.from('maintenance_orders').select('id, work_order_number, title, status, vehicle_id').in('vehicle_id', ids)
        .not('status', 'in', '(completed,cancelled)'),
    ]);
    setEngins((v.data ?? []).map((x) => ({ id: x.id as string, libelle: x.registration as string })));
    setImmos((i.data ?? []).map((x) => ({ id: x.id as string, vehicle_id: x.vehicle_id as string,
      libelle: `Immobilisation du ${quand(x.debut as string)} · ${x.cause as string}` })));
    setOrdres((m.data ?? []).map((x) => ({ id: x.id as string, vehicle_id: x.vehicle_id as string,
      libelle: `OT ${(x.work_order_number as string | null) ?? ''} ${(x.title as string | null) ?? ''}`.trim() })));
  }, [vehicleId]);
  useEffect(() => { charger(); }, [charger]);

  // Preuves deposees sur le defaut en cours de levee (piece D-083 confirmee, non annulee).
  useEffect(() => {
    if (!levee) { setPieces([]); return; }
    supabase.from('pieces_jointes').select('id, nom').eq('objet_type', 'defaut_vehicule').eq('objet_id', levee.id)
      .eq('statut', 'deposee').is('annule_le', null)
      .then(({ data }) => setPieces((data ?? []).map((x) => ({ id: x.id as string, libelle: x.nom as string }))));
  }, [levee?.id]); // eslint-disable-line react-hooks/exhaustive-deps

  const engin = useMemo(() => new Map(engins.map((x) => [x.id, x.libelle])), [engins]);

  const executer = async (action: () => PromiseLike<{ error: { message: string } | null }>, succes: string) => {
    setBusy(true); setErreur(''); setMessage('');
    const { error } = await action();
    setBusy(false);
    if (error) { setErreur(error.message); return; }
    setMessage(succes); setLevee(null); setRattachement(null); await charger();
  };
  const lever = () => levee && executer(() => supabase.rpc('lever_defaut_vehicule', {
    p_defaut: levee.id, p_motif: levee.motif.trim(), p_piece: levee.piece || null,
  }), 'Défaut levé.');
  const rattacher = () => rattachement && executer(() => supabase.rpc('rattacher_defaut_vehicule', {
    p_defaut: rattachement.id, p_immobilisation: rattachement.immobilisation || null,
    p_ordre_travail: rattachement.ordre || null, p_motif: rattachement.motif.trim(),
  }), 'Défaut rattaché.');

  return (
    <Panneau titre={titre} action={<button onClick={charger} className="flex items-center gap-1 rounded border border-bordure px-2 py-1 text-xs"><RefreshCw className="h-3 w-3" /> Actualiser</button>}>
      {erreurLecture && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreurLecture}</TexteErreur></p>}
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {message && <p role="status" className="mb-2 rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}
      {defauts === null ? (erreurLecture ? null : <p>Chargement…</p>) : defauts.length === 0 ? <SansDonnees message="Aucun défaut ouvert" detail="Un point non conforme d'un contrôle avant départ ouvre un défaut du camion." /> :
        <ul className="divide-y divide-bordure text-sm">{defauts.map((d) => <li key={d.id} className="py-2">
          <AlertTriangle className="mr-1 inline h-4 w-4 text-danger-texte" aria-hidden="true" />
          {!vehicleId && <b>{engin.get(d.vehicle_id) ?? 'Engin non visible'} · </b>}
          <b>{d.libelle}</b> {d.bloquant ? <Puce teinte="rouge">Bloquant</Puce> : <Puce teinte="orange">Non bloquant</Puce>}
          <span className="block text-xs text-texte-2">Constaté le {quand(d.constate_le)} ({d.source === 'tablette' ? 'tablette du camion' : 'bureau'}) : {d.observation}</span>
          <span className="block text-xs text-texte-2">{d.nb_constats} constat{d.nb_constats > 1 ? 's' : ''}{d.nb_constats > 1 && <>, dernier le {quand(d.dernier_constat_le)} : {d.derniere_observation}</>}</span>
          {(d.immobilisation_id || d.ordre_travail_id) && <span className="block text-xs text-texte-3">
            Rattaché : {[d.immobilisation_id && 'immobilisation', d.ordre_travail_id && 'ordre de travail'].filter(Boolean).join(' et ')}</span>}
          {peutLever && levee?.id !== d.id && rattachement?.id !== d.id && <span className="mt-1 flex gap-1">
            <button onClick={() => { setRattachement(null); setLevee({ id: d.id, motif: '', piece: '' }); }} className="rounded border border-bordure-forte px-2 py-1 text-xs">Lever</button>
            <button onClick={() => { setLevee(null); setRattachement({ id: d.id, immobilisation: '', ordre: '', motif: '' }); }} className="rounded border border-bordure px-2 py-1 text-xs">Rattacher</button>
          </span>}
          {levee?.id === d.id && <div className="mt-2 space-y-2 rounded-lg border border-bordure p-3">
            <label className="block text-xs">Motif de la levée (réparation constatée, pièce changée…) *
              <input aria-label="Motif de la levée" value={levee.motif} onChange={(e) => setLevee({ ...levee, motif: e.target.value })}
                className="mt-1 w-full rounded border border-bordure-forte px-3 py-2 text-sm" placeholder={`${MOTIF_LEVEE_MIN} caractères au moins`} />
            </label>
            <div className="text-xs"><span className="text-texte-3">Preuve facultative (photo, bon de réparation) :</span>
              <ListePieces objetType="defaut_vehicule" objetId={d.id} peutDeposer={peutLever} /></div>
            {pieces.length > 0 && <label className="block text-xs">Pièce retenue comme preuve
              <select aria-label="Pièce de preuve" value={levee.piece} onChange={(e) => setLevee({ ...levee, piece: e.target.value })} className="mt-1 w-full rounded border border-bordure-forte px-3 py-2 text-sm">
                <option value="">Aucune</option>{pieces.map((p) => <option key={p.id} value={p.id}>{p.libelle}</option>)}</select>
            </label>}
            <span className="flex gap-1">
              <button onClick={lever} disabled={busy || !motifLeveeValide(levee.motif)} className="rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50">Confirmer la levée</button>
              <button onClick={() => setLevee(null)} className="rounded border border-bordure px-2 py-1 text-xs">Annuler</button>
            </span>
          </div>}
          {rattachement?.id === d.id && <div className="mt-2 grid gap-2 rounded-lg border border-bordure p-3 sm:grid-cols-2">
            <select aria-label="Immobilisation à rattacher" value={rattachement.immobilisation} onChange={(e) => setRattachement({ ...rattachement, immobilisation: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm">
              <option value="">Aucune immobilisation</option>{immos.filter((x) => x.vehicle_id === d.vehicle_id).map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select>
            <select aria-label="Ordre de travail à rattacher" value={rattachement.ordre} onChange={(e) => setRattachement({ ...rattachement, ordre: e.target.value })} className="rounded border border-bordure-forte px-3 py-2 text-sm">
              <option value="">Aucun ordre de travail</option>{ordres.filter((x) => x.vehicle_id === d.vehicle_id).map((x) => <option key={x.id} value={x.id}>{x.libelle}</option>)}</select>
            <input aria-label="Motif du rattachement" value={rattachement.motif} onChange={(e) => setRattachement({ ...rattachement, motif: e.target.value })} placeholder="Motif *" className="rounded border border-bordure-forte px-3 py-2 text-sm sm:col-span-2" />
            <span className="flex gap-1 sm:col-span-2">
              <button onClick={rattacher} disabled={busy || !rattachementValide(rattachement.immobilisation, rattachement.ordre, rattachement.motif)} className="rounded border border-bordure-forte px-2 py-1 text-xs disabled:opacity-50">Rattacher</button>
              <button onClick={() => setRattachement(null)} className="rounded border border-bordure px-2 py-1 text-xs">Annuler</button>
            </span>
          </div>}
        </li>)}</ul>}
      <Provenance source="defauts_vehicule (points non conformes des contrôles avant départ, bureau et tablette)" heure={heure} />
    </Panneau>
  );
};

// Releves de passation du camion (D-232) : declaratives, saisies par le chauffeur sortant sur la tablette.
export const RelevesCamion = ({ vehicleId }: { vehicleId: string }) => {
  const [releves, setReleves] = useState<ReleveCamion[] | null>(null);
  const [chauffeurs, setChauffeurs] = useState<Map<string, string>>(new Map());
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);

  useEffect(() => {
    supabase.from('releves_camion').select(COLONNES_RELEVE).eq('vehicle_id', vehicleId).order('capture_le', { ascending: false }).limit(10)
      .then(async ({ data, error }) => {
        if (error) { setErreur(`Lecture impossible (relèves) : ${error.message}`); setReleves([]); return; }
        const liste = (data ?? []) as unknown as ReleveCamion[];
        setReleves(liste); setHeure(new Date());
        const ids = [...new Set(liste.map((r) => r.driver_id))];
        if (ids.length) {
          const { data: d } = await supabase.from('drivers').select('id, name').in('id', ids);
          setChauffeurs(new Map((d ?? []).map((x) => [x.id as string, x.name as string])));
        }
      });
  }, [vehicleId]);

  return (
    <Panneau titre="Relèves de passation (déclaratives)">
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {releves === null ? <p>Chargement…</p> : releves.length === 0 ? <SansDonnees message="Aucune relève" detail="Le chauffeur sortant déclare la relève sur la tablette du camion." /> :
        <ul className="divide-y divide-bordure text-sm">{releves.map((r) => <li key={r.id} className="py-2">
          <b>{quand(r.capture_le)}</b> · {chauffeurs.get(r.driver_id) ?? 'Chauffeur non visible'}
          <span className="block text-xs text-texte-2">Compteur : {libelleCompteur(r.compteur_valeur, r.compteur_unite)} · Carburant : {libelleNiveau(r.niveau_carburant)}</span>
          <span className="block text-xs text-texte-2">Défauts ouverts constatés : {r.defauts_constates.length}{r.defauts_deja_leves.length > 0 && ` (dont ${r.defauts_deja_leves.length} déjà levé(s) à la réception)`}</span>
          {r.remarque && <span className="block text-xs text-texte-3">{r.remarque}</span>}
          {r.incoherences.map((i) => <span key={i.code} className="mr-1"><Puce teinte="orange">{libelleIncoherence(i)}</Puce></span>)}
        </li>)}</ul>}
      <Provenance source="releves_camion (tablette du camion ; compteur et niveau estimés, jamais utilisés pour la facturation ni le stock)" heure={heure} />
    </Panneau>
  );
};
