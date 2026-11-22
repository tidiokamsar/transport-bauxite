// PDF des documents, produit cote serveur et archive (D-177).
//
// Appel : POST { document_id } avec le jeton de l'utilisateur.
//  - Original : si le PDF de cette version est deja archive, il est rendu
//    tel quel (jamais regenere). Sinon, quand le circuit est complet, le PDF
//    est compose depuis les donnees FIGEES en base (document_pdf_contenu),
//    son SHA-256 est enregistre (document_pdf_enregistrer), le fichier est
//    depose dans le bucket prive `pieces` avec la cle de service, puis la
//    piece et l'archive sont confirmees (document_pdf_confirmer). Reponse :
//    JSON de la piece (chemin, empreinte) ; le navigateur telecharge le
//    fichier avec son propre jeton (politique de lecture de storage).
//  - Copie : POST { document_id, copie: n } pour une copie deja tracee par
//    reimprimer_document : PDF « COPIE n° x » rendu directement, non archive.
//
// Tous les droits sont verifies par les fonctions SQL avec le jeton de
// l'appelant ; la cle de service ne sert qu'au depot du fichier et ne
// quitte pas le serveur. Le navigateur n'envoie aucune donnee du document.
import { createClient } from 'npm:@supabase/supabase-js@2';
import { composerPdf, type ContenuPdf } from './composer.ts';

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const TAILLE_MAX = 10485760; // pieces_taille_max() (D-083)

const json = (statut: number, corps: Record<string, unknown>) =>
  new Response(JSON.stringify(corps), { status: statut, headers: { 'Content-Type': 'application/json' } });

// Code d'erreur Postgres -> statut HTTP ; le message du serveur est conserve.
const statutErreur = (code: string | undefined) =>
  code === 'P0002' ? 404 : code === '42501' ? 403 : code === '22023' || code === '23505' ? 409 : 500;

const hex = (octets: ArrayBuffer) => [...new Uint8Array(octets)].map((b) => b.toString(16).padStart(2, '0')).join('');

interface Contenu extends ContenuPdf {
  eligible: boolean;
  copies: { copie: number; le: string }[];
  pdf: Record<string, unknown> | null;
  lecteur: string | null;
}

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') return json(405, { erreur: 'Méthode non autorisée' });
  const autorisation = req.headers.get('Authorization') ?? '';
  if (!autorisation.startsWith('Bearer ')) return json(401, { erreur: 'Connexion requise' });

  let corps: Record<string, unknown>;
  try {
    corps = await req.json();
  } catch {
    return json(400, { erreur: 'Requête invalide' });
  }
  const documentId = typeof corps.document_id === 'string' ? corps.document_id : '';
  if (!UUID.test(documentId)) return json(400, { erreur: 'Identifiant de document invalide' });
  const copie = corps.copie === undefined || corps.copie === null ? null : Number(corps.copie);
  if (copie !== null && (!Number.isInteger(copie) || copie < 1)) return json(400, { erreur: 'Numéro de copie invalide' });

  const url = Deno.env.get('SUPABASE_URL')!;
  const appelant = createClient(url, Deno.env.get('SUPABASE_ANON_KEY')!, {
    global: { headers: { Authorization: autorisation } },
    auth: { persistSession: false },
  });

  // 1. Droit de lecture et contenu fige (fonction SQL, jeton de l'appelant).
  const lu = await appelant.rpc('document_pdf_contenu', { p_document: documentId });
  if (lu.error) return json(statutErreur(lu.error.code), { erreur: lu.error.message });
  const contenu = lu.data as Contenu | null;
  if (!contenu) return json(404, { erreur: 'Document introuvable' });

  // 2. Copie identifiee : seulement une copie tracee par reimprimer_document.
  if (copie !== null) {
    if (!contenu.copies.some((x) => x.copie === copie)) {
      return json(409, { erreur: `Copie n° ${copie} non tracée : réimprimer le document (motif obligatoire) d'abord` });
    }
    const octets = await composerPdf(contenu, { type: 'copie', numero: copie }, { le: new Date(), par: contenu.lecteur });
    const nom = `${(contenu.reference ?? 'document').replace(/[^A-Za-z0-9._-]/g, '_')}-copie-${copie}.pdf`;
    return new Response(octets, {
      status: 200,
      headers: {
        // octet-stream : functions-js rend alors un Blob au navigateur.
        'Content-Type': 'application/octet-stream',
        'Content-Disposition': `attachment; filename="${nom}"`,
      },
    });
  }

  // 3. Original deja archive : rendu tel quel, jamais regenere.
  if (contenu.pdf) return json(200, { ...contenu.pdf, existant: true });
  if (!contenu.eligible) {
    return json(409, { erreur: `PDF produit seulement quand le circuit est complet (état actuel : ${contenu.statut})` });
  }

  // 4. Composition depuis le contenu fige et empreinte.
  const octets = await composerPdf(contenu, { type: 'original' }, { le: new Date(), par: contenu.lecteur });
  if (octets.byteLength > TAILLE_MAX) return json(413, { erreur: 'PDF supérieur à 10 Mio : non archivé' });
  const sha256 = hex(await crypto.subtle.digest('SHA-256', octets));

  // 5. Piece en attente (ou archive existante si un autre appel l'a produite).
  const enr = await appelant.rpc('document_pdf_enregistrer', {
    p_document: documentId, p_sha256: sha256, p_taille: octets.byteLength,
  });
  if (enr.error) return json(statutErreur(enr.error.code), { erreur: enr.error.message });
  const piece = enr.data as { existant: boolean; piece_id: string; chemin: string } & Record<string, unknown>;
  if (piece.existant) return json(200, piece);

  // 6. Depot du fichier par le serveur (proprietaire NULL), sans ecrasement.
  const service = createClient(url, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, { auth: { persistSession: false } });
  const depot = await service.storage.from('pieces').upload(piece.chemin, octets, {
    contentType: 'application/pdf', upsert: false,
  });
  if (depot.error) {
    // La piece reste « en_attente » ; elle est annulee (tracee) au prochain essai.
    return json(502, { erreur: `Dépôt du PDF refusé par le stockage : ${depot.error.message}` });
  }

  // 7. Verification du fichier, archive et journal (jeton de l'appelant).
  const conf = await appelant.rpc('document_pdf_confirmer', { p_piece: piece.piece_id });
  if (conf.error) return json(statutErreur(conf.error.code), { erreur: conf.error.message });
  return json(201, conf.data as Record<string, unknown>);
});
