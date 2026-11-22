import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { LienFiche } from '../Fiches/socle/LienFiche';
import { CHAMP_FENETRE } from '../ui/Fenetre';
import { Panneau, Provenance } from '../ui/Panneau';
import { STATUTS_BON, type StatutBon } from './achats';

// Demandes d'approvisionnement (D-174) : nees des fiches FDEM validees (rien
// avant la validation, D-138), jamais saisies ici. L'acheteur traite chaque
// demande une fois, par traiter_demande_approvisionnement : rattachee a un
// bon de commande (cree au prix du fournisseur dans ce module), servie par
// le stock ou refusee, avec motif. Aucun prix sur la demande.

interface Demande {
  id: string; numero: string; designation: string; quantite: number; unite: string | null; besoin: string; delai: string | null;
  service_demandeur: string | null; demandeur: string | null; enregistre_le: string; fiche_id: string | null;
  vehicles: { registration: string } | null; fiches_terrain: { numero: string; etat: string } | null;
}
interface BonOuvert { id: string; po_number: string; status: StatutBon }

type Decision = 'commandee' | 'servie_stock' | 'refusee';

export const DemandesApprovisionnement = ({ onTraitee }: { onTraitee?: () => void }) => {
  const { hasPermission } = useAuth();
  const peutAcheter = hasPermission('purchases', 'create') || hasPermission('purchases', 'edit');
  const [demandes, setDemandes] = useState<Demande[] | null>(null);
  const [bons, setBons] = useState<BonOuvert[]>([]);
  const [erreur, setErreur] = useState('');
  const [heure, setHeure] = useState<Date | null>(null);
  const [ouverte, setOuverte] = useState<string | null>(null);
  const [bon, setBon] = useState('');
  const [motif, setMotif] = useState('');
  const [occupe, setOccupe] = useState(false);

  const charger = useCallback(async () => {
    const [d, b] = await Promise.all([
      supabase.from('demandes_approvisionnement')
        .select('id, numero, designation, quantite, unite, besoin, delai, service_demandeur, demandeur, enregistre_le, fiche_id, vehicles(registration), fiches_terrain(numero, etat)')
        .eq('statut', 'a_traiter').order('enregistre_le'),
      supabase.from('purchase_orders').select('id, po_number, status').in('status', ['draft', 'submitted', 'approved', 'partially_received'])
        .order('created_at', { ascending: false }),
    ]);
    setErreur(d.error ? `Demandes indisponibles : ${d.error.message}` : b.error ? `Bons de commande indisponibles : ${b.error.message}` : '');
    setDemandes(d.error ? null : ((d.data ?? []) as unknown as Demande[]));
    setBons((b.data ?? []) as BonOuvert[]);
    setHeure(new Date());
  }, []);
  useEffect(() => { charger(); }, [charger]);

  const traiter = async (id: string, decision: Decision) => {
    setOccupe(true); setErreur('');
    const { error } = await supabase.rpc('traiter_demande_approvisionnement', {
      p_id: id, p_decision: decision, p_bon_commande: decision === 'commandee' ? bon : null, p_motif: motif.trim() || null,
    });
    setOccupe(false);
    if (error) { setErreur(error.message); return; }
    setOuverte(null); setBon(''); setMotif('');
    await charger();
    onTraitee?.();
  };

  if (demandes !== null && demandes.length === 0 && !erreur) return null;
  return (
    <Panneau titre={`Demandes d'approvisionnement à traiter${demandes ? ` (${demandes.length})` : ''}`}>
      {erreur && <p role="alert" className="mb-3 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
      {demandes === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p> : (
        <div className="overflow-x-auto">
          <table className="w-full text-sm" aria-label="Demandes d'approvisionnement à traiter">
            <thead><tr className="border-b border-stone-200 text-left text-stone-500">
              <th className="py-2">N°</th><th>Article</th><th>Quantité</th><th>Besoin</th><th>Délai</th><th>Demandeur</th><th>Fiche</th><th />
            </tr></thead>
            <tbody>{demandes.map((d) => (
              <tr key={d.id} className="border-b border-stone-100 align-top">
                <td className="py-1.5 font-mono text-xs">{d.numero}</td>
                <td>{d.designation}{d.vehicles && <span className="block text-xs text-stone-500">engin {d.vehicles.registration}</span>}</td>
                <td>{d.quantite.toLocaleString('fr-FR')} {d.unite ?? ''}</td>
                <td>{d.besoin}</td>
                <td>{d.delai ?? '—'}</td>
                <td>{[d.service_demandeur, d.demandeur].filter(Boolean).join(' · ') || '—'}</td>
                <td><LienFiche ficheId={d.fiche_id} numero={d.fiches_terrain?.numero} etat={d.fiches_terrain?.etat} /></td>
                <td className="text-right">
                  {peutAcheter && ouverte !== d.id && (
                    <button type="button" onClick={() => { setOuverte(d.id); setBon(''); setMotif(''); }} className="rounded border border-stone-300 px-2 py-1 text-xs font-semibold">Traiter</button>
                  )}
                  {ouverte === d.id && (
                    <div className="flex min-w-64 flex-col gap-2 text-left">
                      <label className="flex flex-col text-xs font-medium text-stone-700">Bon de commande
                        <select value={bon} onChange={(e) => setBon(e.target.value)} className={CHAMP_FENETRE} aria-label={`Bon de commande pour ${d.numero}`}>
                          <option value="">Choisir un bon (créé au préalable)</option>
                          {bons.map((b) => <option key={b.id} value={b.id}>{b.po_number} · {STATUTS_BON[b.status]?.texte ?? b.status}</option>)}
                        </select>
                      </label>
                      <label className="flex flex-col text-xs font-medium text-stone-700">Motif (servie par le stock ou refus)
                        <input value={motif} onChange={(e) => setMotif(e.target.value)} className={CHAMP_FENETRE} aria-label={`Motif pour ${d.numero}`} />
                      </label>
                      <div className="flex flex-wrap gap-1">
                        <button type="button" disabled={occupe || !bon} onClick={() => traiter(d.id, 'commandee')} className="rounded bg-orange-800 px-2 py-1 text-xs font-semibold text-white disabled:opacity-50">Rattacher au bon</button>
                        <button type="button" disabled={occupe || motif.trim().length < 3} onClick={() => traiter(d.id, 'servie_stock')} className="rounded border border-stone-300 px-2 py-1 text-xs font-semibold disabled:opacity-50">Servie par le stock</button>
                        <button type="button" disabled={occupe || motif.trim().length < 3} onClick={() => traiter(d.id, 'refusee')} className="rounded border border-red-300 px-2 py-1 text-xs font-semibold text-red-700 disabled:opacity-50">Refuser</button>
                        <button type="button" onClick={() => setOuverte(null)} className="px-2 py-1 text-xs text-stone-500">Fermer</button>
                      </div>
                    </div>
                  )}
                </td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      )}
      <Provenance source="fiches FDEM validées (demandes_approvisionnement) ; traitement par l'acheteur, journalisé" heure={heure} />
    </Panneau>
  );
};
