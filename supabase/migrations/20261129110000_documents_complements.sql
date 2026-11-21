/*
  # Complements du moteur documentaire (D-131, tranche 2)

  - fiche vierge ou preremplie ;
  - cachet physique exige sur les documents officiels (retour obligatoire) ;
  - delegations de signature limitees dans le temps ;
  - notifications aux roles attendus a chaque etape ;
  - journal des impressions et telechargements ;
  - image de cachet (piece jointe de type cachet, reservee a l'administrateur) ;
  - modele de controle (famille B) ;
  - reference au modele DOCX/PDF depose (piece jointe) sans generation binaire
    cote serveur.
*/
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS cachet_physique_requis boolean NOT NULL DEFAULT false;
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS modele_piece uuid REFERENCES public.pieces_jointes(id);
ALTER TABLE public.documents_modeles ADD COLUMN IF NOT EXISTS modele_mime text;

UPDATE public.documents_modeles SET cachet_physique_requis = true WHERE famille = 'officiel';

INSERT INTO public.documents_modeles (code, version, nom, famille, module, orientation, objectif)
VALUES ('CONTROLE-PESEE', 1, 'Controle de pesee et de rapprochement', 'controle', 'trips', 'paysage',
  'Controle contradictoire d''un rapprochement de pesee avant validation.')
ON CONFLICT (code, version) DO NOTHING;
INSERT INTO public.documents_circuits (modele_code, modele_version, ordre, role_requis, libelle, type_etape, cachet_requis)
VALUES ('CONTROLE-PESEE', 1, 1, 'operations_manager', 'Visa du chef d''exploitation', 'visa', false)
ON CONFLICT (modele_code, modele_version, ordre) DO NOTHING;

-- Journal des impressions et telechargements.
CREATE TABLE IF NOT EXISTS public.documents_impressions (
  id bigserial PRIMARY KEY,
  document_id uuid NOT NULL REFERENCES public.documents(id),
  action text NOT NULL CHECK (action IN ('impression', 'telechargement')),
  par uuid,
  empreinte text,
  le timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS documents_impressions_doc_idx ON public.documents_impressions(document_id, le);
ALTER TABLE public.documents_impressions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_impressions FROM anon, authenticated;
GRANT SELECT ON public.documents_impressions TO authenticated;
GRANT ALL ON public.documents_impressions TO service_role;
DROP POLICY IF EXISTS documents_impressions_lecture ON public.documents_impressions;
CREATE POLICY documents_impressions_lecture ON public.documents_impressions FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.documents d WHERE d.id = document_id));
DROP TRIGGER IF EXISTS documents_impressions_immuable ON public.documents_impressions;
CREATE TRIGGER documents_impressions_immuable BEFORE UPDATE OR DELETE ON public.documents_impressions
  FOR EACH ROW EXECUTE FUNCTION public.documents_trace_immuable();

CREATE OR REPLACE FUNCTION public.journaliser_document(p_document uuid, p_action text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF p_action NOT IN ('impression', 'telechargement') THEN
    RAISE EXCEPTION 'Action inconnue' USING ERRCODE = '22023';
  END IF;
  IF NOT public.document_permis(p_document) THEN
    RAISE EXCEPTION 'Document hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.documents_impressions(document_id, action, par,
    empreinte)
  VALUES (p_document, p_action, auth.uid(),
    public.document_hash(jsonb_build_object('document', p_document, 'action', p_action, 'par', auth.uid(), 'le', now())));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.journaliser_document(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.journaliser_document(uuid, text) TO authenticated;

-- Delegations de signature.
CREATE TABLE IF NOT EXISTS public.documents_delegations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  delegant uuid NOT NULL REFERENCES public.profiles(id),
  delegataire uuid NOT NULL REFERENCES public.profiles(id),
  role_delegue text NOT NULL,
  du date NOT NULL DEFAULT current_date,
  au date,
  actif boolean NOT NULL DEFAULT true,
  motif text,
  cree_par uuid,
  cree_le timestamptz NOT NULL DEFAULT now(),
  retire_par uuid,
  retire_le timestamptz,
  motif_retrait text,
  CHECK (delegant <> delegataire)
);
CREATE UNIQUE INDEX IF NOT EXISTS documents_delegations_active_uq
  ON public.documents_delegations(delegant, role_delegue) WHERE actif;
ALTER TABLE public.documents_delegations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.documents_delegations FROM anon, authenticated;
GRANT SELECT ON public.documents_delegations TO authenticated;
GRANT ALL ON public.documents_delegations TO service_role;
DROP POLICY IF EXISTS documents_delegations_lecture ON public.documents_delegations;
CREATE POLICY documents_delegations_lecture ON public.documents_delegations FOR SELECT TO authenticated
  USING (public.is_admin() OR delegant = auth.uid() OR delegataire = auth.uid());

CREATE OR REPLACE FUNCTION public.deleguer_signature(
  p_delegataire uuid, p_role text, p_du date, p_au date, p_motif text
)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_id uuid; v_motif text := nullif(btrim(coalesce(p_motif,'')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Delegation reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL OR p_au IS NULL THEN
    RAISE EXCEPTION 'Motif et date de fin obligatoires' USING ERRCODE = '22023';
  END IF;
  IF p_du > p_au THEN
    RAISE EXCEPTION 'Periode de delegation inversee' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = p_delegataire AND status = 'active') THEN
    RAISE EXCEPTION 'Delegataire inconnu ou inactif' USING ERRCODE = '22023';
  END IF;
  INSERT INTO public.documents_delegations(delegant, delegataire, role_delegue, du, au, motif, cree_par)
  SELECT pr.id, p_delegataire, p_role, p_du, p_au, v_motif, auth.uid()
    FROM public.profiles pr WHERE pr.role::text = p_role AND pr.status = 'active'
    ORDER BY pr.id LIMIT 1
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN
    RAISE EXCEPTION 'Aucun titulaire actif pour ce role' USING ERRCODE = '22023';
  END IF;
  RETURN v_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.deleguer_signature(uuid, text, date, date, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.deleguer_signature(uuid, text, date, date, text) TO authenticated;

CREATE OR REPLACE FUNCTION public.retirer_delegation(p_delegation uuid, p_motif text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_motif text := nullif(btrim(coalesce(p_motif,'')), '');
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Delegation reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF v_motif IS NULL THEN
    RAISE EXCEPTION 'Motif de retrait obligatoire' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents_delegations SET actif = false, retire_par = auth.uid(), retire_le = now(), motif_retrait = v_motif
   WHERE id = p_delegation AND actif;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.retirer_delegation(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.retirer_delegation(uuid, text) TO authenticated;

-- Generation : fiche vierge possible et notification du premier role.
DROP FUNCTION IF EXISTS public.generer_document(text, uuid, text, uuid, text);
CREATE OR REPLACE FUNCTION public.generer_document(
  p_modele text, p_fiche uuid DEFAULT NULL, p_objet_type text DEFAULT NULL,
  p_objet_id uuid DEFAULT NULL, p_motif text DEFAULT NULL, p_vierge boolean DEFAULT false
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  m public.documents_modeles;
  f public.fiches_terrain;
  d jsonb;
  v_site uuid; v_module text; v_id uuid; v_ref text; v_fiche uuid := p_fiche;
BEGIN
  f := NULL;
  SELECT * INTO m FROM public.documents_modeles WHERE code = p_modele AND actif ORDER BY version DESC LIMIT 1;
  IF NOT FOUND THEN RAISE EXCEPTION 'Modele documentaire inconnu' USING ERRCODE = 'P0002'; END IF;
  v_module := m.module;
  IF NOT (public.has_module_view(m.module) OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit de lecture sur le module % requis', m.module USING ERRCODE = '42501';
  END IF;
  IF v_fiche IS NOT NULL THEN
    SELECT * INTO f FROM public.fiches_terrain WHERE id = v_fiche;
    IF NOT FOUND THEN RAISE EXCEPTION 'Fiche introuvable' USING ERRCODE = 'P0002'; END IF;
    v_site := f.site_id;
    IF v_site IS NOT NULL AND NOT public.site_permis(v_site) THEN
      RAISE EXCEPTION 'Fiche hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
  END IF;
  IF p_objet_type = 'voyage' AND p_objet_id IS NOT NULL THEN
    SELECT departure_site_id INTO v_site FROM public.trips WHERE id = p_objet_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'Voyage introuvable' USING ERRCODE = 'P0002'; END IF;
    IF NOT public.voyage_permis(p_objet_id) THEN
      RAISE EXCEPTION 'Voyage hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    v_module := 'trips';
  END IF;

  d := jsonb_build_object(
    'societe', public.document_societe(),
    'vierge', coalesce(p_vierge, false),
    'modele', jsonb_build_object('code', m.code, 'version', m.version, 'nom', m.nom, 'famille', m.famille),
    'fiche', CASE WHEN f.id IS NULL OR p_vierge THEN NULL ELSE jsonb_build_object(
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
    'voyage', CASE WHEN p_objet_type = 'voyage' AND p_objet_id IS NOT NULL AND NOT p_vierge THEN (
      SELECT jsonb_build_object(
        'id', t.id, 'reference', t.reference, 'date', t.planned_date, 'etat', t.etat,
        'camion', v.registration, 'chauffeur', dr.name, 'depart', sd.name, 'arrivee', sa.name,
        'net', coalesce(t.net_weight_reception, t.net_weight, t.load_weight),
        'tonnes_acceptees', t.accepted_tonnage, 'tare', t.tare_reference_tonnes,
        'ticket', k.ticket, 'ticket_net', k.net, 'ticket_brut', k.brut, 'ticket_tare', k.tare)
      FROM public.trips t LEFT JOIN public.vehicles v ON v.id = t.vehicle_id
      LEFT JOIN public.drivers dr ON dr.id = t.driver_id
      LEFT JOIN public.sites sd ON sd.id = t.departure_site_id
      LEFT JOIN public.sites sa ON sa.id = t.arrival_site_id
      LEFT JOIN public.tickets_pesee_cbg k ON k.trip_id = t.id
      WHERE t.id = p_objet_id) ELSE NULL END,
    'periode', jsonb_build_object('debut', current_date, 'fin', current_date)
  );

  v_ref := public.document_reference('DOC');
  INSERT INTO public.documents (document_number, document_type, title, reference_type, reference_id,
    modele_code, modele_version, famille, module, site_id, fiche_id, orientation, donnees, hash_contenu, genere_par, motif)
  VALUES (v_ref, m.code, m.nom, p_objet_type, p_objet_id, m.code, m.version, m.famille, v_module, v_site,
    v_fiche, m.orientation, d, public.document_hash(d), auth.uid(), nullif(btrim(coalesce(p_motif, '')), ''))
  RETURNING id INTO v_id;

  INSERT INTO public.documents_journal(document_id, action, apres, motif, auteur)
  VALUES (v_id, 'genere', jsonb_build_object('reference', v_ref, 'modele', m.code, 'vierge', coalesce(p_vierge, false)), p_motif, auth.uid());

  INSERT INTO public.notifications(user_id, notification_type, title, message, reference_type, reference_id)
  SELECT pr.id, 'document', 'Document a viser', 'Le document ' || v_ref || ' (' || m.nom || ') attend votre visa.',
         'document', v_id
    FROM public.profiles pr
   WHERE pr.status = 'active' AND pr.role::text = (
     SELECT c.role_requis FROM public.documents_circuits c
      WHERE c.modele_code = m.code AND c.modele_version = m.version ORDER BY c.ordre LIMIT 1);

  RETURN jsonb_build_object('id', v_id, 'reference', v_ref, 'statut', 'genere', 'hash', public.document_hash(d));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.generer_document(text, uuid, text, uuid, text, boolean) TO authenticated;

-- Signature : delegation et notification de l'etape suivante.
CREATE OR REPLACE FUNCTION public.signer_document(
  p_document uuid, p_action text DEFAULT 'signe', p_type_preuve text DEFAULT 'visa_interne',
  p_motif text DEFAULT NULL, p_cachet uuid DEFAULT NULL
)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  d public.documents; c public.documents_circuits; p public.profiles;
  v_motif text := nullif(btrim(coalesce(p_motif, '')), '');
  v_nb integer; v_total integer; v_hash text; v_cachet public.documents_cachets;
  v_delegue boolean;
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
  IF NOT FOUND THEN RAISE EXCEPTION 'Aucune etape de signature en attente' USING ERRCODE = '22023'; END IF;

  SELECT EXISTS (
    SELECT 1 FROM public.documents_delegations dl
      JOIN public.profiles pr ON pr.id = dl.delegant
     WHERE dl.delegataire = p.id AND dl.actif AND dl.role_delegue = c.role_requis
       AND pr.role::text = c.role_requis
       AND current_date BETWEEN dl.du AND coalesce(dl.au, '9999-12-31'::date)) INTO v_delegue;

  IF NOT (p.role::text = c.role_requis OR v_delegue OR public.is_admin()) THEN
    RAISE EXCEPTION 'Etape reservee au role %', c.role_requis USING ERRCODE = '42501';
  END IF;

  IF p_action IN ('refuse', 'retour_correction') THEN
    IF v_motif IS NULL THEN RAISE EXCEPTION 'Motif obligatoire pour refuser ou renvoyer' USING ERRCODE = '22023'; END IF;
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
    IF p_cachet IS NULL THEN RAISE EXCEPTION 'Cachet obligatoire pour cette etape' USING ERRCODE = '22023'; END IF;
    SELECT * INTO v_cachet FROM public.documents_cachets WHERE id = p_cachet AND actif;
    IF NOT FOUND THEN RAISE EXCEPTION 'Cachet inactif ou inconnu' USING ERRCODE = '22023'; END IF;
    IF v_cachet.responsable IS DISTINCT FROM p.id AND NOT public.is_admin() AND NOT v_delegue THEN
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
  SELECT count(*) INTO v_nb FROM public.documents_signatures WHERE document_id = d.id AND action = 'signe';
  IF v_nb >= v_total THEN
    UPDATE public.documents SET statut = 'signe', hash_final = public.document_hash(d.donnees ||
      jsonb_build_object('signatures', (SELECT jsonb_agg(jsonb_build_object('ordre', ordre, 'hash', hash) ORDER BY ordre)
        FROM public.documents_signatures WHERE document_id = d.id AND action = 'signe'))), maj_le = now()
     WHERE id = d.id;
  ELSE
    UPDATE public.documents SET statut = 'en_signature', maj_le = now() WHERE id = d.id;
    INSERT INTO public.notifications(user_id, notification_type, title, message, reference_type, reference_id)
    SELECT pr.id, 'document', 'Document a signer',
           'Le document ' || d.document_number || ' attend votre visa ou signature.', 'document', d.id
      FROM public.profiles pr
     WHERE pr.status = 'active' AND pr.role::text = (
       SELECT c2.role_requis FROM public.documents_circuits c2
        WHERE c2.modele_code = d.modele_code AND c2.modele_version = d.modele_version
          AND NOT EXISTS (SELECT 1 FROM public.documents_signatures s2
                           WHERE s2.document_id = d.id AND s2.ordre = c2.ordre AND s2.action = 'signe')
        ORDER BY c2.ordre LIMIT 1);
  END IF;

  INSERT INTO public.documents_journal(document_id, action, avant, apres, motif, auteur)
  VALUES (d.id, 'signature', jsonb_build_object('statut', d.statut), jsonb_build_object('etape', c.ordre, 'role', c.role_requis), v_motif, p.id);

  RETURN public.document_payload(d.id);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.signer_document(uuid, text, text, text, uuid) TO authenticated;

-- Archivage : cachet physique et retour exiges sur les documents officiels.
CREATE OR REPLACE FUNCTION public.archiver_document(p_document uuid, p_motif text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE d public.documents; m public.documents_modeles;
BEGIN
  SELECT * INTO d FROM public.documents WHERE id = p_document;
  IF NOT FOUND THEN RAISE EXCEPTION 'Document introuvable' USING ERRCODE = 'P0002'; END IF;
  SELECT * INTO m FROM public.documents_modeles WHERE code = d.modele_code AND version = d.modele_version;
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
  IF coalesce(m.cachet_physique_requis, false) THEN
    IF NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj
        WHERE pj.objet_type = 'document' AND pj.objet_id = d.id AND pj.annule_le IS NULL) THEN
      RAISE EXCEPTION 'Document officiel : retour du document signe et cachete requis avant archivage' USING ERRCODE = '22023';
    END IF;
    IF d.statut = 'signe' THEN
      RAISE EXCEPTION 'Document officiel : rattacher le retour signe et le controler avant archivage' USING ERRCODE = '22023';
    END IF;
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

-- Image de cachet : type de piece supplementaire.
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
                        'pneu', 'pneu_inspection', 'pneu_intervention', 'cachet'));

CREATE OR REPLACE FUNCTION public.piece_resoudre_objet(
  p_objet_type text, p_objet_id uuid,
  OUT trouve boolean, OUT module text, OUT site_id uuid, OUT permis boolean
)
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_dep uuid; v_arr uuid; v_tire_ligne public.tires;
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
  ELSIF p_objet_type = 'pneu' THEN
    SELECT * INTO v_tire_ligne FROM public.tires WHERE id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_inspection' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_inspections d JOIN public.tires tr ON tr.id = d.tire_id WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'pneu_intervention' THEN
    SELECT tr.* INTO v_tire_ligne FROM public.pneus_interventions i JOIN public.tires tr ON tr.id = i.tire_id WHERE i.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'maintenance';
      site_id := coalesce((SELECT v.site_id FROM public.vehicles v WHERE v.id = v_tire_ligne.vehicle_id), v_tire_ligne.site_id);
      permis := public.pneu_permis(v_tire_ligne.vehicle_id, v_tire_ligne.site_id); END IF;
  ELSIF p_objet_type = 'document' THEN
    SELECT d.site_id, d.module INTO site_id, module FROM public.documents d WHERE d.id = p_objet_id;
    IF FOUND THEN trouve := true; permis := public.document_permis(p_objet_id); END IF;
  ELSIF p_objet_type = 'cachet' THEN
    SELECT c.id INTO site_id FROM public.documents_cachets c WHERE c.id = p_objet_id;
    IF FOUND THEN trouve := true; module := 'settings'; site_id := NULL; permis := public.is_admin(); END IF;
  END IF;
  permis := coalesce(permis, false);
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
  ELSIF p_objet_type = 'cachet' THEN
    RETURN public.is_admin();
  END IF;
  RETURN false;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.piece_objet_lisible(text, uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.associer_piece_cachet(p_cachet uuid, p_piece uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Gestion des cachets reservee a l''administrateur' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.pieces_jointes pj
      WHERE pj.id = p_piece AND pj.objet_type = 'cachet' AND pj.objet_id = p_cachet AND pj.annule_le IS NULL) THEN
    RAISE EXCEPTION 'Piece de cachet requise' USING ERRCODE = '22023';
  END IF;
  UPDATE public.documents_cachets SET piece_id = p_piece WHERE id = p_cachet;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.associer_piece_cachet(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.associer_piece_cachet(uuid, uuid) TO authenticated;
