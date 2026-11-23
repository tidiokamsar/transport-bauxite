/*
  # T2 : sites, fermetures de site et organisations par fonctions serveur (T2-08)

  - `definir_site(p_id, p_donnees, p_motif)` : creation ou modification motivee
    du referentiel ; la garde de saisie D-079 (stock non saisissable,
    responsable actif, responsable herite fige) s'applique a l'identique
    (`appel_api()`). L'activation ne change plus que par
    `changer_statut_site(p_id, p_actif, p_motif)` (motif obligatoire).
    Perimetre : un profil borne ne modifie que les sites qui lui sont permis.
  - `declarer_fermeture_site(p_donnees)` et
    `lever_fermeture_site(p_id, p_motif)` : contrainte du dispatch
    (`garde_dispatch_site_ferme`) ; les gardes existantes (auteur pose par le
    serveur, levee datee et motivee) s'appliquent.
  - `definir_organisation(p_id, p_donnees, p_motif)` : referentiel
    administrateur ; motif obligatoire pour changer le statut.

  Droits inchanges : `settings` en ecriture ou administrateur pour les sites
  et fermetures (fermetures : site permis), administrateur pour les
  organisations. Journal `journal_referentiels`. Additive et idempotente.
*/

CREATE OR REPLACE FUNCTION public.exiger_ecriture_sites()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('settings') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Ecriture reservee au referentiel des sites (module parametres)' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.exiger_ecriture_sites() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_ecriture_sites() TO service_role;

-- ---------------------------------------------------------------------------
-- 1. Sites
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_site(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.sites;
  n public.sites;
  v_champs text[] := ARRAY['name', 'type', 'organisation_id', 'address', 'city', 'country', 'latitude', 'longitude',
    'contact_name', 'contact_phone', 'contact_email', 'capacity', 'responsable_id', 'notes', 'location'];
BEGIN
  PERFORM public.exiger_ecriture_sites();

  IF p_id IS NULL THEN
    PERFORM public.champs_saisie(p_donnees, v_champs || ARRAY['is_active']);
    n := jsonb_populate_record(NULL::public.sites, p_donnees);
    PERFORM public.ouvrir_ecriture_api(p_motif);
    INSERT INTO public.sites (name, type, organisation_id, address, city, country, latitude, longitude, contact_name,
      contact_phone, contact_email, capacity, responsable_id, notes, location, is_active)
    VALUES (n.name, n.type, n.organisation_id, n.address, n.city, coalesce(n.country, 'Guinée'), n.latitude, n.longitude,
      n.contact_name, n.contact_phone, n.contact_email, n.capacity, n.responsable_id, n.notes, n.location,
      coalesce(n.is_active, true))
    RETURNING * INTO n;
    PERFORM public.fermer_ecriture_api();
    PERFORM public.journaliser_referentiel('sites', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  PERFORM public.champs_saisie(p_donnees, v_champs);
  SELECT * INTO v_avant FROM public.sites WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.site_permis(p_id) THEN
    RAISE EXCEPTION 'Hors perimetre : ce site ne vous est pas permis' USING ERRCODE = '42501';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un site enregistre');
  n := jsonb_populate_record(v_avant, p_donnees);
  PERFORM public.ouvrir_ecriture_api(p_motif);
  UPDATE public.sites SET
    name = n.name, type = n.type, organisation_id = n.organisation_id, address = n.address, city = n.city,
    country = n.country, latitude = n.latitude, longitude = n.longitude, contact_name = n.contact_name,
    contact_phone = n.contact_phone, contact_email = n.contact_email, capacity = n.capacity,
    responsable_id = n.responsable_id, notes = n.notes, location = n.location, updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.fermer_ecriture_api();
  PERFORM public.journaliser_referentiel('sites', 'settings', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_site(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_site(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_site(p_id uuid, p_actif boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.sites;
  n public.sites;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_sites();
  v_motif := public.motif_obligatoire(p_motif, CASE WHEN p_actif THEN 'reactiver un site' ELSE 'desactiver un site' END);
  SELECT * INTO v_avant FROM public.sites WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Site introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF NOT public.site_permis(p_id) THEN
    RAISE EXCEPTION 'Hors perimetre : ce site ne vous est pas permis' USING ERRCODE = '42501';
  END IF;
  IF coalesce(v_avant.is_active, true) = p_actif THEN
    RAISE EXCEPTION 'Le site est deja %', CASE WHEN p_actif THEN 'actif' ELSE 'inactif' END USING ERRCODE = '22023';
  END IF;
  PERFORM public.ouvrir_ecriture_api(v_motif);
  UPDATE public.sites SET is_active = p_actif, updated_at = now() WHERE id = p_id RETURNING * INTO n;
  PERFORM public.fermer_ecriture_api();
  PERFORM public.journaliser_referentiel('sites', 'settings', p_id::text,
    CASE WHEN p_actif THEN 'reactivation' ELSE 'desactivation' END, to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_site(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_site(uuid, boolean, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Fermetures de site
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.declarer_fermeture_site(p_donnees jsonb)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  n public.fermetures_site;
BEGIN
  PERFORM public.exiger_ecriture_sites();
  PERFORM public.champs_saisie(p_donnees, ARRAY['site_id', 'infrastructure_id', 'debut', 'fin', 'motif']);
  n := jsonb_populate_record(NULL::public.fermetures_site, p_donnees);
  IF n.site_id IS NULL OR NOT public.site_permis(n.site_id) THEN
    RAISE EXCEPTION 'Hors perimetre : fermeture a declarer sur un site permis' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.fermetures_site (site_id, infrastructure_id, debut, fin, motif)
  VALUES (n.site_id, n.infrastructure_id, n.debut, n.fin, n.motif)
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('fermetures_site', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), n.motif);
  RETURN n.id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.declarer_fermeture_site(jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.declarer_fermeture_site(jsonb) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.lever_fermeture_site(p_id uuid, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.fermetures_site;
  n public.fermetures_site;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_sites();
  v_motif := public.motif_obligatoire(p_motif, 'lever une fermeture de site');
  SELECT * INTO v_avant FROM public.fermetures_site WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Fermeture introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  UPDATE public.fermetures_site SET levee_le = now(), motif_levee = v_motif WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('fermetures_site', 'settings', p_id::text, 'levee', to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.lever_fermeture_site(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.lever_fermeture_site(uuid, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Organisations
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_organisation(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.organisations;
  n public.organisations;
BEGIN
  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Referentiel des organisations reserve a l''administrateur' USING ERRCODE = '42501';
  END IF;
  PERFORM public.champs_saisie(p_donnees, ARRAY['raison_sociale', 'note', 'statut']);
  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.organisations, p_donnees);
    INSERT INTO public.organisations (raison_sociale, note, statut, cree_par)
    VALUES (btrim(n.raison_sociale), n.note, coalesce(n.statut, 'active'), auth.uid())
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('organisations', 'settings', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;
  SELECT * INTO v_avant FROM public.organisations WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Organisation introuvable' USING ERRCODE = 'P0002';
  END IF;
  n := jsonb_populate_record(v_avant, p_donnees);
  IF n.statut IS DISTINCT FROM v_avant.statut THEN
    PERFORM public.motif_obligatoire(p_motif, 'changer le statut d''une organisation');
  END IF;
  UPDATE public.organisations SET raison_sociale = btrim(n.raison_sociale), note = n.note, statut = n.statut
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('organisations', 'settings', p_id::text,
    CASE WHEN n.statut IS DISTINCT FROM v_avant.statut THEN 'statut' ELSE 'modification' END,
    to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_organisation(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_organisation(uuid, jsonb, text) TO authenticated, service_role;
