import { useCallback, useEffect, useState } from 'react';
import { Lock } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { TexteErreur } from '../ui/Etats';

// Cloture des rotations d'une facture emise (lot T3, KD-06). La cloture est
// un geste humain : le serveur (cloturer_rotations_facture) ne clot que les
// voyages acceptes de la facture emise, un evenement trip_events par voyage ;
// avant l'emission, toute cloture d'un voyage accepte est refusee.

export const ClotureRotations = ({ factureId, tripIds, peutEcrire }: { factureId: string; tripIds: string[]; peutEcrire: boolean }) => {
  const [aCloturer, setACloturer] = useState<number | null>(null);
  const [motif, setMotif] = useState('');
  const [message, setMessage] = useState('');
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const cle = tripIds.join(',');

  const compter = useCallback(async () => {
    const ids = cle ? cle.split(',') : [];
    if (ids.length === 0) { setACloturer(0); return; }
    const { data, error } = await supabase.from('v_rotations_statut').select('trip_id, cloture_possible').in('trip_id', ids);
    if (error) { setErreur(`Statut des rotations indisponible : ${error.message}`); setACloturer(null); return; }
    setACloturer(((data ?? []) as { trip_id: string; cloture_possible: boolean | null }[]).filter((x) => ids.includes(x.trip_id) && x.cloture_possible).length);
  }, [cle]);
  useEffect(() => { compter(); }, [compter]);

  const cloturer = async () => {
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('cloturer_rotations_facture', { p_facture: factureId, p_motif: motif.trim() || null });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMessage(`${Number(data ?? 0)} rotation(s) clôturée(s), chacune journalisée dans son voyage.`);
    setMotif('');
    await compter();
  };

  return <section aria-label="Clôture des rotations" className="mb-3 rounded-xl border border-bordure bg-surface-2 p-3 text-sm">
    <p className="font-semibold text-texte">Clôture des rotations</p>
    <p className="text-xs text-texte-3">Facture émise : ses voyages acceptés peuvent être clôturés. Aucune clôture automatique.</p>
    {aCloturer === null ? null : aCloturer === 0
      ? <p className="mt-1 text-texte-2">Aucune rotation acceptée à clôturer.</p>
      : <div className="mt-2 flex flex-wrap items-end gap-2">
        <span className="text-texte-2">{aCloturer} rotation(s) acceptée(s) à clôturer.</span>
        {peutEcrire && <>
          <label className="text-xs text-texte-2">Motif (facultatif)
            <input value={motif} onChange={(e) => setMotif(e.target.value)} className="ml-2 rounded border border-bordure-forte px-2 py-1 text-sm" />
          </label>
          <button onClick={cloturer} disabled={enCours} className="flex items-center gap-1 rounded-lg bg-texte px-3 py-1.5 text-xs font-semibold text-surface disabled:opacity-50">
            <Lock className="h-3 w-3" /> Clôturer les rotations de cette facture
          </button>
        </>}
      </div>}
    {message && <p role="status" className="mt-2 text-succes-texte">{message}</p>}
    {erreur && <p role="alert" className="mt-2 rounded bg-danger-doux p-2 text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
  </section>;
};
