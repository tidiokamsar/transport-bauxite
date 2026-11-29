import { useCallback, useEffect, useState } from 'react';
import { FilePlus2, Printer, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { DocumentImprimable, type Payload } from './DocumentImprimable';
import { ActionsDocument } from './ActionsDocument';
import { DocumentOfficielObjet } from './DocumentOfficielObjet';
import { MODELE_PAR_TYPE, STATUTS_DOCUMENT, type StatutDocument } from './documents';
import { TexteErreur } from '../ui/Etats';

// Documents d'une fiche (D-131) : generation, impression, visas et
// signatures, retour du document signe, controle, archivage, reimpression.
// Le serveur verifie le role, l'ordre des etapes, le cachet et les droits ;
// l'ecran ne fait que presenter les actions.

interface Doc {
  id: string; document_number: string; modele_code: string; famille: string; statut: StatutDocument;
  genere_le: string; hash_final: string | null; title: string;
}

export const DocumentsFiche = ({ ficheId, typeFiche, etatFiche, peutEcrire }: { ficheId: string; typeFiche: string; etatFiche?: string; peutEcrire: boolean }) => {
  const { profile, hasPermission } = useAuth();
  const [docs, setDocs] = useState<Doc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);
  const [ouvert, setOuvert] = useState<string | null>(null);
  const [gabarit, setGabarit] = useState<Payload | null>(null);
  const [copie, setCopie] = useState<number | null>(null);

  const modele = MODELE_PAR_TYPE[typeFiche] ?? null;

  const charger = useCallback(async () => {
    setErreur('');
    const d = await supabase.from('documents')
      .select('id, document_number, modele_code, famille, statut, genere_le, hash_final, title')
      .eq('fiche_id', ficheId).order('genere_le', { ascending: false });
    setErreur(d.error?.message ?? '');
    setDocs(d.error ? [] : ((d.data ?? []) as Doc[]));
  }, [ficheId]);

  useEffect(() => { charger(); }, [charger]);

  const generer = async () => {
    if (!modele) { setErreur('Aucun modèle documentaire pour ce type de fiche.'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('generer_document', { p_modele: modele, p_fiche: ficheId });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMessage(`Document généré : ${(data as { reference?: string } | null)?.reference ?? ''}.`);
    charger();
  };

  // Gabarit de secours non numéroté (D-137) : la fiche vierge normale est la
  // fiche numérotée du cycle, imprimée depuis la fiche elle-même.
  const gabaritVierge = async () => {
    if (!modele) return;
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('tracer_impression_vierge', { p_modele: modele, p_site: profile?.site_id ?? null, p_nombre: 1 });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setGabarit((data ?? null) as Payload | null);
  };

  return (
    <div className="space-y-4">
      <Panneau titre="Documents de la fiche">
        <div className="mb-3 flex flex-wrap items-center gap-2">
          {peutEcrire && modele && (
            <button onClick={generer} disabled={enCours} className="flex items-center gap-2 rounded-lg bg-action-survol px-3 py-2 text-sm font-semibold text-action-texte disabled:opacity-50">
              <FilePlus2 className="h-4 w-4" /> Générer {modele}
            </button>
          )}
          {peutEcrire && modele && (
            <button onClick={gabaritVierge} disabled={enCours} className="rounded-lg border border-bordure bg-surface px-3 py-2 text-sm">Gabarit vierge (sans numéro)</button>
          )}
          <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-bordure bg-surface px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
        </div>
        <p className="mb-2 text-xs text-texte-3">Le document est une photographie des données autorisées ; il ne remplace pas la fiche. La signature manuscrite sur papier reste valable : déposer le document signé puis le rattacher.</p>
        {erreur && <p role="alert" className="mb-2 rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
        {message && <p role="status" className="mb-2 rounded-lg bg-succes-doux p-3 text-sm text-succes-texte">{message}</p>}

        {docs === null ? <p role="status" className="text-sm text-texte-3">Chargement…</p>
          : docs.length === 0 ? <SansDonnees message="Aucun document" detail="Générer un document à partir de cette fiche." />
            : (
              <ul className="space-y-2">
                {docs.map((doc) => {
                  const st = STATUTS_DOCUMENT[doc.statut] ?? { texte: doc.statut, teinte: 'gris' as const };
                  const ouvertIci = ouvert === doc.id;
                  return (
                    <li key={doc.id} className="rounded-lg border border-bordure p-3">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <div>
                          <p className="font-semibold">{doc.document_number} · {doc.title}</p>
                          <p className="text-xs text-texte-3">{doc.modele_code} · généré le {new Date(doc.genere_le).toLocaleString('fr-FR')}</p>
                        </div>
                        <div className="flex flex-wrap items-center gap-2">
                          <Puce teinte={st.teinte}>{st.texte}</Puce>
                          <button onClick={() => { setCopie(null); setApercu(doc.id); }} className="flex items-center gap-1 rounded border border-bordure-forte px-2 py-1 text-xs"><Printer className="h-3 w-3" /> Aperçu / imprimer</button>
                          <button onClick={() => setOuvert(ouvertIci ? null : doc.id)} className="rounded border border-bordure-forte px-2 py-1 text-xs">{ouvertIci ? 'Fermer' : 'Actions'}</button>
                        </div>
                      </div>
                      {ouvertIci && (
                        <div className="mt-3">
                          <ActionsDocument doc={doc} peutEcrire={peutEcrire}
                            onFait={(m) => { setMessage(m); charger(); }}
                            onCopie={(c) => { setCopie(c); setApercu(doc.id); }} />
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
      </Panneau>

      {/* PV d'inventaire (D-175) : document officiel d'une fiche FINV validee, module Stocks. */}
      {typeFiche === 'inventaire' && (
        <DocumentOfficielObjet modele="PV-INV" objetType="inventaire" objetId={ficheId} titre="Procès-verbal d'inventaire (document officiel)"
          peutGenerer={hasPermission('stock', 'create') || hasPermission('stock', 'edit')}
          condition={etatFiche === 'validee' || etatFiche === 'archivee' ? null : 'Le PV se génère sur une fiche d\'inventaire validée.'} />
      )}

      {apercu && <DocumentImprimable key={`${apercu}-${copie ?? 0}`} documentId={apercu} copie={copie} onFermer={() => { setApercu(null); setCopie(null); }} />}
      {gabarit && <DocumentImprimable vierge={gabarit} onFermer={() => setGabarit(null)} />}
    </div>
  );
};
