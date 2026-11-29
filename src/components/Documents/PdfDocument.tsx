import { useCallback, useEffect, useRef, useState } from 'react';
import { FileDown } from 'lucide-react';
import { supabase } from '../../lib/supabase';
import { TexteErreur } from '../ui/Etats';

// PDF du document produit COTE SERVEUR (D-177) : la fonction Edge
// document-pdf compose le PDF depuis les donnees figees en base, le depose
// dans le bucket prive `pieces` et consigne son empreinte (documents_pdf).
// L'ecran n'envoie que l'identifiant du document ; il telecharge ensuite le
// fichier archive avec le jeton du lecteur. Un PDF archive n'est jamais
// remplace ; une correction cree une nouvelle version et son propre PDF.

const ELIGIBLES = ['signe', 'attente_retour', 'retourne', 'controle', 'archive'];

interface ArchivePdf {
  sha256: string; taille: number; produit_le: string; version_document: number;
  piece: { chemin: string; nom: string } | null;
}

const enregistrer = (blob: Blob, nom: string) => {
  const url = URL.createObjectURL(blob);
  const lien = document.createElement('a');
  lien.href = url;
  lien.download = nom;
  document.body.appendChild(lien);
  lien.click();
  lien.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60_000);
};

// Message d'erreur de la fonction Edge (corps JSON { erreur }).
const messageErreur = async (error: unknown) => {
  const contexte = (error as { context?: Response } | null)?.context;
  if (contexte && typeof contexte.json === 'function') {
    try {
      const corps = await contexte.json() as { erreur?: string };
      if (corps?.erreur) return corps.erreur;
    } catch { /* corps non JSON */ }
  }
  return error instanceof Error ? error.message : 'Production du PDF impossible';
};

export const PdfDocument = ({ documentId, statut, auto = false }: {
  documentId: string;
  statut: string;
  /** Produire le PDF des que le circuit est complet (apres la derniere signature). */
  auto?: boolean;
}) => {
  const [archive, setArchive] = useState<ArchivePdf | null>(null);
  const [copies, setCopies] = useState<number[]>([]);
  const [charge, setCharge] = useState(false);
  const [enCours, setEnCours] = useState(false);
  const [erreur, setErreur] = useState('');
  const tente = useRef(false);
  const eligible = ELIGIBLES.includes(statut);

  const charger = useCallback(async () => {
    const [a, c] = await Promise.all([
      supabase.from('documents_pdf').select('sha256, taille, produit_le, version_document, piece:pieces_jointes(chemin, nom)')
        .eq('document_id', documentId).maybeSingle(),
      supabase.from('documents_impressions').select('copie_no').eq('document_id', documentId).eq('action', 'reimpression')
        .not('copie_no', 'is', null).order('copie_no'),
    ]);
    if (a.error) setErreur(`Lecture du PDF archivé impossible : ${a.error.message}`);
    setArchive((a.data ?? null) as ArchivePdf | null);
    setCopies(c.error ? [] : ((c.data ?? []) as { copie_no: number }[]).map((x) => x.copie_no));
    setCharge(true);
  }, [documentId]);
  useEffect(() => { charger(); }, [charger, statut]);

  const produire = useCallback(async () => {
    setEnCours(true); setErreur('');
    const { error } = await supabase.functions.invoke('document-pdf', { body: { document_id: documentId } });
    setEnCours(false);
    if (error) { setErreur(await messageErreur(error)); return; }
    await charger();
  }, [documentId, charger]);

  // Declenchement automatique apres la derniere signature : une seule tentative.
  useEffect(() => {
    if (auto && eligible && charge && !archive && !tente.current) { tente.current = true; produire(); }
  }, [auto, eligible, charge, archive, produire]);

  const telecharger = async () => {
    if (!archive?.piece) return;
    setErreur('');
    const { data, error } = await supabase.storage.from('pieces').download(archive.piece.chemin);
    if (error || !data) { setErreur(`Lecture du fichier impossible : ${error?.message ?? 'fichier absent'}`); return; }
    await supabase.rpc('journaliser_document', { p_document: documentId, p_action: 'telechargement' });
    enregistrer(new Blob([data], { type: 'application/pdf' }), archive.piece.nom);
  };

  const telechargerCopie = async (copie: number) => {
    setEnCours(true); setErreur('');
    const { data, error } = await supabase.functions.invoke('document-pdf', { body: { document_id: documentId, copie } });
    setEnCours(false);
    if (error || !(data instanceof Blob)) { setErreur(error ? await messageErreur(error) : 'Réponse inattendue du serveur'); return; }
    enregistrer(new Blob([data], { type: 'application/pdf' }), `${archive?.piece?.nom.replace(/\.pdf$/, '') ?? 'document'}-copie-${copie}.pdf`);
  };

  if (!eligible && copies.length === 0) return null;

  return (
    <div className="space-y-2 rounded-lg border border-stone-200 bg-white p-3 text-sm">
      <p className="font-semibold">PDF du document (produit par le serveur)</p>
      {erreur && <p role="alert" className="rounded-lg bg-red-50 p-2 text-xs text-red-700"><TexteErreur>{erreur}</TexteErreur></p>}
      {!charge ? <p className="text-xs text-stone-500">Chargement…</p> : archive ? (
        <div className="flex flex-wrap items-center gap-2">
          <button onClick={telecharger} className="flex items-center gap-1 rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white">
            <FileDown className="h-4 w-4" /> Télécharger le PDF (original)
          </button>
          <span className="text-xs text-stone-600">
            Version {archive.version_document} · produit le {new Date(archive.produit_le).toLocaleString('fr-FR')} · SHA-256 {archive.sha256.slice(0, 16)}…
          </span>
        </div>
      ) : eligible ? (
        <button onClick={produire} disabled={enCours} className="flex items-center gap-1 rounded-lg bg-orange-800 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-60">
          <FileDown className="h-4 w-4" /> {enCours ? 'Production du PDF…' : 'Produire le PDF'}
        </button>
      ) : null}
      {copies.length > 0 && (
        <div className="flex flex-wrap items-center gap-2 text-xs">
          <span className="text-stone-600">Copies tracées :</span>
          {copies.map((n) => (
            <button key={n} onClick={() => telechargerCopie(n)} disabled={enCours} className="rounded border border-stone-300 px-2 py-1 font-semibold">
              PDF copie n° {n}
            </button>
          ))}
        </div>
      )}
    </div>
  );
};
