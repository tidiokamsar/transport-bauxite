/*
  # Moteur documentaire des fiches (D-131)

  Etend les fiches terrain (D-089, catalogue D-104/T5) avec des documents
  imprimables, signables, cachetables et archivables, sans nouvelle source
  de verite metier :

  - modeles versionnes par famille (collecte, controle, officiel) ;
  - circuits de visa et signature ordonnes, avec cachet optionnel ;
  - registre des cachets autorises et journal de leurs utilisations ;
  - documents emis (reference unique, donnees figees, empreinte SHA-256) ;
  - signatures, visas, refus et retours pour correction (append-only) ;
  - retour du document signe, controle, archivage, reimpression identifiee.

  Les donnees metier restent dans leurs modules ; le document est une
  photographie autorisee, jamais une seconde source de verite. Aucun PDF
  fictif : le contenu est construit a partir des donnees reelles autorisees,
  puis imprime par le navigateur (A4, portrait ou paysage).

  Securite : lecture selon module et site ; ecriture par fonctions serveur
  uniquement ; signatures, journal et utilisations de cachet immuables.
*/
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;

-- 1. Modeles et circuits ------------------------------------------------
CREATE TABLE IF NOT EXISTS public.documents_modeles (
  code text NOT NULL,
  version integer NOT NULL DEFAULT 1,
  nom text NOT NULL,
  famille text NOT NULL CHECK (famille IN ('collecte', 'controle', 'officiel')),
  module text NOT NULL,
  orientation text NOT NULL DEFAULT 'portrait' CHECK (orientation IN ('portrait', 'paysage')),
  objectif text,
  sections jsonb NOT NULL DEFAULT '[]'::jsonb,
  actif boolean NOT NULL DEFAULT true,
  cree_par uuid,
  cree_le timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (code, version)
);

CREATE TABLE IF NOT EXISTS public.documents_circuits (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  modele_code text NOT NULL,
  modele_version integer NOT NULL,
  ordre integer NOT NULL CHECK (ordre > 0),
  role_requis text NOT NULL,
  libelle text NOT NULL,
  type_etape text NOT NULL CHECK (type_etape IN ('visa', 'signature')),
  cachet_requis boolean NOT NULL DEFAULT false,
  obligatoire boolean NOT NULL DEFAULT true,
  delai_heures integer,
  UNIQUE (modele_code, modele_version, ordre),
  FOREIGN KEY (modele_code, modele_version) REFERENCES public.documents_modeles(code, version)
);

-- 2. Cachets autorises --------------------------------------------------
CREATE TABLE IF NOT EXISTS public.documents_cachets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  libelle text NOT NULL,
  organisation text NOT NULL DEFAULT 'KOGON MINING SARL',
  service text,
  responsable uuid REFERENCES public.profiles(id),
  types_documents text[] NOT NULL DEFAULT '{}'::text[],
  valide_du date NOT NULL DEFAULT current_date,
  valide_au date,
  empreinte text,
  piece_id uuid REFERENCES public.pieces_jointes(id),
  actif boolean NOT NULL DEFAULT true,
  cree_par uuid,
  cree_le timestamptz NOT NULL DEFAULT now(),
  retire_par uuid,
  retire_le timestamptz,
  motif_retrait text
);

CREATE TABLE IF NOT EXISTS public.documents_cachets_utilisation (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  cachet_id uuid NOT NULL REFERENCES public.documents_cachets(id),
  document_id uuid NOT NULL,
  utilise_par uuid,
  le timestamptz NOT NULL DEFAULT now(),
  empreinte text
);

-- 3. Documents emis : reutilise la table documents existante (Bolt,
-- 0 ligne), etendue. document_number = reference, document_type = modele.
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS modele_code text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS modele_version integer;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS famille text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS module text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS site_id uuid REFERENCES public.sites(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS fiche_id uuid REFERENCES public.fiches_terrain(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS statut text NOT NULL DEFAULT 'genere'
  CHECK (statut IN ('genere', 'en_signature', 'signe', 'retourne', 'archive', 'a_corriger', 'annule'));
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS orientation text NOT NULL DEFAULT 'portrait'
  CHECK (orientation IN ('portrait', 'paysage'));
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS donnees jsonb NOT NULL DEFAULT '{}'::jsonb;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS hash_contenu text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS hash_final text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS original_id uuid REFERENCES public.documents(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS motif text;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS genere_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS genere_le timestamptz NOT NULL DEFAULT now();
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS archive_par uuid REFERENCES public.profiles(id);
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS archive_le timestamptz;
ALTER TABLE public.documents ADD COLUMN IF NOT EXISTS maj_le timestamptz NOT NULL DEFAULT now();

-- La liste fermee de Bolt ne couvre pas les modeles de fiches : le controle
-- de type est remplace par la reference au modele (FK ci-dessous, posee
-- apres l'initialisation des modeles).
ALTER TABLE public.documents DROP CONSTRAINT IF EXISTS documents_document_type_check;
ALTER TABLE public.documents DROP CONSTRAINT IF EXISTS documents_document_type_check1;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'documents_modele_fk') THEN
    ALTER TABLE public.documents ADD CONSTRAINT documents_modele_fk
      FOREIGN KEY (modele_code, modele_version) REFERENCES public.documents_modeles(code, version);
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS documents_fiche_idx ON public.documents(fiche_id);
CREATE INDEX IF NOT EXISTS documents_objet_idx ON public.documents(reference_type, reference_id);
CREATE INDEX IF NOT EXISTS documents_statut_idx ON public.documents(statut);
CREATE TABLE IF NOT EXISTS public.documents_signatures (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  document_id uuid NOT NULL REFERENCES public.documents(id),
  ordre integer NOT NULL,
  role_attendu text NOT NULL,
  type_etape text NOT NULL,
  action text NOT NULL CHECK (action IN ('signe', 'refuse', 'retour_correction')),
  type_preuve text NOT NULL CHECK (type_preuve IN (
    'visa_interne', 'signature_manuscrite_papier', 'image_signature',
    'signature_electronique_interne', 'signature_electronique_qualifiee',
    'cachet_physique', 'cachet_electronique')),
  signataire uuid REFERENCES public.profiles(id),
  fonction text,
  motif text,
  cachet_id uuid REFERENCES public.documents_cachets(id),
  preuve_piece uuid REFERENCES public.pieces_jointes(id),
  hash text,
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS documents_signatures_doc_idx ON public.documents_signatures(document_id, ordre);

CREATE TABLE IF NOT EXISTS public.documents_journal (
  id bigserial PRIMARY KEY,
  document_id uuid NOT NULL REFERENCES public.documents(id),
  action text NOT NULL,
  avant jsonb,
  apres jsonb,
  motif text,
  auteur uuid,
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS documents_journal_doc_idx ON public.documents_journal(document_id, le);

CREATE TABLE IF NOT EXISTS public.documents_numerotation (
  annee integer NOT NULL,
  serie text NOT NULL,
  dernier integer NOT NULL DEFAULT 0,
  PRIMARY KEY (annee, serie)
);

-- Immuabilite des traces
CREATE OR REPLACE FUNCTION public.documents_trace_immuable()
RETURNS trigger LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
  RAISE EXCEPTION 'Trace documentaire immuable : aucune modification ni suppression' USING ERRCODE = '42501';
END;
$$;
DROP TRIGGER IF EXISTS documents_signatures_immuable ON public.documents_signatures;
CREATE TRIGGER documents_signatures_immuable BEFORE UPDATE OR DELETE ON public.documents_signatures
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();
DROP TRIGGER IF EXISTS documents_journal_immuable ON public.documents_journal;
CREATE TRIGGER documents_journal_immuable BEFORE UPDATE OR DELETE ON public.documents_journal
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();
DROP TRIGGER IF EXISTS documents_cachets_utilisation_immuable ON public.documents_cachets_utilisation;
CREATE TRIGGER documents_cachets_utilisation_immuable BEFORE UPDATE OR DELETE ON public.documents_cachets_utilisation
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();

-- 4. Droits et RLS ------------------------------------------------------
ALTER TABLE public.documents_modeles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_circuits ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_cachets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_cachets_utilisation ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_signatures ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_journal ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.documents_numerotation ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.documents_modeles, public.documents_circuits, public.documents_cachets,
  public.documents_cachets_utilisation, public.documents, public.documents_signatures,
  public.documents_journal, public.documents_numerotation FROM anon, authenticated;
GRANT SELECT ON public.documents_modeles, public.documents_circuits TO authenticated;
GRANT SELECT ON public.documents TO authenticated;
GRANT SELECT ON public.documents_signatures, public.documents_journal TO authenticated;
GRANT SELECT ON public.documents_cachets, public.documents_cachets_utilisation TO authenticated;
GRANT ALL ON public.documents_modeles, public.documents_circuits, public.documents_cachets,
  public.documents_cachets_utilisation, public.documents, public.documents_signatures,
  public.documents_journal, public.documents_numerotation TO service_role;

DROP POLICY IF EXISTS documents_modeles_lecture ON public.documents_modeles;
CREATE POLICY documents_modeles_lecture ON public.documents_modeles FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS documents_circuits_lecture ON public.documents_circuits;
CREATE POLICY documents_circuits_lecture ON public.documents_circuits FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS documents_lecture ON public.documents;
CREATE POLICY documents_lecture ON public.documents FOR SELECT TO authenticated
  USING ((public.has_module_view(module) OR public.is_admin())
         AND (site_id IS NULL OR public.site_permis(site_id)));
DROP POLICY IF EXISTS documents_signatures_lecture ON public.documents_signatures;
CREATE POLICY documents_signatures_lecture ON public.documents_signatures FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id));
DROP POLICY IF EXISTS documents_journal_lecture ON public.documents_journal;
CREATE POLICY documents_journal_lecture ON public.documents_journal FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id));
DROP POLICY IF EXISTS documents_cachets_lecture ON public.documents_cachets;
CREATE POLICY documents_cachets_lecture ON public.documents_cachets FOR SELECT TO authenticated
  USING (public.is_admin() OR responsable = auth.uid() OR cree_par = auth.uid());
DROP POLICY IF EXISTS documents_cachets_utilisation_lecture ON public.documents_cachets_utilisation;
CREATE POLICY documents_cachets_utilisation_lecture ON public.documents_cachets_utilisation FOR SELECT TO authenticated
  USING (public.is_admin() OR utilise_par = auth.uid());

-- 5. Helpers ------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.document_permis(p_document uuid)
RETURNS boolean LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.documents d
     WHERE d.id = p_document
       AND (public.has_module_view(d.module) OR public.is_admin())
       AND (d.site_id IS NULL OR public.site_permis(d.site_id)));
$$;
REVOKE EXECUTE ON FUNCTION public.document_permis(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_permis(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.document_reference(p_serie text)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_annee integer := extract(year FROM current_date)::integer; v_n integer;
BEGIN
  INSERT INTO public.documents_numerotation(annee, serie, dernier) VALUES (v_annee, p_serie, 0)
  ON CONFLICT (annee, serie) DO NOTHING;
  UPDATE public.documents_numerotation SET dernier = dernier + 1
   WHERE annee = v_annee AND serie = p_serie RETURNING dernier INTO v_n;
  RETURN 'DOC-' || v_annee || '-' || lpad(v_n::text, 5, '0');
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_reference(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.document_reference(text) TO service_role;

CREATE OR REPLACE FUNCTION public.document_hash(p jsonb)
RETURNS text LANGUAGE sql IMMUTABLE SET search_path = '' AS $$
  SELECT encode(extensions.digest(convert_to(p::text, 'UTF8'), 'sha256'), 'hex');
$$;

CREATE OR REPLACE FUNCTION public.document_societe()
RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path = '' AS $$
  SELECT to_jsonb(s) FROM (
    SELECT raison_sociale, rccm, nif, adresse, ville, pays, telephone, email
      FROM public.societe ORDER BY modifie_le DESC NULLS LAST LIMIT 1) s;
$$;
REVOKE EXECUTE ON FUNCTION public.document_societe() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_societe() TO authenticated, service_role;

-- 6. Initialisation des modeles et circuits -----------------------------
INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif)
SELECT c.code, 1, c.nom, 'collecte', c.module_proprietaire,
       CASE WHEN c.code IN ('FR', 'FKM', 'FCBG') THEN 'paysage' ELSE 'portrait' END,
       c.objectif
  FROM public.fiches_catalogue c
 WHERE c.statut = 'deployee' AND c.active
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif)
VALUES
 ('ETAT-CBG', 1, 'Etat des tickets CBG rapproches', 'officiel', 'trips', 'paysage',
  'Etat periodique des tickets CBG rapproches et des tonnages retenus.'),
 ('RAPPORT-PROD', 1, 'Rapport de production', 'officiel', 'reports', 'portrait',
  'Rapport de production par camion, chauffeur et site sur une periode.')
ON CONFLICT (code, version) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, role_requis, libelle, type_etape, cachet_requis)
SELECT m.code, m.version, 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', false
  FROM public.documents_modeles m
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, role_requis, libelle, type_etape, cachet_requis)
SELECT m.code, m.version, 2, 'director', 'Signature du directeur general', 'signature', true
  FROM public.documents_modeles m WHERE m.famille = 'officiel'
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- 7. Generation ---------------------------------------------------------
CREATE OR REPLACE FUNCTION public.generer_document(
  p_modele text,
  p_fiche uuid DEFAULT NULL,
  p_objet_type text DEFAULT NULL,
  p_objet_id uuid DEFAULT NULL,
  p_motif text DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  f public.fiches_terrain;
  d jsonb;
  v_site uuid;
  v_module text;
  v_id uuid;
  v_ref text;
  v_fiche uuid := p_fiche;
BEGIN
  f := NULL;
  SELECT * INTO m FROM public.documents_modeles
   WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002';
  END IF;
  v_module := m.module;
  IF NOT (public.has_module_view(m.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module % requis', m.module USING ERRCODE = '42501';
  END IF;

  IF v_fiche IS NOT NULL THEN
    SELECT * INTO f FROM public.fiches_terrain WHERE id = v_fiche;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002';
    END IF;
    v_site := f.site_id; v_module := m.module;
    IF v_site IS NOT NULL AND NOT public.site_permis(v_site) THEN
      RAISE EXCEPTION 'Fiche hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;

  IF p_objet_type = 'voyage' AND p_objet_id IS NOT NULL THEN
    SELECT departure_site_id INTO v_site FROM public.trips WHERE id = p_objet_id;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002';
    END IF;
    IF NOT public.voyage_permis(p_objet_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    v_module := 'trips';
  END IF;

  d := jsonb_build_object(
    'societe', public.document_societe(),
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'famille', m.famille),
    'fiche', CASE WHEN f.id IS NULL THEN NULL ELSE jsonb_build_object(
      'id', f.id, 'numero', f.numero, 'type', f.type, 'date_fiche', f.date_fiche,
      'etat', f.etat, 'agent', f.agent, 'site', (SELECT name FROM public.sites WHERE id = f.site_id),
      'shift', (SELECT display_name FROM public.work_shifts WHERE id = f.shift_id),
      'camion', (SELECT registration FROM public.vehicles WHERE id = f.vehicle_id),
      'chauffeur', (SELECT name FROM public.drivers WHERE id = f.driver_id),
      'contenu', f.contenu,
      'lignes', CASE f.type
        WHEN 'rotations' THEN (SELECT coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) FROM public.fiches_rotations_lignes l WHERE l.fiche_id = f.id)
        WHEN 'carburant' THEN (SELECT coalesce(jsonb_agg(to_jsonb(l)), '[]'::jsonb) FROM public.fiches_carburant_lignes l WHERE l.fiche_id = f.id)
        ELSE '[]'::jsonb END) END,
    'voyage', CASE WHEN p_objet_type = 'voyage' AND p_objet_id IS NOT NULL THEN (
      SELECT jsonb_build_object(
        'id', t.id, 'reference', t.reference, 'date', t.planned_date, 'etat', t.etat,
        'camion', v.registration, 'chauffeur', dr.name,
        'depart', sd.name, 'arrivee', sa.name,
        'net', coalesce(t.net_weight_reception, t.net_weight, t.load_weight),
        'tonnes_acceptees', t.accepted_tonnage, 'tare', t.tare_reference_tonnes,
        'ticket', k.ticket, 'ticket_net', k.net, 'ticket_brut', k.brut, 'ticket_tare', k.tare)
      FROM public.trips t
      LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers dr ON dr.id = t.driver_id
      LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
      LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
      WHERE t.id = p_objet_id) ELSE NULL END,
    'periode', jsonb_build_object('debut', current_date, 'fin', current_date)
  );

  v_ref := public.document_reference('DOC');
  INSERT INTO public.documents (document_number, document_type, title, reference_type, reference_id,
    modele_code, modele_version, famille, module, site_id, fiche_id,
    orientation, donnees, hash_contenu, genere_par, motif)
  VALUES (v_ref, m.code, m.nom, p_objet_type, p_objet_id,
    m.code, m.version, m.famille, v_module, v_site, v_fiche,
    m.orientation, d, public.document_hash(d), auth.uid(),
    nullif(btrim(coalesce(p_motif, '')), ''))
  RETURNING id INTO v_id;

  INSERT INTO public.documents_journal(document_id, action, apres, motif, auteur)
  VALUES (v_id, 'genere', jsonb_build_object('reference', v_ref, 'modele', m.code, 'famille', m.famille), p_motif, auth.uid());

  RETURN jsonb_build_object('id', v_id, 'reference', v_ref, 'statut', 'genere', 'hash', public.document_hash(d));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text) TO authenticated;

-- 8. Lecture du document ------------------------------------------------
CREATE OR REPLACE FUNCTION public.document_payload(p_document uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
DECLARE r jsonb;
BEGIN
  IF p_document IS NULL OR NOT public.document_permis(p_document) THEN
    RETURN NULL;
  END IF;
  SELECT jsonb_build_object(
    'id', d.id, 'reference', d.document_number, 'statut', d.statut, 'famille', d.famille,
    'orientation', d.orientation, 'hash_contenu', d.hash_contenu, 'hash_final', d.hash_final,
    'motif', d.motif, 'genere_le', d.genere_le,
    'modele', jsonb_build_object('code', d.modele_code, 'version', d.modele_version,
      'nom', m.nom, 'objectif', m.objectif, 'sections', m.sections),
    'donnees', d.donnees,
    'circuit', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', c.ordre, 'libelle', c.libelle, 'role', c.role_requis,
        'type', c.type_etape, 'cachet_requis', c.cachet_requis,
        'etat', coalesce((SELECT s.action FROM public.documents_signatures s
                           WHERE s.document_id = d.id AND s.ordre = c.ordre
                           ORDER BY s.le DESC LIMIT 1), 'en_attente'))
      ORDER BY c.ordre) FROM public.documents_circuits c
      WHERE c.modele_code = d.modele_code AND c.modele_version = d.modele_version), '[]'::jsonb),
    'signatures', coalesce((SELECT jsonb_agg(jsonb_build_object(
        'ordre', s.ordre, 'action', s.action, 'type_preuve', s.type_preuve,
        'signataire', pr.full_name, 'fonction', s.fonction, 'motif', s.motif,
        'cachet', s.cachet_id, 'le', s.le) ORDER BY s.le)
      FROM public.documents_signatures s LEFT JOIN public.profiles pr ON pr.id = s.signataire
      WHERE s.document_id = d.id), '[]'::jsonb),
    'pieces', coalesce((SELECT jsonb_agg(jsonb_build_object('id', pj.id, 'nom', pj.nom, 'depose_le', pj.depose_le)
        ORDER BY pj.depose_le) FROM public.pieces_jointes pj
      WHERE pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.annule_le IS NULL), '[]'::jsonb)
  ) INTO r
  FROM public.documents d
  JOIN public.documents_modeles m ON m.code = d.modele_code AND m.version = d.modele_version
  WHERE d.id = p_document;
  RETURN r;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.document_payload(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.document_payload(uuid) TO authenticated;

-- 9. Signature, visa, refus ---------------------------------------------
CREATE OR REPLACE FUNCTION public.signer_document(
  p_document uuid, p_action text DEFAULT 'signe', p_type_preuve text DEFAULT 'visa_interne',
  p_motif text DEFAULT NULL, p_cachet uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents;
  c public.documents_circuits;
  p public.profiles;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_nb integer; v_total integer; v_hash text; v_cachet public.documents_cachets;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT public.document_permis(d.id) THEN
    RAISE EXCEPTION 'Document hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF d.statut NOT IN ('genere', 'en_signature') THEN
    RAISE EXCEPTION 'Document non signable dans son etat %', d.statut USING ERRCODE = '22023';
  END IF;
  SELECT * INTO p FROM public.profiles WHERE id = auth.uid();
  IF NOT FOUND THEN RAISE EXCEPTION 'Profil inconnu' USING ERRCODE = '42501'; END IF;

  SELECT * INTO c FROM public.documents_circuits
   WHERE modele_code = d.modele_code AND modele_version = d.modele_version
     AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s
                      WHERE s.document_id = d.id AND s.ordre = documents_circuits.ordre AND s.action = 'signe')
   ORDER BY ordre LIMIT 1;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Aucune etape de signature en attente' USING ERRCODE = '22023';
  END IF;

  IF NOT (p.role::text = c.role_requis OR public.is_admin()) THEN
    RAISE EXCEPTION 'Etape reservee au role %', c.role_requis USING ERRCODE = '42501';
  END IF;

  IF p_action IN ('refuse', 'retour_correction') THEN
    IF v_motif IS NULL THEN
      RAISE EXCEPTION 'Motif obligatoire pour refuser ou renvoyer' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.documents_signatures(document_id, ordre, role_attendu, type_etape, action,
      type_preuve, signataire, fonction, motif)
    VALUES (d.id, c.ordre, c.role_requis, c.type_etape, p_action, p_type_preuve, p.id, p.role::text, v_motif);
    UPDATE public.documents SET statut = 'a_corriger', maj_le = now() WHERE id = d.id;
    INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
    VALUES (d.id, p_action, jsonb_build_object('statut', d.statut), jsonb_build_object('statut', 'a_corriger'), v_motif, p.id);
    RETURN public.document_payload(d.id);
  END IF;

  IF d.genere_par = p.id AND NOT public.is_admin() THEN
    RAISE EXCEPTION 'Separation des taches : l''auteur du document ne le signe pas' USING ERRCODE = '42501';
  END IF;

  IF c.cachet_requis THEN
    IF p_cachet IS NULL THEN
      RAISE EXCEPTION 'Cachet obligatoire pour cette etape' USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_cachet FROM public.documents_cachets WHERE id = p_cachet AND actif;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Cachet inactif ou inconnu' USING ERRCODE = '22023';
    END IF;
    IF v_cachet.responsable IS DISTINCT FROM p.id AND NOT public.is_admin() THEN
      RAISE EXCEPTION 'Cachet non habilite pour ce signataire' USING ERRCODE = '42501';
    END IF;
    IF v_cachet.valide_du > current_date OR (v_cachet.valide_au IS NOT NULL AND v_cachet.valide_au < current_date) THEN
      RAISE EXCEPTION 'Cachet hors periode de validite' USING ERRCODE = '22023';
    END IF;
    IF cardinality(v_cachet.types_documents) > 0 AND NOT (d.modele_code = ANY (v_cachet.types_documents)) THEN
      RAISE EXCEPTION 'Cachet non autorise pour ce type de document' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.documents_cachets_utilisation(cachet_id, document_id, utilise_par, empreinte)
    VALUES (v_cachet.id, d.id, p.id, public.document_hash(jsonb_build_object('document', d.id, 'cachet', v_cachet.id, 'par', p.id, 'le', now())));
  END IF;

  v_hash := public.document_hash(jsonb_build_object('document', d.id, 'ordre', c.ordre,
    'hash_contenu', d.hash_contenu, 'signataire', p.id, 'action', 'signe', 'le', now()));
  INSERT INTO public.documents_signatures(document_id, ordre, role_attendu, type_etape, action,
    type_preuve, signataire, fonction, cachet_id, hash)
  VALUES (d.id, c.ordre, c.role_requis, c.type_etape, 'signe', p_type_preuve, p.id, p.role::text, p_cachet, v_hash);

  SELECT count(*) INTO v_total FROM public.documents_circuits
   WHERE modele_code = d.modele_code AND modele_version = d.modele_version AND obligatoire;
  SELECT count(*) INTO v_nb FROM public.documents_signatures
   WHERE document_id = d.id AND action = 'signe';
  IF v_nb >= v_total THEN
    UPDATE public.documents SET statut = 'signe', hash_final = public.document_hash(d.donnees ||
      jsonb_build_object('signatures', (SELECT jsonb_agg(jsonb_build_object('ordre', ordre, 'hash', hash) ORDER BY ordre)
        FROM public.documents_signatures WHERE document_id = d.id AND action = 'signe'))), maj_le = now()
     WHERE id = d.id;
  ELSE
    UPDATE public.documents SET statut = 'en_signature', maj_le = now() WHERE id = d.id;
  END IF;

  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'signature', jsonb_build_object('statut', d.statut), jsonb_build_object('etape', c.ordre, 'role', c.role_requis), v_motif, p.id);

  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid) TO authenticated;

-- 10. Retour, controle, archivage, reimpression -------------------------
CREATE OR REPLACE FUNCTION public.rattacher_document_signe(p_document uuid, p_piece uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; v_ok boolean;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT (public.has_module_write(d.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis' USING ERRCODE = '42501';
  END IF;
  SELECT EXISTS (SELECT 1 FROM public.pieces_jointes pj
    WHERE pj.id = p_piece AND pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.annule_le IS NULL) INTO v_ok;
  IF NOT v_ok THEN
    RAISE EXCEPTION 'Piece jointe au document requise' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents SET statut = 'retourne', maj_le = now() WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'retour_recu', jsonb_build_object('statut', d.statut), jsonb_build_object('statut', 'retourne', 'piece', p_piece), p_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.rattacher_document_signe(uuid, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.controler_document_retourne(p_document uuid, p_conforme boolean, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; p public.profiles; v_motif text := nullif(btrim(coalesce(p_motif,'')), '');
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  SELECT * INTO p FROM public.profiles WHERE id = auth.uid();
  IF NOT (p.role::text IN ('operations_manager','director','contract_manager') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Controle reserve a l''exploitation ou a la direction' USING ERRCODE = '42501';
  END IF;
  IF d.statut <> 'retourne' THEN
    RAISE EXCEPTION 'Seul un document retourne se controle' USING ERRCODE = '22023';
  END IF;
  IF NOT p_conforme AND v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif obligatoire si le document est refuse' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, CASE WHEN p_conforme THEN 'controle_conforme' ELSE 'controle_refuse' END,
          jsonb_build_object('statut', 'retourne'),
          jsonb_build_object('statut', CASE WHEN p_conforme THEN 'retourne' ELSE 'a_corriger' END), v_motif, p.id);
  IF NOT p_conforme THEN
    UPDATE public.documents SET statut = 'a_corriger', maj_le = now() WHERE id = d.id;
  END IF;
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.controler_document_retourne(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.controler_document_retourne(uuid, boolean, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.archiver_document(p_document uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT (public.has_module_write(d.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis' USING ERRCODE = '42501';
  END IF;
  IF d.statut NOT IN ('signe', 'retourne') THEN
    RAISE EXCEPTION 'Un document non signe ne s''archive pas' USING ERRCODE = '22023';
  END IF;
  IF d.statut = 'retourne' AND NOT EXISTS (SELECT 1 FROM public.documents_journal j
      WHERE j.document_id = d.id AND j.action = 'controle_conforme') THEN
    RAISE EXCEPTION 'Document retourne non controle : controle conforme requis' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents SET statut = 'archive', archive_par = auth.uid(), archive_le = now(),
    hash_final = coalesce(hash_final, public.document_hash(donnees)), maj_le = now()
   WHERE id = d.id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'archive', jsonb_build_object('statut', d.statut), jsonb_build_object('statut', 'archive'), p_motif, auth.uid());
  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.archiver_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.archiver_document(uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.reimprimer_document(p_document uuid, p_motif text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; v_ref text; v_id uuid; v_motif text := nullif(btrim(coalesce(p_motif,'')), '');
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  IF NOT (public.has_module_write(d.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture requis' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif de reimpression obligatoire' USING ERRCODE = '22023';
  END IF;
  v_ref := public.document_reference('DOC');
  INSERT INTO public.documents (document_number, document_type, title, reference_type, reference_id,
    modele_code, modele_version, famille, module, site_id, fiche_id,
    statut, orientation, donnees, hash_contenu, original_id, motif, genere_par)
  VALUES (v_ref, d.modele_code, d.title, d.reference_type, d.reference_id,
    d.modele_code, d.modele_version, d.famille, d.module, d.site_id, d.fiche_id,
    'genere', d.orientation, d.donnees, public.document_hash(d.donnees), d.id, v_motif, auth.uid())
  RETURNING id INTO v_id;
  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (v_id, 'reimpression', jsonb_build_object('original', d.id), jsonb_build_object('reference', v_ref), v_motif, auth.uid());
  RETURN jsonb_build_object('id', v_id, 'reference', v_ref, 'original_id', d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.reimprimer_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reimprimer_document(uuid, text) TO authenticated;

-- 11. Cachets -----------------------------------------------------------
CREATE OR REPLACE FUNCTION public.enregistrer_cachet(
  p_libelle text, p_service text, p_responsable uuid, p_types text[] DEFAULT '{}',
  p_valide_du date DEFAULT current_date, p_valide_au date DEFAULT NULL,
  p_piece uuid DEFAULT NULL, p_empreinte text DEFAULT NULL
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Gestion des cachets reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF p_responsable IS NULL THEN
    RAISE EXCEPTION 'Responsable habilite obligatoire' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_cachets(libelle, service, responsable, types_documents,
    valide_du, valide_au, piece_id, empreinte, cree_par)
  VALUES (btrim(p_libelle), p_service, p_responsable, coalesce(p_types, '{}'::text[]),
    coalesce(p_valide_du, current_date), p_valide_au, p_piece, p_empreinte, auth.uid())
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.enregistrer_cachet(text, text, uuid, text[], date, date, uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.enregistrer_cachet(text, text, uuid, text[], date, date, uuid, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.retirer_cachet(p_cachet uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_motif text := nullif(btrim(coalesce(p_motif,'')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Gestion des cachets reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif de retrait obligatoire' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents_cachets SET actif = false, retire_par = auth.uid(), retire_le = now(), motif_retrait = v_motif
   WHERE id = p_cachet AND actif;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.retirer_cachet(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_cachet(uuid, text) TO authenticated;

-- 12. Pieces jointes : type document ------------------------------------
DO $$
DECLARE c record;
BEGIN
  FOR c IN SELECT conname FROM pg_constraint
            WHERE conrelid = 'public.pieces_jointes'::regclass AND contype = 'c'
              AND pg_get_constraintdef(oid) LIKE '%objet_type%' LOOP
    EXECUTE format('ALTER TABLE public.pieces_jointes DROP CONSTRAINT %I', c.conname);
  END LOOP;
END $$;
ALTER TABLE public.pieces_jointes ADD CONSTRAINT pieces_jointes_objet_type_check
  CHECK (objet_type IN ('voyage', 'ticket_pesee_cbg', 'releve_compteur', 'releve_cbg',
                        'livraison_carburant_cbg', 'document',
                        'pneu', 'pneu_inspection', 'pneu_intervention'));

CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire uuid; t public.tires;
BEGIN
  trouve := false; permis := false; module := NULL; site_id := NULL;
  IF p_objet_type = 'voyage' THEN
    SELECT t.departure_site_id, t.arrival_site_id INTO v_dep, v_arr FROM public.trips t WHERE t.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; site_id := coalesce(v_arr, v_dep);
      permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    SELECT t.departure_site_id, t.arrival_site_id, k.site_id INTO v_dep, v_arr, site_id
      FROM public.tickets_pesee_cbg k JOIN public.trips t ON t.id = k.trip_id WHERE k.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(v_dep) OR public.site_permis(v_arr); END IF;
  ELSIF p_objet_type = 'releve_compteur' THEN
    SELECT v.site_id INTO site_id FROM public.releves_compteur r JOIN public.vehicles v ON v.id = r.vehicle_id WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'releve_cbg' THEN
    SELECT r.site_id INTO site_id FROM public.releves_cbg r WHERE r.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'trips'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    SELECT l.site_id INTO site_id FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'fuel'; permis := public.site_permis(site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type IN ('pneu', 'pneu_inspection', 'pneu_intervention') THEN
    v_tire := CASE p_objet_type
      WHEN 'pneu' THEN p_objet_id
      WHEN 'pneu_inspection' THEN (SELECT d.tire_id FROM public.pneus_inspections d WHERE d.id = p_objet_id)
      ELSE (SELECT i.tire_id FROM public.pneus_interventions i WHERE i.id = p_objet_id) END;
    SELECT * INTO t FROM public.tires WHERE id = v_tire;
    IF FOUND THEN
      trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = t.vehicle_id), t.site_id);
      permis := public.pneu_permis(t.vehicle_id, t.site_id);
    END IF;
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.piece_resoudre_objet(text, uuid) TO service_role;

CREATE OR REPLACE FUNCTION public.piece_objet_lisible(p_objet_type text, p_objet_id uuid)
RETURNS boolean LANGUAGE plpgsql STABLE SECURITY INVOKER SET search_path = '' AS $$
BEGIN
  IF p_objet_type = 'voyage' THEN
    RETURN (public.has_module_view('trips') OR public.is_admin()) AND public.voyage_permis(p_objet_id)
       AND EXISTS (SELECT 1 FROM public.trips t WHERE t.id = p_objet_id);
  ELSIF p_objet_type = 'ticket_pesee_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.tickets_pesee_cbg k WHERE k.id = p_objet_id AND public.voyage_permis(k.trip_id));
  ELSIF p_objet_type = 'releve_compteur' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('contracts'))
       AND EXISTS (SELECT 1 FROM public.releves_compteur r WHERE r.id = p_objet_id AND public.vehicule_permis(r.vehicle_id));
  ELSIF p_objet_type = 'releve_cbg' THEN
    RETURN (public.has_module_view('trips') OR public.has_module_view('invoices') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.releves_cbg r WHERE r.id = p_objet_id AND public.site_permis(r.site_id));
  ELSIF p_objet_type = 'livraison_carburant_cbg' THEN
    RETURN (public.has_module_view('fuel') OR public.is_admin())
       AND EXISTS (SELECT 1 FROM public.livraisons_carburant_cbg l WHERE l.id = p_objet_id AND public.site_permis(l.site_id));
  ELSIF p_objet_type = 'document' THEN
    RETURN public.document_permis(p_objet_id);
  ELSIF p_objet_type = 'pneu' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.tires t WHERE t.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_inspection' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_inspections d JOIN public.tires t ON t.id = d.tire_id
                    WHERE d.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  ELSIF p_objet_type = 'pneu_intervention' THEN
    RETURN public.pneus_lecture_permise()
       AND EXISTS (SELECT 1 FROM public.pneus_interventions i JOIN public.tires t ON t.id = i.tire_id
                    WHERE i.id = p_objet_id AND public.pneu_permis(t.vehicle_id, t.site_id));
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;
