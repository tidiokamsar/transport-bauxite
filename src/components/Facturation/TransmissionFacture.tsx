import { useCallback, useEffect, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { TexteErreur } from '../ui/Etats';

const etats = {
  prepared: 'Préparée', queued: 'En attente', sending: 'En cours d’envoi', sent: 'Envoyée',
  destination_server: 'Remise au serveur de destination', delivered: 'Remise au destinataire', acknowledged: 'Accusé de réception reçu', failed: 'Échec',
};
type Etat = keyof typeof etats;
interface Evenement { id: number; statut: Etat; cree_le: string; preuve: string | null }
interface Transmission {
  id: string; destinataire: string; statut: Etat; reprise_autorisee: boolean;
  sha256: string; evenements_transmission: Evenement[];
}
interface Document { id: string; document_number: string }
const bouton = 'rounded-lg border px-3 py-2 font-semibold disabled:opacity-50';

export function TransmissionFacture({ id, ecrire }: { id: string; ecrire: boolean }) {
  const [documents, setDocuments] = useState<Document[]>([]);
  const [liste, setListe] = useState<Transmission[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [occupe, setOccupe] = useState(false);
  const charger = useCallback(async () => {
    setOccupe(true);
    setErreur('');
    const [docs, envois] = await Promise.all([
      supabase.from('documents').select('id,document_number').eq('modele_code', 'FACT-CBG')
        .eq('reference_type', 'facture').eq('reference_id', id).in('statut', ['signe', 'attente_retour', 'retourne', 'controle', 'archive']),
      supabase.from('transmissions_facture')
        .select('id,destinataire,statut,reprise_autorisee,sha256,evenements_transmission(id,statut,cree_le,preuve)')
        .eq('facture_id', id).order('cree_le', { ascending: false }),
    ]);
    const probleme = docs.error || envois.error;
    setErreur(probleme?.message ?? '');
    setListe(probleme ? null : envois.data as Transmission[]);
    setDocuments(docs.data ?? []);
    setOccupe(false);
  }, [id]);

  useEffect(() => { void charger(); }, [charger]);

  async function executer(action: string, argumentsRpc: Record<string, string>) {
    setOccupe(true);
    const { error } = await supabase.rpc(action, argumentsRpc);
    if (error) {
      setErreur(error.message);
      setOccupe(false);
      return;
    }
    await charger();
  }

  return <section aria-label="Transmission au client" className="space-y-4 text-sm">
    <button className={bouton} disabled={occupe} onClick={charger}>Actualiser le suivi</button>
    <p>L’envoi effectif exige un service configuré et une adresse autorisée pour cette facture. « Envoyée » indique que le relais a accepté le message. La remise et l’accusé de réception exigent chacun une preuve.</p>
    {erreur && <p role="alert"><TexteErreur>{erreur}</TexteErreur></p>}
    {liste && ecrire && (documents.length ? <form className="flex flex-wrap items-end gap-3" onSubmit={event => {
      event.preventDefault();
      const champs = new FormData(event.currentTarget);
      void executer('preparer_transmission_facture', {
        p_document_id: String(champs.get('document')), p_canal: 'email', p_destinataire: String(champs.get('email')),
      });
    }}>
      <label>Document officiel<select className="block rounded border p-2" name="document" required>
        {documents.map(doc => <option key={doc.id} value={doc.id}>{doc.document_number}</option>)}
      </select></label>
      <label>Adresse du client<input className="block rounded border p-2" name="email" type="email" required /></label>
      <button className={bouton} disabled={occupe}>Préparer la transmission</button>
    </form> : <p>Finalisez le PDF dans l’onglet Document officiel.</p>)}
    {liste?.length === 0 && <p>Aucune transmission visible.</p>}
    {liste?.map(t => <article key={t.id} className="space-y-2 rounded-xl border p-4">
      <h3 className="font-bold">{t.destinataire} · {etats[t.statut]}</h3>
      <p className="break-all text-xs">Empreinte du PDF · {t.sha256}</p>
      {ecrire && (t.statut === 'prepared' || (t.statut === 'failed' && t.reprise_autorisee)) &&
        <button className={bouton} disabled={occupe} onClick={() => void executer('avancer_transmission_facture', { p_id: t.id, p_statut: 'queued' })}>
          {t.statut === 'failed' ? 'Réessayer' : 'Mettre en attente'}
        </button>}
      {t.statut === 'failed' && !t.reprise_autorisee && <p>Reprise suspendue. Vérifiez le résultat auprès du relais.</p>}
      <details><summary>Historique des échanges</summary>
        <ol>{[...t.evenements_transmission].sort((a, b) => a.id - b.id).map(e =>
          <li key={e.id} className="break-words py-1">{new Date(e.cree_le).toLocaleString('fr-FR')} · {etats[e.statut]} {e.preuve}</li>)}</ol>
      </details>
    </article>)}
  </section>;
}
