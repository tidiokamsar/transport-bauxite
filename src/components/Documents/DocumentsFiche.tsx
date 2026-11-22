import { useCallback, useEffect, useMemo, useState } from 'react';
import { FilePlus2, Printer, RefreshCw } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { Panneau, Puce, SansDonnees } from '../ui/Panneau';
import { ListePieces } from '../ui/PiecesJointes';
import { DocumentImprimable, type Payload } from './DocumentImprimable';
import { estSignable, MODELE_PAR_TYPE, PREUVES, STATUTS_DOCUMENT, type StatutDocument } from './documents';

// Documents d'une fiche (D-131) : generation, impression, visas et
// signatures, retour du document signe, controle, archivage, reimpression.
// Le serveur verifie le role, l'ordre des etapes, le cachet et les droits ;
// l'ecran ne fait que presenter les actions.

interface Doc {
  id: string; document_number: string; modele_code: string; famille: string; statut: StatutDocument;
  genere_le: string; hash_final: string | null; title: string;
}
interface Cachet { id: string; libelle: string; responsable: string | null; types_documents: string[]; valide_du: string; valide_au: string | null }
interface Piece { id: string; nom: string; depose_le: string }

export const DocumentsFiche = ({ ficheId, typeFiche, peutEcrire }: { ficheId: string; typeFiche: string; peutEcrire: boolean }) => {
  const { profile } = useAuth();
  const [docs, setDocs] = useState<Doc[] | null>(null);
  const [erreur, setErreur] = useState('');
  const [message, setMessage] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [apercu, setApercu] = useState<string | null>(null);
  const [ouvert, setOuvert] = useState<string | null>(null);
  const [motif, setMotif] = useState('');
  const [preuve, setPreuve] = useState('visa_interne');
  const [cachet, setCachet] = useState('');
  const [cachets, setCachets] = useState<Cachet[]>([]);
  const [pieces, setPieces] = useState<Piece[]>([]);
  const [pieceChoisie, setPieceChoisie] = useState('');
  const [gabarit, setGabarit] = useState<Payload | null>(null);
  const [copie, setCopie] = useState<number | null>(null);

  const modele = MODELE_PAR_TYPE[typeFiche] ?? null;

  const charger = useCallback(async () => {
    setErreur('');
    const [d, c] = await Promise.all([
      supabase.from('documents')
        .select('id, document_number, modele_code, famille, statut, genere_le, hash_final, title')
        .eq('fiche_id', ficheId).order('genere_le', { ascending: false }),
      supabase.from('documents_cachets').select('id, libelle, responsable, types_documents, valide_du, valide_au').eq('actif', true),
    ]);
    setErreur(d.error?.message ?? '');
    setDocs(d.error ? [] : ((d.data ?? []) as Doc[]));
    setCachets(c.error ? [] : ((c.data ?? []) as Cachet[]));
  }, [ficheId]);

  useEffect(() => { charger(); }, [charger]);

  useEffect(() => {
    if (!ouvert) { setPieces([]); setPieceChoisie(''); return; }
    supabase.from('pieces_jointes').select('id, nom, depose_le')
      .eq('objet_type', 'document').eq('objet_id', ouvert).is('annule_le', null)
      .order('depose_le', { ascending: false })
      .then(({ data }) => {
        const p = (data ?? []) as Piece[];
        setPieces(p); setPieceChoisie(p[0]?.id ?? '');
      });
  }, [ouvert]);

  const cachetsPossibles = useMemo(() => cachets.filter((c) => !profile?.id || c.responsable === profile.id), [cachets, profile]);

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

  const corriger = async (doc: Doc) => {
    if (motif.trim().length < 5) { setErreur('Motif de correction obligatoire (5 caractères au moins).'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('corriger_document', { p_document: doc.id, p_motif: motif.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotif('');
    setMessage(`Nouvelle version : ${(data as { reference?: string } | null)?.reference ?? ''}.`); charger();
  };

  const annuler = async (doc: Doc) => {
    if (motif.trim().length < 5) { setErreur("Motif d'annulation obligatoire (5 caractères au moins)."); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('annuler_document', { p_document: doc.id, p_motif: motif.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotif(''); setMessage('Document annulé.'); charger();
  };

  const agir = async (doc: Doc, action: 'signe' | 'refuse' | 'retour_correction') => {
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('signer_document', {
      p_document: doc.id, p_action: action,
      p_type_preuve: preuve,
      p_motif: motif.trim() || null,
      p_cachet: cachet || null,
    });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotif(''); setCachet('');
    setMessage(action === 'signe' ? 'Étape enregistrée.' : 'Décision enregistrée.');
    charger();
  };

  const rattacher = async (doc: Doc) => {
    if (!pieceChoisie) { setErreur('Déposer puis choisir le document signé.'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('rattacher_document_signe', { p_document: doc.id, p_piece: pieceChoisie, p_motif: motif.trim() || null });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMessage('Document signé rattaché.'); charger();
  };

  const controler = async (doc: Doc, conforme: boolean) => {
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('controler_document_retourne', { p_document: doc.id, p_conforme: conforme, p_motif: motif.trim() || null });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMessage(conforme ? 'Contrôle conforme.' : 'Document renvoyé pour correction.'); charger();
  };

  const archiver = async (doc: Doc) => {
    setEnCours(true); setErreur(''); setMessage('');
    const { error } = await supabase.rpc('archiver_document', { p_document: doc.id, p_motif: motif.trim() || null });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMessage('Document archivé.'); charger();
  };

  const reimprimer = async (doc: Doc) => {
    if (motif.trim().length < 5) { setErreur('Motif de réimpression obligatoire (5 caractères au moins).'); return; }
    setEnCours(true); setErreur(''); setMessage('');
    const { data, error } = await supabase.rpc('reimprimer_document', { p_document: doc.id, p_motif: motif.trim() });
    setEnCours(false);
    if (error) { setErreur(error.message); return; }
    setMotif('');
    const c = data as { reference?: string; copie?: number } | null;
    setMessage(`Copie n° ${c?.copie ?? ''} du document ${c?.reference ?? ''}.`);
    setCopie(c?.copie ?? null); setApercu(doc.id);
    charger();
  };

  return (
    <div className="space-y-4">
      <Panneau titre="Documents de la fiche">
        <div className="mb-3 flex flex-wrap items-center gap-2">
          {peutEcrire && modele && (
            <button onClick={generer} disabled={enCours} className="flex items-center gap-2 rounded-lg bg-orange-800 px-3 py-2 text-sm font-semibold text-white disabled:opacity-50">
              <FilePlus2 className="h-4 w-4" /> Générer {modele}
            </button>
          )}
          {peutEcrire && modele && (
            <button onClick={gabaritVierge} disabled={enCours} className="rounded-lg border border-stone-200 bg-white px-3 py-2 text-sm">Gabarit vierge (sans numéro)</button>
          )}
          <button onClick={charger} className="flex items-center gap-2 rounded-lg border border-stone-200 bg-white px-3 py-2 text-sm"><RefreshCw className="h-4 w-4" /> Actualiser</button>
        </div>
        <p className="mb-2 text-xs text-stone-500">Le document est une photographie des données autorisées ; il ne remplace pas la fiche. La signature manuscrite sur papier reste valable : déposer le document signé puis le rattacher.</p>
        {erreur && <p role="alert" className="mb-2 rounded-lg bg-red-50 p-3 text-sm text-red-700">{erreur}</p>}
        {message && <p role="status" className="mb-2 rounded-lg bg-green-50 p-3 text-sm text-green-800">{message}</p>}

        {docs === null ? <p role="status" className="text-sm text-stone-500">Chargement…</p>
          : docs.length === 0 ? <SansDonnees message="Aucun document" detail="Générer un document à partir de cette fiche." />
            : (
              <ul className="space-y-2">
                {docs.map((doc) => {
                  const st = STATUTS_DOCUMENT[doc.statut] ?? { texte: doc.statut, teinte: 'gris' as const };
                  const ouvertIci = ouvert === doc.id;
                  return (
                    <li key={doc.id} className="rounded-lg border border-stone-200 p-3">
                      <div className="flex flex-wrap items-center justify-between gap-2">
                        <div>
                          <p className="font-semibold">{doc.document_number} · {doc.title}</p>
                          <p className="text-xs text-stone-500">{doc.modele_code} · généré le {new Date(doc.genere_le).toLocaleString('fr-FR')}</p>
                        </div>
                        <div className="flex flex-wrap items-center gap-2">
                          <Puce teinte={st.teinte}>{st.texte}</Puce>
                          <button onClick={() => { setCopie(null); setApercu(doc.id); }} className="flex items-center gap-1 rounded border border-stone-300 px-2 py-1 text-xs"><Printer className="h-3 w-3" /> Aperçu / imprimer</button>
                          <button onClick={() => setOuvert(ouvertIci ? null : doc.id)} className="rounded border border-stone-300 px-2 py-1 text-xs">{ouvertIci ? 'Fermer' : 'Actions'}</button>
                        </div>
                      </div>
                      {ouvertIci && (
                        <div className="mt-3 space-y-3 rounded-lg bg-stone-50 p-3 text-sm">
                          {estSignable(doc.statut) && (
                            <div className="space-y-2">
                              <p className="font-semibold">Visa / signature</p>
                              <div className="grid gap-2 sm:grid-cols-3">
                                <label className="text-xs">Preuve
                                  <select value={preuve} onChange={(e) => setPreuve(e.target.value)} className="mt-1 w-full rounded border border-stone-300 px-2 py-1">
                                    {PREUVES.map((p) => <option key={p.valeur} value={p.valeur}>{p.libelle}</option>)}
                                  </select>
                                </label>
                                <label className="text-xs">Cachet (si requis)
                                  <select value={cachet} onChange={(e) => setCachet(e.target.value)} className="mt-1 w-full rounded border border-stone-300 px-2 py-1">
                                    <option value="">Aucun</option>
                                    {cachetsPossibles.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}
                                  </select>
                                </label>
                                <label className="text-xs">Motif (refus, correction, réimpression)
                                  <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 w-full rounded border border-stone-300 px-2 py-1" />
                                </label>
                              </div>
                              <div className="flex flex-wrap gap-2">
                                <button onClick={() => agir(doc, 'signe')} disabled={enCours} className="rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white">Signer / viser</button>
                                <button onClick={() => agir(doc, 'refuse')} disabled={enCours} className="rounded-lg border border-red-200 px-3 py-1.5 text-xs font-semibold text-red-700">Refuser</button>
                                <button onClick={() => agir(doc, 'retour_correction')} disabled={enCours} className="rounded-lg border border-orange-200 px-3 py-1.5 text-xs font-semibold text-orange-800">Retour correction</button>
                              </div>
                            </div>
                          )}

                          {(doc.statut === 'signe' || doc.statut === 'attente_retour') && (
                            <div className="space-y-2">
                              <p className="font-semibold">Document signé retourné</p>
                              <ListePieces objetType="document" objetId={doc.id} peutDeposer={peutEcrire} />
                              <div className="flex flex-wrap items-end gap-2">
                                <label className="text-xs">Pièce retournée
                                  <select value={pieceChoisie} onChange={(e) => setPieceChoisie(e.target.value)} className="mt-1 block min-w-56 rounded border border-stone-300 px-2 py-1">
                                    <option value="">Aucune</option>
                                    {pieces.map((p) => <option key={p.id} value={p.id}>{p.nom}</option>)}
                                  </select>
                                </label>
                                <button onClick={() => rattacher(doc)} disabled={enCours} className="rounded-lg bg-orange-800 px-3 py-1.5 text-xs font-semibold text-white">Rattacher le document signé</button>
                              </div>
                            </div>
                          )}

                          {doc.statut === 'retourne' && (
                            <div className="flex flex-wrap gap-2">
                              <button onClick={() => controler(doc, true)} disabled={enCours} className="rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white">Contrôle conforme</button>
                              <button onClick={() => controler(doc, false)} disabled={enCours} className="rounded-lg border border-red-200 px-3 py-1.5 text-xs font-semibold text-red-700">Refuser le retour</button>
                            </div>
                          )}

                          {!estSignable(doc.statut) && !['archive', 'remplace', 'annule'].includes(doc.statut) && (
                            <label className="block text-xs">Motif (correction, annulation, réimpression)
                              <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 w-full rounded border border-stone-300 px-2 py-1" />
                            </label>
                          )}
                          {doc.statut === 'a_corriger' && (
                            <button onClick={() => corriger(doc)} disabled={enCours} className="rounded-lg bg-orange-800 px-3 py-1.5 text-xs font-semibold text-white">Corriger : nouvelle version</button>
                          )}
                          {!['archive', 'remplace', 'annule'].includes(doc.statut) && (
                            <button onClick={() => annuler(doc)} disabled={enCours} className="rounded-lg border border-red-200 px-3 py-1.5 text-xs font-semibold text-red-700">Annuler le document</button>
                          )}
                          {['signe', 'attente_retour', 'retourne', 'controle', 'archive'].includes(doc.statut) && (
                            <div className="flex flex-wrap gap-2">
                              {(doc.statut === 'signe' || doc.statut === 'controle') && <button onClick={() => archiver(doc)} disabled={enCours} className="rounded-lg border border-stone-300 px-3 py-1.5 text-xs font-semibold">Archiver</button>}
                              <button onClick={() => reimprimer(doc)} disabled={enCours} className="rounded-lg border border-stone-300 px-3 py-1.5 text-xs font-semibold">Réimprimer une copie identifiée</button>
                            </div>
                          )}

                          {doc.statut === 'archive' && (
                            <p className="text-xs text-stone-600">Document archivé. Empreinte finale : {doc.hash_final ?? 'sans donnée'}.</p>
                          )}
                        </div>
                      )}
                    </li>
                  );
                })}
              </ul>
            )}
      </Panneau>

      {apercu && <DocumentImprimable key={`${apercu}-${copie ?? 0}`} documentId={apercu} copie={copie} onFermer={() => { setApercu(null); setCopie(null); }} />}
      {gabarit && <DocumentImprimable vierge={gabarit} onFermer={() => setGabarit(null)} />}
    </div>
  );
};
