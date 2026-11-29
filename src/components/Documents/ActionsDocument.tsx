import { useEffect, useMemo, useState } from 'react';
import { supabase } from '../../lib/supabase';
import { useAuth } from '../../contexts/AuthContext';
import { ListePieces } from '../ui/PiecesJointes';
import { PdfDocument } from './PdfDocument';
import { estSignable, pieceHorsRetour, PREUVES, type StatutDocument } from './documents';
import { PreuveEtape } from './PreuveEtape';
import { TexteErreur } from '../ui/Etats';

// Actions sur un document (D-131, repris par D-137 ; extrait au deuxieme
// usage, D-146) : visa ou signature, refus ou renvoi motive, retour du papier
// signe, controle, correction par nouvelle version, annulation, archivage,
// reimpression d'une copie identifiee, PDF produit par le serveur (D-177).
// Le serveur verifie le role, l'ordre
// des etapes, le cachet, la separation des taches et les droits ; l'ecran ne
// fait que presenter les actions et afficher la reponse du serveur.

export interface DocumentAction { id: string; statut: StatutDocument; hash_final: string | null }
interface Cachet { id: string; libelle: string; responsable: string | null; type_cachet: string | null }
interface Piece { id: string; nom: string; depose_le: string }

export const ActionsDocument = ({ doc, peutEcrire, onFait, onCopie }: {
  doc: DocumentAction;
  /** Droit d'ecriture du module : depot du papier signe. */
  peutEcrire: boolean;
  /** Appele apres une action reussie, avec le message a afficher. */
  onFait: (message: string, nouveauDocument?: string | null) => void;
  /** Copie numerotee creee : ouvrir l'apercu avec la mention COPIE n° x. */
  onCopie: (copie: number | null) => void;
}) => {
  const { profile } = useAuth();
  const [erreur, setErreur] = useState('');
  const [enCours, setEnCours] = useState(false);
  const [motif, setMotif] = useState('');
  const [preuve, setPreuve] = useState('visa_interne');
  const [cachet, setCachet] = useState('');
  const [cachets, setCachets] = useState<Cachet[]>([]);
  const [pieces, setPieces] = useState<Piece[]>([]);
  const [pieceChoisie, setPieceChoisie] = useState('');
  // Derniere signature du circuit faite depuis cet ecran : PDF produit aussitot.
  const [pdfAuto, setPdfAuto] = useState(false);

  useEffect(() => {
    supabase.from('documents_cachets').select('id, libelle, responsable, type_cachet').eq('actif', true)
      .then(({ data, error }) => setCachets(error ? [] : ((data ?? []) as Cachet[])));
  }, []);

  useEffect(() => {
    supabase.from('pieces_jointes').select('id, nom, depose_le, chemin')
      .eq('objet_type', 'document').eq('objet_id', doc.id).is('annule_le', null)
      .order('depose_le', { ascending: false })
      .then(({ data }) => {
        // Le PDF produit par le serveur (D-177) et le trace de signature a
        // l'ecran (D-255) ne sont pas le retour du papier signe.
        const p = ((data ?? []) as (Piece & { chemin: string })[]).filter((x) => !pieceHorsRetour(x.chemin));
        setPieces(p); setPieceChoisie(p[0]?.id ?? '');
      });
  }, [doc.id, doc.statut]);

  const cachetsPossibles = useMemo(() => cachets.filter((c) => !profile?.id || c.responsable === profile.id), [cachets, profile]);

  const appeler = async (fn: string, args: Record<string, unknown>, message: (data: unknown) => string, motifRequis?: string) => {
    if (motifRequis && motif.trim().length < 5) { setErreur(motifRequis); return null; }
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.rpc(fn, args);
    setEnCours(false);
    if (error) { setErreur(error.message); return null; }
    setMotif(''); setCachet('');
    onFait(message(data), (data as { id?: string } | null)?.id ?? null);
    return data;
  };

  const agir = async (action: 'signe' | 'refuse' | 'retour_correction') => {
    const data = await appeler('signer_document', {
      p_document: doc.id, p_action: action, p_type_preuve: preuve, p_motif: motif.trim() || null, p_cachet: cachet || null,
    }, () => (action === 'signe' ? 'Étape enregistrée.' : 'Décision enregistrée.'),
    action === 'signe' ? undefined : 'Motif obligatoire pour refuser ou renvoyer (5 caractères au moins).');
    const statut = (data as { statut?: string } | null)?.statut;
    if (action === 'signe' && (statut === 'signe' || statut === 'attente_retour')) setPdfAuto(true);
  };

  const rattacher = () => {
    if (!pieceChoisie) { setErreur('Déposer puis choisir le document signé.'); return; }
    appeler('rattacher_document_signe', { p_document: doc.id, p_piece: pieceChoisie, p_motif: motif.trim() || null }, () => 'Document signé rattaché.');
  };

  const reimprimer = async () => {
    const data = await appeler('reimprimer_document', { p_document: doc.id, p_motif: motif.trim() },
      (d) => { const c = d as { reference?: string; copie?: number } | null; return `Copie n° ${c?.copie ?? ''} du document ${c?.reference ?? ''}.`; },
      'Motif de réimpression obligatoire (5 caractères au moins).');
    if (data) onCopie((data as { copie?: number }).copie ?? null);
  };

  const fini = ['archive', 'remplace', 'annule'].includes(doc.statut);

  return (
    <div className="space-y-3 rounded-lg bg-surface-2 p-3 text-sm">
      {erreur && <p role="alert" className="rounded-lg bg-danger-doux p-3 text-sm text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {estSignable(doc.statut) && (
        <div className="space-y-2">
          <p className="font-semibold">Visa / signature</p>
          <div className="grid gap-2 sm:grid-cols-3">
            <label className="text-xs">Preuve
              <select value={preuve} onChange={(e) => setPreuve(e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-1">
                {PREUVES.map((p) => <option key={p.valeur} value={p.valeur}>{p.libelle}</option>)}
              </select>
            </label>
            <label className="text-xs">Cachet (si requis)
              <select value={cachet} onChange={(e) => setCachet(e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-1">
                <option value="">Aucun</option>
                {cachetsPossibles.map((c) => <option key={c.id} value={c.id}>{c.libelle}</option>)}
              </select>
            </label>
            <label className="text-xs">Motif (refus, renvoi)
              <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-1" />
            </label>
          </div>
          <div className="flex flex-wrap gap-2">
            <button onClick={() => agir('signe')} disabled={enCours} className="rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white">Signer / viser</button>
            <button onClick={() => agir('refuse')} disabled={enCours} className="rounded-lg border border-danger-point/30 px-3 py-1.5 text-xs font-semibold text-danger-texte">Refuser</button>
            <button onClick={() => agir('retour_correction')} disabled={enCours} className="rounded-lg border border-action/30 px-3 py-1.5 text-xs font-semibold text-action-doux-texte">Renvoyer en correction</button>
          </div>
          <PreuveEtape documentId={doc.id} cachet={cachet} motif={motif} onFait={(m, statut) => {
            setMotif(''); setCachet('');
            if (statut === 'signe' || statut === 'attente_retour') setPdfAuto(true);
            onFait(m, null);
          }} />
        </div>
      )}

      {(doc.statut === 'signe' || doc.statut === 'attente_retour') && (
        <div className="space-y-2">
          <p className="font-semibold">Document signé retourné (papier signé et cacheté, scanné)</p>
          <ListePieces objetType="document" objetId={doc.id} peutDeposer={peutEcrire} />
          <div className="flex flex-wrap items-end gap-2">
            <label className="text-xs">Pièce retournée
              <select value={pieceChoisie} onChange={(e) => setPieceChoisie(e.target.value)} className="mt-1 block min-w-56 rounded border border-bordure-forte px-2 py-1">
                <option value="">Aucune</option>
                {pieces.map((p) => <option key={p.id} value={p.id}>{p.nom}</option>)}
              </select>
            </label>
            <button onClick={rattacher} disabled={enCours} className="rounded-lg bg-action-survol px-3 py-1.5 text-xs font-semibold text-action-texte">Rattacher le document signé</button>
          </div>
        </div>
      )}

      {doc.statut === 'retourne' && (
        <div className="flex flex-wrap gap-2">
          <button onClick={() => appeler('controler_document_retourne', { p_document: doc.id, p_conforme: true, p_motif: motif.trim() || null }, () => 'Contrôle conforme.')}
            disabled={enCours} className="rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white">Contrôle conforme</button>
          <button onClick={() => appeler('controler_document_retourne', { p_document: doc.id, p_conforme: false, p_motif: motif.trim() || null }, () => 'Document renvoyé pour correction.')}
            disabled={enCours} className="rounded-lg border border-danger-point/30 px-3 py-1.5 text-xs font-semibold text-danger-texte">Refuser le retour</button>
        </div>
      )}

      {!estSignable(doc.statut) && !fini && (
        <label className="block text-xs">Motif (contrôle, correction, annulation, réimpression)
          <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 w-full rounded border border-bordure-forte px-2 py-1" />
        </label>
      )}
      {doc.statut === 'a_corriger' && (
        <button onClick={() => appeler('corriger_document', { p_document: doc.id, p_motif: motif.trim() },
          (d) => `Nouvelle version : ${(d as { reference?: string } | null)?.reference ?? ''}.`, 'Motif de correction obligatoire (5 caractères au moins).')}
          disabled={enCours} className="rounded-lg bg-action-survol px-3 py-1.5 text-xs font-semibold text-action-texte">Corriger : nouvelle version</button>
      )}
      {!fini && (
        <button onClick={() => appeler('annuler_document', { p_document: doc.id, p_motif: motif.trim() }, () => 'Document annulé.',
          "Motif d'annulation obligatoire (5 caractères au moins).")}
          disabled={enCours} className="rounded-lg border border-danger-point/30 px-3 py-1.5 text-xs font-semibold text-danger-texte">Annuler le document</button>
      )}
      {['signe', 'attente_retour', 'retourne', 'controle', 'archive'].includes(doc.statut) && (
        <div className="flex flex-wrap gap-2">
          {(doc.statut === 'signe' || doc.statut === 'controle') && (
            <button onClick={() => appeler('archiver_document', { p_document: doc.id, p_motif: motif.trim() || null }, () => 'Document archivé.')}
              disabled={enCours} className="rounded-lg border border-bordure-forte px-3 py-1.5 text-xs font-semibold">Archiver</button>
          )}
          {doc.statut === 'archive' && (
            <label className="text-xs">Motif de réimpression
              <input value={motif} onChange={(e) => setMotif(e.target.value)} className="mt-1 block rounded border border-bordure-forte px-2 py-1" />
            </label>
          )}
          <button onClick={reimprimer} disabled={enCours} className="rounded-lg border border-bordure-forte px-3 py-1.5 text-xs font-semibold">Réimprimer une copie identifiée</button>
        </div>
      )}
      {doc.statut === 'archive' && <p className="text-xs text-texte-2">Document archivé. Empreinte finale : {doc.hash_final ?? 'sans donnée'}.</p>}
      <PdfDocument documentId={doc.id} statut={doc.statut} auto={pdfAuto} />
    </div>
  );
};
