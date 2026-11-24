/*
  # Documents : signature manuscrite a l'ecran, scan d'etape, fonctions
  # autorisees des cachets, recherche documentaire (D-255)

  Additive et idempotente. Part du moteur existant (D-131 a D-137, D-141,
  D-177, D-225) sans le reecrire : `signer_document` reste la seule porte
  d'une etape ; les fonctions ci-dessous la preparent et l'appellent.

  1. `documents_preuves_etapes` : trace immuable qui lie une piece privee
     (D-083) a l'etape qu'elle accompagne, avec l'empreinte du fichier,
     l'empreinte du contenu du document signe et celle de la signature.
  2. Signature manuscrite capturee a l'ecran (`signature_ecran`) : l'etape est
     tenue par le compte authentifie (visa interne ou signature electronique
     interne, comme aujourd'hui) ; le trace PNG n'en est que la representation
     visuelle, avec la mention « signature manuscrite numerisee, sans valeur de
     signature electronique qualifiee ». Aucune signature qualifiee : extension
     a declencheur (cadre juridique a fournir par le proprietaire).
  3. Scan d'un papier signe pour UNE etape (`scan_papier`) : l'etape est close
     par le titulaire du role (ou son delegataire) avec la preuve
     `signature_manuscrite_papier` et la piece ; le retour du document complet
     (`rattacher_document_signe`) reste inchange.
  4. Cachets : fonctions (roles) autorisees a apposer, en plus du responsable
     habilite ; vide = regle existante (responsable ou delegataire).
  5. `rechercher_documents` : SECURITY INVOKER, donc bornee par la RLS des
     documents (module, site, et restrictive D-225 `perimetre_site_finance`).

  Aucune ecriture dans une table metier ; une signature ne declenche aucune
  operation metier (D-137).
*/

-- =====================================================================
-- 1. Trace des preuves d'etape
-- =====================================================================

CREATE TABLE IF NOT EXISTS public.documents_preuves_etapes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid NOT NULL REFERENCES public.documents(id),
  ordre integer NOT NULL,
  signature_id uuid NOT NULL REFERENCES public.documents_signatures(id),
  piece_id uuid NOT NULL REFERENCES public.pieces_jointes(id),
  nature text NOT NULL CHECK (nature IN ('signature_ecran', 'scan_papier')),
  type_preuve text NOT NULL,
  sha256_piece text NOT NULL CHECK (sha256_piece ~ '^[0-9a-f]{64}$'),
  hash_contenu_document text,
  hash_signature text,
  mention text NOT NULL,
  signataire uuid NOT NULL REFERENCES public.profiles(id),
  pour_le_compte_de uuid REFERENCES public.profiles(id),
  delegation_id uuid REFERENCES public.documents_delegations(id),
  le timestamptz NOT NULL DEFAULT now(),
  UNIQUE (piece_id),
  UNIQUE (signature_id)
);
CREATE INDEX IF NOT EXISTS documents_preuves_etapes_doc_idx
  ON public.documents_preuves_etapes(document_id, ordre);

DROP TRIGGER IF EXISTS documents_preuves_etapes_immuable ON public.documents_preuves_etapes;
CREATE TRIGGER documents_preuves_etapes_immuable BEFORE UPDATE OR DELETE ON public.documents_preuves_etapes
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();

ALTER TABLE public.documents_preuves_etapes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_preuves_etapes FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.documents_preuves_etapes TO authenticated;
GRANT ALL ON public.documents_preuves_etapes TO service_role;

-- Lisible si le document l'est : la sous-requete passe par la RLS de
-- `documents`, restrictive D-225 comprise.
DROP POLICY IF EXISTS documents_preuves_etapes_lecture ON public.documents_preuves_etapes;
CREATE POLICY documents_preuves_etapes_lecture ON public.documents_preuves_etapes FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id));

-- =====================================================================
-- 2. Etape ouverte que l'appelant peut tenir (meme regle que signer_document)
-- =====================================================================

CREATE OR REPLACE FUNCTION public.document_etape_pour_moi(p_document uuid)
RETURNS public.documents_etapes
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  e public.documents_etapes;
  v_groupe integer;
  v_ok boolean;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RETURN NULL; END IF;
  SELECT min(x.groupe) INTO v_groupe FROM public.documents_etapes x
   WHERE x.document_id = d.id AND x.obligatoire
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe');
  IF v_groupe IS NULL THEN RETURN NULL; END IF;
  FOR e IN
    SELECT x.* FROM public.documents_etapes x
     WHERE x.document_id = d.id AND x.groupe <= v_groupe
       AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                        WHERE s.document_id = d.id AND s.ordre = x.ordre AND s.action = 'signe')
     ORDER BY x.groupe, x.ordre
  LOOP
    SELECT a.permis INTO v_ok FROM public.document_acteur(e.role_requis, e.module_requis, d.site_id) a;
    IF v_ok THEN RETURN e; END IF;
  END LOOP;
  RETURN NULL;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_etape_pour_moi(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_etape_pour_moi(uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.document_mention_preuve(p_nature text)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT CASE p_nature
    WHEN 'signature_ecran' THEN 'Signature manuscrite numerisee, sans valeur de signature electronique qualifiee. L''etape est tenue par le compte authentifie.'
    WHEN 'scan_papier' THEN 'Scan d''un document signe a la main sur papier : l''original papier fait foi ; sans valeur de signature electronique qualifiee.'
  END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_mention_preuve(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_mention_preuve(text) TO authenticated, service_role;

-- =====================================================================
-- 3. Preparation du depot : trace a l'ecran ou scan de l'etape
-- =====================================================================
-- Le titulaire d'une etape n'a pas toujours le droit d'ecriture du module
-- (un directeur vise sans saisir) : le depot est donc ouvert a celui qui
-- peut tenir l'etape ouverte, et a lui seul. Fichier depose ensuite dans le
-- bucket prive `pieces` (politique d'insertion inchangee : ligne en attente
-- du deposant, moins d'une heure), puis `confirmer_piece_jointe`.

CREATE OR REPLACE FUNCTION public.preparer_preuve_etape(
  p_document uuid, p_nature text, p_nom text, p_type_mime text, p_taille bigint, p_sha256 text
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  e public.documents_etapes;
  v_id uuid := gen_random_uuid();
  v_type text := lower(btrim(coalesce(p_type_mime, '')));
  v_sha text := lower(btrim(coalesce(p_sha256, '')));
  v_nom text := btrim(coalesce(p_nom, ''));
  v_ext text;
  v_chemin text;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document FOR UPDATE;
  -- Document inconnu et document hors perimetre (D-225 compris) : meme message.
  IF NOT FOUND OR NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF p_nature IS NULL OR p_nature NOT IN ('signature_ecran', 'scan_papier') THEN
    RAISE EXCEPTION 'Nature inconnue : signature_ecran ou scan_papier' USING ERRCODE = '22023';
  END IF;
  IF d.statut NOT IN ('genere', 'en_signature') THEN
    RAISE EXCEPTION 'Document non signable dans son etat %', d.statut USING ERRCODE = '22023';
  END IF;
  e := public.document_etape_pour_moi(d.id);
  IF e.document_id IS NULL THEN
    RAISE EXCEPTION 'Aucune etape ouverte que vous puissiez tenir sur ce document' USING ERRCODE = '42501';
  END IF;
  IF p_nature = 'signature_ecran' THEN
    IF v_type <> 'image/png' THEN
      RAISE EXCEPTION 'Signature a l''ecran : image PNG seulement' USING ERRCODE = '22023';
    END IF;
    v_ext := 'png';
  ELSE
    v_ext := CASE v_type WHEN 'application/pdf' THEN 'pdf' WHEN 'image/jpeg' THEN 'jpg'
                         WHEN 'image/png' THEN 'png' WHEN 'image/webp' THEN 'webp' END;
    IF v_ext IS NULL THEN
      RAISE EXCEPTION 'Scan : PDF, JPEG, PNG ou WebP seulement' USING ERRCODE = '22023';
    END IF;
  END IF;
  IF char_length(v_nom) NOT BETWEEN 1 AND 200 OR v_nom ~ '[/\\[:cntrl:]]' THEN
    RAISE EXCEPTION 'Nom de fichier invalide (1 a 200 caracteres, sans barre oblique ni caractere de controle)' USING ERRCODE = '22023';
  END IF;
  IF p_taille IS NULL OR p_taille <= 0 OR p_taille > public.pieces_taille_max() THEN
    RAISE EXCEPTION 'Taille du fichier hors limite (1 octet a % octets)', public.pieces_taille_max() USING ERRCODE = '22023';
  END IF;
  IF v_sha !~ '^[0-9a-f]{64}$' THEN
    RAISE EXCEPTION 'Empreinte SHA-256 obligatoire et valide' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.pieces_jointes pj
              WHERE pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.sha256 = v_sha AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Un fichier identique est deja joint a ce document' USING ERRCODE = '23505';
  END IF;

  v_chemin := 'document/' || d.id::text || '/'
    || CASE p_nature WHEN 'signature_ecran' THEN 'signature-' ELSE 'scan-etape-' END
    || v_id::text || '.' || v_ext;
  INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, sha256, depose_par)
  VALUES (v_id, 'document', d.id, d.module, d.site_id, v_chemin, v_nom, v_type, p_taille, v_sha, auth.uid());

  RETURN jsonb_build_object('id', v_id, 'chemin', v_chemin, 'bucket', 'pieces', 'ordre', e.ordre,
    'type_etape', e.type_etape, 'mention', public.document_mention_preuve(p_nature));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.preparer_preuve_etape(uuid, text, text, text, bigint, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.preparer_preuve_etape(uuid, text, text, text, bigint, text) TO authenticated;

-- =====================================================================
-- 4. Tenir l'etape avec la piece deposee
-- =====================================================================

CREATE OR REPLACE FUNCTION public.signer_etape_avec_piece(
  p_document uuid, p_piece uuid, p_cachet uuid DEFAULT NULL, p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  e public.documents_etapes;
  pj public.pieces_jointes;
  s public.documents_signatures;
  v_nature text;
  v_preuve text;
  v_resultat jsonb;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Connexion requise' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND OR NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT * INTO pj FROM public.pieces_jointes WHERE id = p_piece FOR UPDATE;
  IF NOT FOUND OR pj.objet_type <> 'document' OR pj.objet_id <> d.id OR pj.depose_par IS DISTINCT FROM auth.uid() THEN
    RAISE EXCEPTION 'Piece absente de ce document ou deposee par un autre compte' USING ERRCODE = '22023';
  END IF;
  IF pj.annule_le IS NOT NULL OR pj.statut <> 'deposee' THEN
    RAISE EXCEPTION 'Piece non confirmee ou annulee : deposer puis confirmer le fichier' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.documents_preuves_etapes x WHERE x.piece_id = pj.id) THEN
    RAISE EXCEPTION 'Piece deja utilisee pour une etape' USING ERRCODE = '23505';
  END IF;
  v_nature := CASE WHEN pj.chemin LIKE 'document/%/signature-%' THEN 'signature_ecran'
                   WHEN pj.chemin LIKE 'document/%/scan-etape-%' THEN 'scan_papier' END;
  IF v_nature IS NULL THEN
    RAISE EXCEPTION 'Piece non preparee pour une etape (preparer_preuve_etape)' USING ERRCODE = '22023';
  END IF;

  e := public.document_etape_pour_moi(d.id);
  IF e.document_id IS NULL THEN
    RAISE EXCEPTION 'Aucune etape ouverte que vous puissiez tenir sur ce document' USING ERRCODE = '42501';
  END IF;

  -- Le trace a l'ecran accompagne la preuve interne (compte authentifie) ;
  -- il n'est jamais la preuve. Le scan est la preuve papier de l'etape.
  IF v_nature = 'signature_ecran' THEN
    v_preuve := CASE e.type_etape WHEN 'visa' THEN 'visa_interne' ELSE 'signature_electronique_interne' END;
    v_resultat := public.signer_document(d.id, 'signe', v_preuve, p_motif, p_cachet, NULL);
  ELSE
    v_preuve := 'signature_manuscrite_papier';
    v_resultat := public.signer_document(d.id, 'signe', v_preuve, p_motif, p_cachet, pj.id);
  END IF;

  SELECT * INTO s FROM public.documents_signatures x
   WHERE x.document_id = d.id AND x.action = 'signe' AND x.signataire = auth.uid()
   ORDER BY x.le DESC LIMIT 1;
  IF NOT FOUND OR s.ordre <> e.ordre THEN
    RAISE EXCEPTION 'Etape signee differente de l''etape preparee' USING ERRCODE = '40001';
  END IF;

  INSERT INTO public.documents_preuves_etapes(document_id, ordre, signature_id, piece_id, nature, type_preuve,
    sha256_piece, hash_contenu_document, hash_signature, mention, signataire, pour_le_compte_de, delegation_id)
  VALUES (d.id, e.ordre, s.id, pj.id, v_nature, v_preuve, pj.sha256, d.hash_contenu, s.hash,
    public.document_mention_preuve(v_nature), auth.uid(), s.pour_le_compte_de, s.delegation_id);

  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'preuve_etape', NULL,
    jsonb_build_object('etape', e.ordre, 'nature', v_nature, 'piece', pj.id, 'sha256_piece', pj.sha256,
      'hash_contenu', d.hash_contenu, 'hash_signature', s.hash),
    public.document_mention_preuve(v_nature), auth.uid());

  RETURN v_resultat || jsonb_build_object('preuve_etape', jsonb_build_object('ordre', e.ordre, 'nature', v_nature,
    'type_preuve', v_preuve, 'mention', public.document_mention_preuve(v_nature)));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.signer_etape_avec_piece(uuid, uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signer_etape_avec_piece(uuid, uuid, uuid, text) TO authenticated;

-- =====================================================================
-- 5. Cachets : fonctions (roles) autorisees a apposer
-- =====================================================================

ALTER TABLE public.documents_cachets ADD COLUMN IF NOT EXISTS roles_autorises text[] NOT NULL DEFAULT '{}'::text[];

-- Verifie a chaque apposition (insertion dans documents_cachets_utilisation,
-- faite par signer_document) : le role de celui dont l'autorite est exercee
-- (le delegant s'il y a delegation, sinon l'appelant) doit figurer dans la
-- liste quand elle n'est pas vide.
CREATE OR REPLACE FUNCTION public.documents_cachets_garde_role()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_roles text[]; v_role text;
BEGIN
  SELECT c.roles_autorises INTO v_roles FROM public.documents_cachets c WHERE c.id = NEW.cachet_id;
  IF coalesce(cardinality(v_roles), 0) = 0 THEN RETURN NEW; END IF;
  SELECT pr.role::text INTO v_role FROM public.profiles pr
   WHERE pr.id = coalesce(NEW.pour_le_compte_de, NEW.utilise_par);
  IF v_role IS NULL OR NOT (v_role = ANY (v_roles)) THEN
    RAISE EXCEPTION 'Cachet reserve aux fonctions : %', array_to_string(v_roles, ', ') USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.documents_cachets_garde_role() FROM PUBLIC, anon, authenticated;
DROP TRIGGER IF EXISTS documents_cachets_utilisation_role ON public.documents_cachets_utilisation;
CREATE TRIGGER documents_cachets_utilisation_role BEFORE INSERT ON public.documents_cachets_utilisation
  FOR EACH ROW EXECUTE FUNCTION public.documents_cachets_garde_role();

CREATE OR REPLACE FUNCTION public.definir_roles_cachet(p_cachet uuid, p_roles text[], p_motif text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  c public.documents_cachets;
  v_roles text[];
  v_inconnu text;
  v_motif text := btrim(coalesce(p_motif, ''));
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.documents_cachets WHERE id = p_cachet FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Cachet introuvable' USING ERRCODE = 'P0002'; END IF;
  IF char_length(v_motif) < 5 THEN
    RAISE EXCEPTION 'Motif obligatoire (5 caracteres au moins)' USING ERRCODE = '22023';
  END IF;
  SELECT coalesce(array_agg(DISTINCT btrim(r) ORDER BY btrim(r)), '{}'::text[]) INTO v_roles
    FROM unnest(coalesce(p_roles, '{}'::text[])) r WHERE btrim(r) <> '';
  SELECT r INTO v_inconnu FROM unnest(v_roles) r
   WHERE r NOT IN (SELECT unnest(enum_range(NULL::public.user_role))::text) LIMIT 1;
  IF v_inconnu IS NOT NULL THEN
    RAISE EXCEPTION 'Fonction inconnue : %', v_inconnu USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents_cachets SET roles_autorises = v_roles WHERE id = c.id;
  INSERT INTO public.documents_cachets_journal(cachet_id, action, avant, apres, motif, auteur)
  VALUES (c.id, 'modification', jsonb_build_object('roles_autorises', c.roles_autorises),
    jsonb_build_object('roles_autorises', v_roles), v_motif, auth.uid());
  RETURN jsonb_build_object('id', c.id, 'roles_autorises', v_roles);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_roles_cachet(uuid, text[], text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_roles_cachet(uuid, text[], text) TO authenticated;

-- =====================================================================
-- 6. Recherche documentaire (bornee par la RLS des documents)
-- =====================================================================

CREATE OR REPLACE FUNCTION public.rechercher_documents(
  p_texte text DEFAULT NULL, p_modele text DEFAULT NULL, p_famille text DEFAULT NULL,
  p_statut text DEFAULT NULL, p_du date DEFAULT NULL, p_au date DEFAULT NULL,
  p_signataire text DEFAULT NULL, p_limite integer DEFAULT 50, p_decalage integer DEFAULT 0
)
RETURNS TABLE (id uuid, reference text, modele_code text, famille text, module text, site_id uuid,
  statut text, objet text, genere_le timestamptz, periode_du date, periode_au date,
  signataires text, total bigint)
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = '' AS $$
  WITH f AS (
    SELECT d.* FROM public.documents d
     WHERE d.modele_code IS NOT NULL
       AND (nullif(btrim(p_texte), '') IS NULL
            OR d.document_number ILIKE '%' || btrim(p_texte) || '%'
            OR d.title ILIKE '%' || btrim(p_texte) || '%'
            OR coalesce(d.description, '') ILIKE '%' || btrim(p_texte) || '%')
       AND (nullif(p_modele, '') IS NULL OR d.modele_code = p_modele)
       AND (nullif(p_famille, '') IS NULL OR d.famille = p_famille)
       AND (nullif(p_statut, '') IS NULL OR d.statut = p_statut)
       AND (p_du IS NULL OR coalesce(d.periode_au, d.genere_le::date) >= p_du)
       AND (p_au IS NULL OR coalesce(d.periode_du, d.genere_le::date) <= p_au)
       AND (nullif(btrim(p_signataire), '') IS NULL OR EXISTS (
             SELECT 1 FROM public.documents_signatures s
               JOIN public.profiles pr ON pr.id IN (s.signataire, s.pour_le_compte_de)
              WHERE s.document_id = d.id AND s.action = 'signe'
                AND pr.full_name ILIKE '%' || btrim(p_signataire) || '%'))
  )
  SELECT f.id, f.document_number, f.modele_code, f.famille, f.module, f.site_id, f.statut, f.title,
         f.genere_le, f.periode_du, f.periode_au,
         (SELECT string_agg(coalesce(pr.full_name, s.fonction, 'compte') || ' (' || s.type_preuve || ')', ', ' ORDER BY s.ordre)
            FROM public.documents_signatures s LEFT JOIN public.profiles pr ON pr.id = s.signataire
           WHERE s.document_id = f.id AND s.action = 'signe'),
         count(*) OVER ()
    FROM f
   ORDER BY f.genere_le DESC, f.document_number
   LIMIT least(greatest(coalesce(p_limite, 50), 1), 200)
  OFFSET greatest(coalesce(p_decalage, 0), 0);
$$;
REVOKE EXECUTE ON FUNCTION public.rechercher_documents(text, text, text, text, date, date, text, integer, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rechercher_documents(text, text, text, text, date, date, text, integer, integer) TO authenticated;
