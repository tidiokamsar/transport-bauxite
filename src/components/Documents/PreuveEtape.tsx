import { useEffect, useRef, useState, type PointerEvent as EvenementPointeur } from 'react';
import { supabase } from '../../lib/supabase';
import { empreinteSha256, formaterTaille, TAILLE_MAX } from '../../lib/piecesJointes';
import { MENTIONS_PREUVE_ETAPE, typeScan, type NaturePreuveEtape } from './documents';
import { TexteErreur } from '../ui/Etats';

// Preuve d'etape (D-255) : signature manuscrite tracee a l'ecran ou scan du
// papier signe pour l'etape ouverte. Depot en trois temps, comme les pieces
// D-083 : le serveur verifie que l'appelant tient l'etape et fixe le chemin
// (preparer_preuve_etape), le fichier va dans le bucket prive `pieces`, le
// serveur confirme taille et type (confirmer_piece_jointe), puis l'etape est
// tenue par signer_etape_avec_piece (ordre, role, delegation, cachet,
// separation des taches : signer_document). Le trace n'est jamais la preuve :
// l'etape est tenue par le compte authentifie.

const BUCKET = 'pieces';
const LARGEUR = 480;
const HAUTEUR = 160;

const deposer = async (documentId: string, nature: NaturePreuveEtape, nom: string, type: string, contenu: ArrayBuffer) => {
  const sha = await empreinteSha256(contenu);
  if (!sha) throw new Error('Empreinte SHA-256 indisponible dans ce navigateur.');
  const prep = await supabase.rpc('preparer_preuve_etape', {
    p_document: documentId, p_nature: nature, p_nom: nom, p_type_mime: type, p_taille: contenu.byteLength, p_sha256: sha,
  });
  if (prep.error) throw new Error(prep.error.message);
  const { id, chemin } = prep.data as { id: string; chemin: string };
  const envoi = await supabase.storage.from(BUCKET).upload(chemin, contenu, { contentType: type, upsert: false });
  if (envoi.error) throw new Error(`Fichier non reçu par le stockage (${envoi.error.message}).`);
  const conf = await supabase.rpc('confirmer_piece_jointe', { p_id: id });
  if (conf.error) throw new Error(`Fichier reçu mais non confirmé : ${conf.error.message}`);
  return id;
};

export const PreuveEtape = ({ documentId, cachet, motif, onFait }: {
  documentId: string;
  /** Cachet choisi dans le panneau d'actions, si l'etape en exige un. */
  cachet: string;
  motif: string;
  onFait: (message: string, statut: string | null) => void;
}) => {
  const [nature, setNature] = useState<NaturePreuveEtape>('signature_ecran');
  const [erreur, setErreur] = useState('');
  const [etape, setEtape] = useState('');
  const [trace, setTrace] = useState(false);
  const [scan, setScan] = useState<File | null>(null);
  const toile = useRef<HTMLCanvasElement>(null);
  const dessin = useRef(false);

  useEffect(() => {
    const c = toile.current?.getContext('2d');
    if (!c) return;
    c.fillStyle = '#ffffff';
    c.fillRect(0, 0, LARGEUR, HAUTEUR);
    c.lineWidth = 2; c.lineCap = 'round'; c.strokeStyle = '#111827';
  }, [nature]);

  const point = (e: EvenementPointeur<HTMLCanvasElement>) => {
    const r = e.currentTarget.getBoundingClientRect();
    return { x: ((e.clientX - r.left) * LARGEUR) / r.width, y: ((e.clientY - r.top) * HAUTEUR) / r.height };
  };
  const debut = (e: EvenementPointeur<HTMLCanvasElement>) => {
    const c = toile.current?.getContext('2d'); if (!c) return;
    e.currentTarget.setPointerCapture(e.pointerId);
    dessin.current = true;
    const p = point(e); c.beginPath(); c.moveTo(p.x, p.y);
  };
  const trait = (e: EvenementPointeur<HTMLCanvasElement>) => {
    if (!dessin.current) return;
    const c = toile.current?.getContext('2d'); if (!c) return;
    const p = point(e); c.lineTo(p.x, p.y); c.stroke(); setTrace(true);
  };
  const fin = () => { dessin.current = false; };
  const effacer = () => {
    const c = toile.current?.getContext('2d'); if (!c) return;
    c.fillStyle = '#ffffff'; c.fillRect(0, 0, LARGEUR, HAUTEUR); setTrace(false);
  };

  const valider = async () => {
    setErreur('');
    try {
      let contenu: ArrayBuffer; let nom: string; let type: string;
      if (nature === 'signature_ecran') {
        if (!trace || !toile.current) { setErreur('Tracer la signature avant de valider.'); return; }
        const blob = await new Promise<Blob | null>((ok) => toile.current?.toBlob(ok, 'image/png'));
        if (!blob) { setErreur('Image de la signature indisponible.'); return; }
        contenu = await blob.arrayBuffer(); nom = 'signature.png'; type = 'image/png';
      } else {
        if (!scan) { setErreur('Choisir le scan du papier signé.'); return; }
        const t = typeScan(scan.name);
        if (!t) { setErreur('Scan : PDF, JPEG, PNG ou WebP seulement.'); return; }
        if (scan.size <= 0 || scan.size > TAILLE_MAX) { setErreur(`Taille hors limite (${formaterTaille(TAILLE_MAX)} au plus).`); return; }
        contenu = await scan.arrayBuffer(); nom = scan.name; type = t;
      }
      setEtape('Dépôt de la pièce…');
      const piece = await deposer(documentId, nature, nom, type, contenu);
      setEtape('Enregistrement de l’étape…');
      const { data, error } = await supabase.rpc('signer_etape_avec_piece', {
        p_document: documentId, p_piece: piece, p_cachet: cachet || null, p_motif: motif.trim() || null,
      });
      if (error) {
        setErreur(`${error.message}. La pièce reste jointe au document sans tenir l'étape.`);
        return;
      }
      effacer(); setScan(null);
      onFait(nature === 'signature_ecran' ? 'Étape tenue ; signature manuscrite numérisée jointe.' : 'Étape close avec le scan du papier signé.',
        (data as { statut?: string } | null)?.statut ?? null);
    } catch (e) {
      setErreur(e instanceof Error ? e.message : 'Dépôt impossible');
    } finally {
      setEtape('');
    }
  };

  return (
    <div className="space-y-2 rounded-lg border border-bordure p-3" aria-label="Preuve de l'étape">
      <p className="font-semibold">Signature à l’écran ou scan de l’étape</p>
      <div role="radiogroup" aria-label="Nature de la preuve" className="flex flex-wrap gap-3 text-xs">
        <label className="flex items-center gap-1"><input type="radio" checked={nature === 'signature_ecran'} onChange={() => setNature('signature_ecran')} /> Signer à l’écran</label>
        <label className="flex items-center gap-1"><input type="radio" checked={nature === 'scan_papier'} onChange={() => setNature('scan_papier')} /> Scan du papier signé</label>
      </div>
      <p className="rounded bg-attention-doux p-2 text-xs text-attention-texte">{MENTIONS_PREUVE_ETAPE[nature]}</p>
      {nature === 'signature_ecran' ? (
        <div className="space-y-1">
          <canvas ref={toile} width={LARGEUR} height={HAUTEUR} aria-label="Zone de signature"
            onPointerDown={debut} onPointerMove={trait} onPointerUp={fin} onPointerLeave={fin}
            className="w-full max-w-md touch-none rounded border border-bordure-forte bg-white" />
          <button type="button" onClick={effacer} className="rounded border border-bordure-forte px-2 py-1 text-xs">Effacer</button>
        </div>
      ) : (
        <input type="file" accept=".pdf,.jpg,.jpeg,.png,.webp" aria-label="Scan du papier signé"
          onChange={(e) => setScan(e.target.files?.[0] ?? null)} className="block text-xs" />
      )}
      {erreur && <p role="alert" className="rounded bg-danger-doux p-2 text-xs text-danger-texte"><TexteErreur>{erreur}</TexteErreur></p>}
      {etape && <p role="status" className="text-xs text-texte-3">{etape}</p>}
      <button type="button" onClick={valider} disabled={!!etape} className="rounded-lg bg-green-700 px-3 py-1.5 text-xs font-semibold text-white disabled:opacity-50">
        {nature === 'signature_ecran' ? 'Valider la signature de l’étape' : 'Clore l’étape avec le scan'}
      </button>
    </div>
  );
};
