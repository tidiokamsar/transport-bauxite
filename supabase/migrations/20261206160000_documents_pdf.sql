/*
  # PDF des documents produits cote serveur et archives (D-177, lot 30)

  Quand le circuit d'un document est complet (signe, attente_retour,
  retourne, controle, archive), la fonction Edge `document-pdf` compose un
  PDF a partir des donnees FIGEES en base (`documents.donnees`, figees a la
  generation avec `hash_contenu`, D-137) et des traces du circuit
  (`documents_etapes`, `documents_signatures`, cachets apposes). Le
  navigateur n'envoie que l'identifiant du document.

  Deroulement (toutes les fonctions sont appelees avec le JETON de
  l'utilisateur ; la cle de service ne sert qu'au depot du fichier) :
  1. `document_pdf_contenu(document)` : droit de lecture du document
     (document_permis), contenu fige, circuit, signataires (nom, role, date),
     cachets, copies, PDF deja archive.
  2. La fonction compose le PDF et calcule son SHA-256.
  3. `document_pdf_enregistrer(document, sha256, taille)` : sous verrou du
     document ; si le PDF de cette version existe, le rend tel quel
     (idempotent) ; sinon cree la piece jointe `en_attente` (objet
     `document`, bucket prive `pieces`, chemin
     `document/<id>/original-<piece>.pdf`).
  4. Depot du fichier par la cle de service (proprietaire de l'objet NULL).
  5. `document_pdf_confirmer(piece)` : refuse un fichier depose par un
     compte (seul le serveur produit l'original), verifie taille et type
     dans storage.objects (piece_confirmer_depot), consigne l'archive
     (`documents_pdf` : document, version, piece, sha256, produit par, le)
     et le journal du document.

  Immuabilite : une ligne de `documents_pdf` ne se modifie ni ne se
  supprime ; la piece jointe d'un PDF archive ne s'annule pas. Une
  correction (`corriger_document`) cree une nouvelle version, donc un
  nouveau document et son propre PDF. Le PDF archive porte la mention
  « ORIGINAL » ; une copie (reimprimer_document, COPIE n° x) est rendue a
  la demande par la fonction Edge, sans etre archivee (sa trace est dans
  documents_impressions).

  `rattacher_document_signe` est reprise depuis sa derniere definition
  (20261130090000_documents_reprise) avec un seul ajout : le PDF produit
  par le serveur n'est pas le retour du papier signe.

  Additive et idempotente : IF NOT EXISTS, CREATE OR REPLACE, DROP ... IF
  EXISTS. Aucune table metier ecrite.
*/

-- =====================================================================
-- 1. Archive des PDF
-- =====================================================================

CREATE TABLE IF NOT EXISTS public.documents_pdf (
  document_id uuid PRIMARY KEY REFERENCES public.documents(id),
  reference text NOT NULL,
  version_document integer NOT NULL,
  piece_id uuid NOT NULL UNIQUE REFERENCES public.pieces_jointes(id),
  sha256 text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
  taille bigint NOT NULL CHECK (taille > 0),
  mention text NOT NULL DEFAULT 'ORIGINAL' CHECK (mention = 'ORIGINAL'),
  statut_document text NOT NULL,
  hash_contenu text,
  hash_final text,
  produit_par uuid NOT NULL REFERENCES public.profiles(id),
  produit_le timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE public.documents_pdf IS
  'D-177 : PDF original d''une version de document, produit par la fonction Edge document-pdf depuis les donnees figees ; immuable.';

DROP TRIGGER IF EXISTS documents_pdf_immuable ON public.documents_pdf;
CREATE TRIGGER documents_pdf_immuable BEFORE UPDATE OR DELETE ON public.documents_pdf
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();
DROP TRIGGER IF EXISTS documents_pdf_vidage ON public.documents_pdf;
CREATE TRIGGER documents_pdf_vidage BEFORE TRUNCATE ON public.documents_pdf
  FOR EACH STATEMENT EXECUTE FUNCTION public.documents_trace_immuable();

ALTER TABLE public.documents_pdf ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_pdf FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.documents_pdf TO authenticated;
GRANT ALL ON public.documents_pdf TO service_role;

DROP POLICY IF EXISTS documents_pdf_lecture ON public.documents_pdf;
CREATE POLICY documents_pdf_lecture ON public.documents_pdf FOR SELECT TO authenticated
  USING (public.document_permis(document_id));

-- La piece jointe d'un PDF archive ne s'annule pas (le fichier et son
-- empreinte restent la preuve de l'original).
CREATE OR REPLACE FUNCTION public.garde_pieces_pdf()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM public.documents_pdf p WHERE p.piece_id = OLD.id) THEN
    RAISE EXCEPTION 'PDF original archive : sa piece jointe ne s''annule pas (corriger_document pour une nouvelle version)'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.garde_pieces_pdf() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS garde_pieces_pdf ON public.pieces_jointes;
CREATE TRIGGER garde_pieces_pdf BEFORE UPDATE ON public.pieces_jointes
  FOR EACH ROW WHEN (OLD.annule_le IS NULL AND NEW.annule_le IS NOT NULL)
  EXECUTE FUNCTION public.garde_pieces_pdf();

-- =====================================================================
-- 2. Regles internes
-- =====================================================================

-- Circuit complet : derniere etape signee (avec ou sans retour du papier),
-- retour recu ou controle, ou document archive.
CREATE OR REPLACE FUNCTION public.document_pdf_eligible(p_statut text)
RETURNS boolean LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT coalesce(p_statut IN ('signe', 'attente_retour', 'retourne', 'controle', 'archive'), false);
$$;
REVOKE EXECUTE ON FUNCTION public.document_pdf_eligible(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_pdf_eligible(text) TO authenticated, service_role;

-- PDF archive d'un document (interne).
CREATE OR REPLACE FUNCTION public.document_pdf_archive(p_document uuid)
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT jsonb_build_object('piece_id', p.piece_id, 'chemin', pj.chemin, 'nom', pj.nom, 'bucket', 'pieces',
           'sha256', p.sha256, 'taille', p.taille, 'mention', p.mention, 'version', p.version_document,
           'reference', p.reference, 'produit_le', p.produit_le,
           'produit_par', (SELECT pr.full_name FROM public.profiles pr WHERE pr.id = p.produit_par))
    FROM public.documents_pdf p
    JOIN public.pieces_jointes pj ON pj.id = p.piece_id
   WHERE p.document_id = p_document;
$$;
REVOKE EXECUTE ON FUNCTION public.document_pdf_archive(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_pdf_archive(uuid) TO service_role;

-- =====================================================================
-- 3. Contenu fige du PDF (lecture)
-- =====================================================================

-- SECURITY DEFINER : les noms des signataires et le libelle des cachets
-- apposes sont lus pour le PDF meme si la RLS de profiles ou de
-- documents_cachets ne les montre pas au lecteur ; le droit de lecture du
-- document est verifie d'abord (meme message pour inconnu et hors
-- perimetre). Aucune donnee n'est recalculee : `donnees` est la copie figee
-- a la generation, controlable par `hash_contenu`.
CREATE OR REPLACE FUNCTION public.document_pdf_contenu(p_document uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; m public.documents_modeles; r jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND OR NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = d.modele_code AND version = d.modele_version;

  SELECT jsonb_build_object(
    'id', d.id, 'reference', d.document_number,
    'reference_base', coalesce(d.reference_base, d.document_number), 'version', d.version_document,
    'statut', d.statut, 'famille', d.famille, 'module', d.module, 'orientation', d.orientation,
    'genere_le', d.genere_le, 'archive_le', d.archive_le,
    'site', (SELECT s.name FROM public.sites s WHERE s.id = d.site_id),
    'periode', CASE WHEN d.periode_du IS NULL THEN NULL
                    ELSE jsonb_build_object('debut', d.periode_du, 'fin', d.periode_au) END,
    'hash_contenu', d.hash_contenu, 'hash_final', d.hash_final,
    'eligible', public.document_pdf_eligible(d.statut),
    'modele', jsonb_build_object('code', d.modele_code, 'version', d.modele_version, 'nom', m.nom,
      'objectif', m.objectif, 'sections', m.sections, 'type_fiche', m.type_fiche),
    'donnees', d.donnees,
    'circuit', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', e.ordre, 'groupe', e.groupe, 'libelle', e.libelle, 'role', e.role_requis,
        'type', e.type_etape, 'cachet', e.cachet, 'cachet_organisation', e.cachet_organisation,
        'cachet_service', e.cachet_service, 'obligatoire', e.obligatoire)
      ORDER BY e.groupe, e.ordre) FROM public.documents_etapes e WHERE e.document_id = d.id), '[]'::jsonb),
    'signatures', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', s.ordre, 'action', s.action, 'type_preuve', s.type_preuve,
        'signataire', pr.full_name, 'role', s.fonction, 'motif', s.motif,
        'par_delegation', s.delegation_id IS NOT NULL,
        'pour_le_compte_de', (SELECT t.full_name FROM public.profiles t WHERE t.id = s.pour_le_compte_de),
        'le', s.le) ORDER BY s.le, s.id)
      FROM public.documents_signatures s LEFT JOIN public.profiles pr ON pr.id = s.signataire
      WHERE s.document_id = d.id), '[]'::jsonb),
    'cachets', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', u.ordre, 'libelle', c.libelle, 'organisation', c.organisation, 'service', c.service,
        'type_cachet', coalesce(u.type_cachet, c.type_cachet), 'le', u.le) ORDER BY u.ordre NULLS LAST, u.le)
      FROM public.documents_cachets_utilisation u JOIN public.documents_cachets c ON c.id = u.cachet_id
      WHERE u.document_id = d.id), '[]'::jsonb),
    'copies', coalesce((SELECT jsonb_agg(jsonb_build_object('copie', i.copie_no, 'le', i.le) ORDER BY i.copie_no)
      FROM public.documents_impressions i
      WHERE i.document_id = d.id AND i.action = 'reimpression' AND i.copie_no IS NOT NULL), '[]'::jsonb),
    'pdf', public.document_pdf_archive(d.id),
    'lecteur', (SELECT pr.full_name FROM public.profiles pr WHERE pr.id = auth.uid())
  ) INTO r;
  RETURN r;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_pdf_contenu(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_pdf_contenu(uuid) TO authenticated;

-- =====================================================================
-- 4. Enregistrement de la piece, puis confirmation et archive
-- =====================================================================

CREATE OR REPLACE FUNCTION public.document_pdf_enregistrer(p_document uuid, p_sha256 text, p_taille bigint)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  v_sha text := lower(btrim(coalesce(p_sha256, '')));
  v_id uuid := gen_random_uuid();
  v_chemin text;
  v_nom text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND OR NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002';
  END IF;
  -- Idempotence : le PDF d'une version n'est jamais remplace.
  IF EXISTS (SELECT 1 FROM public.documents_pdf p WHERE p.document_id = d.id) THEN
    RETURN public.document_pdf_archive(d.id) || jsonb_build_object('existant', true);
  END IF;
  IF NOT public.document_pdf_eligible(d.statut) THEN
    RAISE EXCEPTION 'PDF produit seulement quand le circuit est complet (etat actuel : %)', d.statut USING ERRCODE = '22023';
  END IF;
  IF v_sha !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Empreinte SHA-256 invalide' USING ERRCODE = '22023';
  END IF;
  IF p_taille IS NULL OR p_taille <= 0 OR p_taille > public.pieces_taille_max() THEN
    RAISE EXCEPTION 'Taille du PDF hors limite (1 octet a % octets)', public.pieces_taille_max() USING ERRCODE = '22023';
  END IF;

  -- Depot precedent interrompu (fichier non confirme) : annule et trace,
  -- jamais supprime.
  UPDATE public.pieces_jointes
     SET annule_par = auth.uid(), annule_le = now(),
         motif_annulation = 'Production du PDF reprise (D-177) : depot precedent non confirme'
   WHERE objet_type = 'document' AND objet_id = d.id AND statut = 'en_attente' AND annule_le IS NULL
     AND chemin LIKE 'document/' || d.id::text || '/original-%';

  IF EXISTS (SELECT 1 FROM public.pieces_jointes pj
              WHERE pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.sha256 = v_sha AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Un fichier identique est deja joint a ce document' USING ERRCODE = '23505';
  END IF;

  v_chemin := 'document/' || d.id::text || '/original-' || v_id::text || '.pdf';
  v_nom := left(regexp_replace(coalesce(d.document_number, 'document'), '[^A-Za-z0-9._-]', '_', 'g'), 190) || '.pdf';
  INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, sha256, depose_par)
  VALUES (v_id, 'document', d.id, d.module, d.site_id, v_chemin, v_nom, 'application/pdf',
          p_taille, v_sha, auth.uid());

  RETURN jsonb_build_object('existant', false, 'piece_id', v_id, 'chemin', v_chemin, 'nom', v_nom, 'bucket', 'pieces');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_pdf_enregistrer(uuid, text, bigint) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_pdf_enregistrer(uuid, text, bigint) TO authenticated;

CREATE OR REPLACE FUNCTION public.document_pdf_confirmer(p_piece uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  pj public.pieces_jointes;
  d public.documents;
  v_objet jsonb;
  v_proprietaire text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO pj FROM public.pieces_jointes
   WHERE id = p_piece AND depose_par = auth.uid() AND objet_type = 'document'
     AND chemin LIKE 'document/%/original-%';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Piece jointe introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = pj.objet_id FOR UPDATE;
  IF NOT FOUND OR NOT public.document_permis(d.id) THEN
    RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM public.documents_pdf p WHERE p.document_id = d.id) THEN
    RETURN public.document_pdf_archive(d.id) || jsonb_build_object('existant', true);
  END IF;
  IF NOT public.document_pdf_eligible(d.statut) THEN
    RAISE EXCEPTION 'PDF produit seulement quand le circuit est complet (etat actuel : %)', d.statut USING ERRCODE = '22023';
  END IF;

  -- Seul le serveur (cle de service, proprietaire NULL) depose l'original :
  -- un fichier depose avec le jeton d'un compte est refuse.
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'SELECT to_jsonb(o) FROM storage.objects o WHERE o.bucket_id = $1 AND o.name = $2'
      INTO v_objet USING 'pieces', pj.chemin;
    v_proprietaire := coalesce(nullif(v_objet ->> 'owner_id', ''), nullif(v_objet ->> 'owner', ''));
    IF v_proprietaire IS NOT NULL THEN
      RAISE EXCEPTION 'Fichier depose par un compte : seul le serveur produit le PDF original' USING ERRCODE = '42501';
    END IF;
  END IF;
  -- Existence, taille et type du fichier stocke ; passage a « deposee ».
  PERFORM public.piece_confirmer_depot(pj.id);

  INSERT INTO public.documents_pdf (document_id, reference, version_document, piece_id, sha256, taille,
    statut_document, hash_contenu, hash_final, produit_par)
  VALUES (d.id, d.document_number, d.version_document, pj.id, pj.sha256, pj.taille,
    d.statut, d.hash_contenu, d.hash_final, auth.uid());
  INSERT INTO public.documents_journal (document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'pdf_produit', jsonb_build_object('statut', d.statut),
    jsonb_build_object('piece', pj.id, 'sha256', pj.sha256, 'taille', pj.taille, 'version', d.version_document,
      'reference', d.document_number, 'hash_final', d.hash_final),
    NULL, auth.uid());

  RETURN public.document_pdf_archive(d.id) || jsonb_build_object('existant', false);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_pdf_confirmer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_pdf_confirmer(uuid) TO authenticated;

-- =====================================================================
-- 5. Retour du papier signe : le PDF du serveur n'en est pas un
-- =====================================================================
-- Reprise de 20261130090000_documents_reprise ; seul ajout : refus d'une
-- piece archivee dans documents_pdf.
CREATE OR REPLACE FUNCTION public.rattacher_document_signe(p_document uuid, p_piece uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; pj public.pieces_jointes;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_ecriture_permise(d.module, d.site_id) THEN
    RAISE EXCEPTION 'Droit d''ecriture du module et perimetre de site requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut NOT IN ('attente_retour', 'signe') THEN
    RAISE EXCEPTION 'Le retour ne se rattache qu''a un document signe ou en attente de retour (etat actuel : %)', d.statut
      USING ERRCODE = '22023';
  END IF;
  SELECT * INTO pj FROM public.pieces_jointes
   WHERE id = p_piece AND objet_type = 'document' AND objet_id = d.id AND annule_le IS NULL;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Piece jointe au document requise' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.documents_pdf p WHERE p.piece_id = pj.id)
     OR pj.chemin LIKE 'document/%/original-%' THEN
    RAISE EXCEPTION 'Le PDF produit par SIGTB n''est pas le retour du papier signe : deposer le scan du papier signe et cachete'
      USING ERRCODE = '22023';
  END IF;
  IF pj.statut <> 'deposee' THEN
    RAISE EXCEPTION 'Fichier non confirme par le stockage : deposer puis confirmer la piece' USING ERRCODE = '22023';
  END IF;
  IF pj.sha256 IS NULL THEN
    RAISE EXCEPTION 'Empreinte SHA-256 de la piece requise' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents
     SET statut = 'retourne', retour_piece = pj.id, retour_sha256 = pj.sha256,
         retour_par = auth.uid(), retour_le = now(), maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'retour_recu', jsonb_build_object('statut', d.statut),
    jsonb_build_object('statut', 'retourne', 'piece', pj.id, 'sha256', pj.sha256, 'hash_final', d.hash_final),
    p_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) TO authenticated;
