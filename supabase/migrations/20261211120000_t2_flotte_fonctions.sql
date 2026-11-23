/*
  # T2 : engins, chauffeurs et habilitations par fonctions serveur (T2-05, T2-06)

  - `definir_vehicule(p_id, p_donnees, p_motif)` : creation ou modification
    du descriptif d'un engin (memes colonnes que le privilege de colonne
    existant) ; motif obligatoire pour modifier un engin enregistre. Les actions existantes (suspendre, reformer, remettre en
    service, propriete) sont inchangees. Journal `journal_flotte`.
  - `definir_chauffeur(p_id, p_donnees, p_motif)` : creation (toujours
    actif) ou modification motivee (y compris transfert de site) ; donnees
    personnelles jamais en clair au journal ; le statut ne change plus que par
    `changer_statut_chauffeur(p_id, p_statut, p_motif)` (motif obligatoire ;
    la garde existante refuse l'archivage pendant un voyage en cours).
  - `definir_habilitation_chauffeur(p_donnees)` : saisie ;
    `revoquer_habilitation_chauffeur(p_id, p_motif)` : revocation motivee
    (garde existante : date, motif, une seule fois).
  - `definir_habilitation_requise(p_type, p_exigee, p_motif)` : exigence du
    dispatch (administrateur). Le retrait supprime la ligne de parametrage,
    toujours dans la fonction serveur, avec motif et contenu precedent au
    journal ; plus aucune suppression par le navigateur.

  Perimetre (D-038, D-039) : un engin ou un chauffeur ne se modifie que sur
  un site permis, avant comme apres la modification ; un profil borne ne
  cree que sur son site. Journal `journal_referentiels` (module drivers)
  pour les chauffeurs et habilitations. Additive et idempotente.
*/

-- ---------------------------------------------------------------------------
-- 1. Engins
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_vehicule(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.vehicles;
  n public.vehicles;
BEGIN
  IF NOT (public.has_module_write('vehicles') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Ecriture reservee au module engins' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['registration', 'brand_model', 'year', 'capacity_tonnes', 'vehicle_type',
    'chassis_number', 'site_id', 'insurance_expiry', 'technical_inspection_expiry']);

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.vehicles, p_donnees);
    IF NOT public.site_permis(n.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : engin a enregistrer sur un site permis' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.vehicles (registration, brand_model, year, capacity_tonnes, vehicle_type, chassis_number, site_id,
      insurance_expiry, technical_inspection_expiry)
    VALUES (n.registration, n.brand_model, n.year, n.capacity_tonnes, n.vehicle_type, n.chassis_number, n.site_id,
      n.insurance_expiry, n.technical_inspection_expiry)
    RETURNING * INTO n;
    INSERT INTO public.journal_flotte (vehicle_id, action, avant, apres, motif, auteur)
    VALUES (n.id, 'creation', NULL, to_jsonb(n), nullif(btrim(coalesce(p_motif, '')), ''), auth.uid());
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.vehicles WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Engin introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un engin enregistre');
  n := jsonb_populate_record(v_avant, p_donnees);
  IF NOT public.site_permis(n.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site de destination non permis' USING ERRCODE = '42501';
  END IF;
  UPDATE public.vehicles SET
    registration = n.registration, brand_model = n.brand_model, year = n.year, capacity_tonnes = n.capacity_tonnes,
    vehicle_type = n.vehicle_type, chassis_number = n.chassis_number, site_id = n.site_id,
    insurance_expiry = n.insurance_expiry, technical_inspection_expiry = n.technical_inspection_expiry, updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  INSERT INTO public.journal_flotte (vehicle_id, action, avant, apres, motif, auteur)
  VALUES (p_id, 'modification', to_jsonb(v_avant), to_jsonb(n), nullif(btrim(coalesce(p_motif, '')), ''), auth.uid());
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_vehicule(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_vehicule(uuid, jsonb, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Chauffeurs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.exiger_ecriture_chauffeurs()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('drivers') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Ecriture reservee au module chauffeurs' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.exiger_ecriture_chauffeurs() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_ecriture_chauffeurs() TO service_role;

-- Ligne de chauffeur pour le journal : les donnees personnelles ne sont pas
-- conservees en clair, seul le nom des champs modifies l'est.
CREATE OR REPLACE FUNCTION public.chauffeur_pour_journal(p_ligne public.drivers, p_avant public.drivers DEFAULT NULL)
RETURNS jsonb
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT (to_jsonb(p_ligne) - ARRAY['base_salary', 'birth_date', 'phone', 'email', 'address',
            'emergency_contact_name', 'emergency_contact_phone'])
    || jsonb_build_object('champs_personnels_modifies', coalesce((
         SELECT jsonb_agg(k ORDER BY k)
           FROM unnest(ARRAY['base_salary', 'birth_date', 'phone', 'email', 'address',
                             'emergency_contact_name', 'emergency_contact_phone']) k
          WHERE p_avant IS NULL OR to_jsonb(p_ligne)->k IS DISTINCT FROM to_jsonb(p_avant)->k), '[]'::jsonb));
$$;
REVOKE EXECUTE ON FUNCTION public.chauffeur_pour_journal(public.drivers, public.drivers) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.chauffeur_pour_journal(public.drivers, public.drivers) TO service_role;

CREATE OR REPLACE FUNCTION public.definir_chauffeur(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.drivers;
  n public.drivers;
BEGIN
  PERFORM public.exiger_ecriture_chauffeurs();
  PERFORM public.champs_saisie(p_donnees, ARRAY['name', 'employee_id', 'phone', 'email', 'hire_date', 'birth_date',
    'license_number', 'license_category', 'license_expiry', 'health_certificate_expiry', 'address',
    'emergency_contact_name', 'emergency_contact_phone', 'contract_type', 'base_salary', 'status', 'notes', 'site_id']);

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.drivers, p_donnees);
    IF NOT public.site_permis(n.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : chauffeur a enregistrer sur un site permis' USING ERRCODE = '42501';
    END IF;
    IF coalesce(n.status::text, 'active') <> 'active' THEN
      RAISE EXCEPTION 'Un chauffeur se cree actif ; suspension et archivage par les actions dediees (motif)' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.drivers (name, employee_id, phone, email, hire_date, birth_date, license_number, license_category,
      license_expiry, health_certificate_expiry, address, emergency_contact_name, emergency_contact_phone, contract_type,
      base_salary, status, notes, site_id)
    VALUES (coalesce(n.name, ''), n.employee_id, n.phone, n.email, n.hire_date, n.birth_date, n.license_number,
      n.license_category, n.license_expiry, n.health_certificate_expiry, n.address, n.emergency_contact_name,
      n.emergency_contact_phone, n.contract_type, n.base_salary, 'active', n.notes, n.site_id)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('drivers', 'drivers', n.id::text, 'creation', NULL,
      public.chauffeur_pour_journal(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.drivers WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Chauffeur introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un dossier chauffeur');
  n := jsonb_populate_record(v_avant, p_donnees);
  IF n.status IS DISTINCT FROM v_avant.status THEN
    RAISE EXCEPTION 'Statut du chauffeur : utiliser Suspendre, Reactiver ou Archiver (motif obligatoire)' USING ERRCODE = '42501';
  END IF;
  IF NOT public.site_permis(n.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : site de destination non permis' USING ERRCODE = '42501';
  END IF;
  UPDATE public.drivers SET
    name = n.name, employee_id = n.employee_id, phone = n.phone, email = n.email, hire_date = n.hire_date,
    birth_date = n.birth_date, license_number = n.license_number, license_category = n.license_category,
    license_expiry = n.license_expiry, health_certificate_expiry = n.health_certificate_expiry, address = n.address,
    emergency_contact_name = n.emergency_contact_name, emergency_contact_phone = n.emergency_contact_phone,
    contract_type = n.contract_type, base_salary = n.base_salary, notes = n.notes, site_id = n.site_id, updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('drivers', 'drivers', p_id::text, 'modification',
    public.chauffeur_pour_journal(v_avant), public.chauffeur_pour_journal(n, v_avant), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_chauffeur(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_chauffeur(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_chauffeur(p_id uuid, p_statut text, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.drivers;
  n public.drivers;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_chauffeurs();
  v_motif := public.motif_obligatoire(p_motif, 'changer le statut d''un chauffeur');
  IF p_statut IS NULL OR p_statut NOT IN ('active', 'suspended', 'terminated') THEN
    RAISE EXCEPTION 'Statut de chauffeur inconnu : %', coalesce(p_statut, 'vide') USING ERRCODE = '22023';
  END IF;
  SELECT * INTO v_avant FROM public.drivers WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Chauffeur introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF v_avant.status::text = p_statut THEN
    RAISE EXCEPTION 'Le chauffeur est deja au statut %', p_statut USING ERRCODE = '22023';
  END IF;
  UPDATE public.drivers SET status = p_statut::public.driver_status, updated_at = now()
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('drivers', 'drivers', p_id::text, 'statut',
    public.chauffeur_pour_journal(v_avant), public.chauffeur_pour_journal(n, v_avant), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_chauffeur(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_chauffeur(uuid, text, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Habilitations
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_habilitation_chauffeur(p_donnees jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.habilitations_chauffeur;
  v_site uuid;
BEGIN
  PERFORM public.exiger_ecriture_chauffeurs();
  PERFORM public.champs_saisie(p_donnees, ARRAY['driver_id', 'type', 'libelle', 'numero', 'delivre_le', 'expire_le', 'document_ref']);
  n := jsonb_populate_record(NULL::public.habilitations_chauffeur, p_donnees);
  SELECT d.site_id INTO v_site FROM public.drivers d WHERE d.id = n.driver_id;
  IF NOT FOUND OR NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Chauffeur introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.habilitations_chauffeur (driver_id, type, libelle, numero, delivre_le, expire_le, document_ref)
  VALUES (n.driver_id, n.type, n.libelle, n.numero, n.delivre_le, n.expire_le, n.document_ref)
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('habilitations_chauffeur', 'drivers', n.id::text, 'creation', NULL, to_jsonb(n), NULL);
  RETURN n.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_habilitation_chauffeur(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_habilitation_chauffeur(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.revoquer_habilitation_chauffeur(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.habilitations_chauffeur;
  n public.habilitations_chauffeur;
  v_site uuid;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_chauffeurs();
  v_motif := public.motif_obligatoire(p_motif, 'revoquer une habilitation');
  SELECT * INTO v_avant FROM public.habilitations_chauffeur WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Habilitation introuvable' USING ERRCODE = 'P0002';
  END IF;
  SELECT d.site_id INTO v_site FROM public.drivers d WHERE d.id = v_avant.driver_id;
  IF NOT public.site_permis(v_site) THEN
    RAISE EXCEPTION 'Habilitation hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  UPDATE public.habilitations_chauffeur SET revoque_le = now(), motif_revocation = v_motif
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('habilitations_chauffeur', 'drivers', p_id::text, 'revocation',
    to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.revoquer_habilitation_chauffeur(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.revoquer_habilitation_chauffeur(uuid, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.definir_habilitation_requise(p_type text, p_exigee boolean, p_motif text DEFAULT NULL)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.habilitations_requises;
  n public.habilitations_requises;
  v_motif text;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Exigences d''habilitation reservees a l''administrateur' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO v_avant FROM public.habilitations_requises WHERE type = p_type FOR UPDATE;
  IF coalesce(p_exigee, false) THEN
    IF v_avant.type IS NOT NULL THEN
      RAISE EXCEPTION 'Habilitation deja exigee' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.habilitations_requises (type, defini_par) VALUES (p_type, auth.uid()) RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('habilitations_requises', 'drivers', p_type, 'exigence', NULL, to_jsonb(n), p_motif);
    RETURN;
  END IF;
  v_motif := public.motif_obligatoire(p_motif, 'lever une exigence d''habilitation');
  IF v_avant.type IS NULL THEN
    RAISE EXCEPTION 'Habilitation non exigee' USING ERRCODE = '22023';
  END IF;
  DELETE FROM public.habilitations_requises WHERE type = p_type;
  PERFORM public.journaliser_referentiel('habilitations_requises', 'drivers', p_type, 'retrait_exigence', to_jsonb(v_avant), NULL, v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_habilitation_requise(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_habilitation_requise(text, boolean, text) TO authenticated, service_role;
