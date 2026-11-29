import { useCallback, useEffect, useState } from 'react';
import { FilePlus2, Printer } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { DocumentImprimable } from './DocumentImprimable';
import { STATUTS_DOCUMENT, type StatutDocument } from './documents';
import { TexteErreur } from '../ui/Etats';

// Documents rattaches a un voyage (D-131), generes depuis les donnees du
// module Voyages. Le document est une photographie ; il ne modifie pas le
// voyage.

interface Doc { id: string; document_number: string; title: string; statut: StatutDocument; genere_le: string }

export const DocumentsVoyage = ({ tripId, peutEcrire }: { tripId: string; peutEcrire: boolean }) => {
  const [docs, setDocs] = useState<Doc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [apercu, setApercu] = useState<string | null>(null);
  const [enCours, setEnCours] = useState(false);

  const charger = useCallback(async () => {
    const { data, error } = await supabase.from('documents')
      .select('id, document_number, title, statut, genere_le')
      .eq('reference_type', 'voyage').eq('reference_id', tripId)
      .order('genere_le', { ascending: false });
    setErreur(error?.message ?? '');
    setDocs(error ? [] : ((data ?? []) as Doc[]));
  }, [tripId]);
  useEffect(() => { charger(); }, [charger]);

  const generer = async () => {
    setEnCours(true); setErreur('');
    const { error } = await supabase.rpc('generer_document', { p_modele: 'FR', p_objet_type: 'voyage', p_objet_id: tripId });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    charger();
  };

  return (
    <Panneau titre="Documents du voyage">
      {peutEcrire && (
        <button onClick={generer} disabled={enCours} className="mb-3 flex items-center gap-2 rounded-lg bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">
          <FilePlus2 className="h-4 w-4" /> Générer la fiche de rotation (FR)
        </button>
      )}
      {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {docs === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
        : docs.length === 0 ? <SansDonnees message="Aucun document" detail="Générer la fiche de rotation depuis ce voyage." />
          : (
            <ul className="space-y-2 text-sm">
              {docs.map((d) => {
                const st = STATUTS_DOCUMENT[d.statut] ?? { texte: d.statut, teinte: 'gris' as const };
                return (
                  <li key={d.id} className="flex flex-wrap items-center justify-between gap-2 rounded-lg border border-bordure p-2">
                    <span><b>{d.document_number}</b> · {d.title} · {new Date(d.genere_le).toLocaleString('fr-FR')}</span>
                    <span className="flex items-center gap-2">
                      <Puce teinte={st.teinte}>{st.texte}</Puce>
                      <button onClick={() => setApercu(d.id)} className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs"><Printer className="h-3 w-3" /> Aperçu</button>
                    </span>
                  </li>
                );
              })}
            </ul>
          )}
      {apercu && <DocumentImprimable documentId={apercu} onFermer={() => setApercu(null)} />}
    </Panneau>
  );
};
