/*
  # T2 (suite) : ordres de travail, plans preventifs, articles et depots
  par fonctions serveur (tickets T2-10 et T2-11 ; decision proposee D-200)

  KD-09 n'est pas tranche : option par defaut retenue (DECISIONS.md de la
  transformation), les ordres de travail restent pour les interventions a
  charge KOGON (pneus, petites reparations) ; la maintenance du loueur
  (Neemba) reste hors de ces ordres.

  1. Ordres de travail (`maintenance_orders`, droit `maintenance` ou
     administrateur, `ordre_travail_permis(site, engin)` avant et apres) :
     - `definir_ordre_travail(p_id, p_donnees, p_motif)` : creation a l'etat
       ouvert (numero, demandeur et gardes d'etat tenus par les declencheurs
       existants `numeroter_ordre_travail`, `garde_ordre_travail`) ou
       modification motivee ; le statut ne se modifie pas ici ;
     - `demarrer_ordre_travail(p_id)` : ouvert -> en cours (heure serveur) ;
     - `cloturer_ordre_travail(p_id)` : en cours -> termine (date du jour).
       Les pieces passent par les fiches FST et FRS du magasin (D-180) :
       aucune sortie de stock n'est creee ici.
     L'annulation reste `annuler_ordre_travail` (motif, existante).
  2. Plans preventifs (`maintenance_schedules`, droit `maintenance`,
     `vehicule_permis`) : `definir_plan_preventif(p_id, p_donnees, p_motif)`
     (echeances calculees par `normaliser_planning_maintenance`) et
     `changer_statut_plan_preventif(p_id, p_actif, p_motif)` (motif
     obligatoire).
  3. Articles de stock (`stock_items`, droit `stock`) :
     `definir_article_stock(p_id, p_donnees, p_motif)` (le stock ne se saisit
     pas : il se calcule des mouvements) et
     `changer_statut_article_stock(p_id, p_actif, p_motif)` : archivage
     refuse tant qu'un depot detient une quantite non nulle de l'article.
  4. Depots (`warehouses`, droit `stock`, site permis) :
     `definir_depot(p_id, p_donnees, p_motif)` : code et site figes apres la
     creation.
  Journal : `journal_referentiels`. Additive et idempotente.
*/

CREATE OR REPLACE FUNCTION public.exiger_ecriture_maintenance()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('maintenance') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur la maintenance requis' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.exiger_ecriture_maintenance() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_ecriture_maintenance() TO service_role;

CREATE OR REPLACE FUNCTION public.exiger_ecriture_stock()
RETURNS void
LANGUAGE plpgsql
STABLE
SET search_path = ''
AS $$
BEGIN
  IF NOT (public.has_module_write('stock') OR public.is_admin()) THEN
    RAISE EXCEPTION 'Droit d''ecriture sur les stocks requis' USING ERRCODE = '42501';
  END IF;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.exiger_ecriture_stock() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.exiger_ecriture_stock() TO service_role;

-- ---------------------------------------------------------------------------
-- 1. Ordres de travail
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_ordre_travail(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.maintenance_orders;
  n public.maintenance_orders;
BEGIN
  PERFORM public.exiger_ecriture_maintenance();
  PERFORM public.champs_saisie(p_donnees, ARRAY['vehicle_id', 'title', 'description', 'maintenance_type', 'priority',
    'workshop', 'site_id', 'scheduled_date', 'km_at_maintenance', 'labor_hours', 'labor_cost', 'estimated_cost',
    'actual_cost', 'notes']);

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_avant FROM public.maintenance_orders WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR NOT public.ordre_travail_permis(v_avant.site_id, v_avant.vehicle_id) THEN
      RAISE EXCEPTION 'Ordre de travail introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    IF v_avant.status = 'cancelled' THEN
      RAISE EXCEPTION 'Ordre % annule : il ne se modifie plus', v_avant.work_order_number USING ERRCODE = '42501';
    END IF;
    PERFORM public.motif_obligatoire(p_motif, 'modifier un ordre de travail enregistre');
    n := jsonb_populate_record(v_avant, p_donnees);
  ELSE
    n := jsonb_populate_record(NULL::public.maintenance_orders, p_donnees);
  END IF;

  IF n.vehicle_id IS NULL THEN
    RAISE EXCEPTION 'Engin requis' USING ERRCODE = '22023';
  END IF;
  IF NOT public.ordre_travail_permis(n.site_id, n.vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin ou site d''un autre perimetre' USING ERRCODE = '42501';
  END IF;

  IF p_id IS NULL THEN
    INSERT INTO public.maintenance_orders (vehicle_id, title, description, maintenance_type, priority, workshop, site_id,
      scheduled_date, km_at_maintenance, labor_hours, labor_cost, estimated_cost, actual_cost, notes, status, request_date)
    VALUES (n.vehicle_id, n.title, n.description, n.maintenance_type, n.priority, n.workshop, n.site_id,
      n.scheduled_date, n.km_at_maintenance, n.labor_hours, n.labor_cost, n.estimated_cost, n.actual_cost, n.notes,
      'open', current_date)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('maintenance_orders', 'maintenance', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  UPDATE public.maintenance_orders SET
    vehicle_id = n.vehicle_id, title = n.title, description = n.description, maintenance_type = n.maintenance_type,
    priority = n.priority, workshop = n.workshop, site_id = n.site_id, scheduled_date = n.scheduled_date,
    km_at_maintenance = n.km_at_maintenance, labor_hours = n.labor_hours, labor_cost = n.labor_cost,
    estimated_cost = n.estimated_cost, actual_cost = n.actual_cost, notes = n.notes, updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('maintenance_orders', 'maintenance', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_ordre_travail(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_ordre_travail(uuid, jsonb, text) TO authenticated, service_role;

-- Transition d'etat commune : demarrage (ouvert -> en cours) ou cloture
-- (en cours -> termine). Interne.
CREATE OR REPLACE FUNCTION public.avancer_ordre_travail(p_id uuid, p_cloture boolean)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_avant public.maintenance_orders;
  n public.maintenance_orders;
BEGIN
  PERFORM public.exiger_ecriture_maintenance();
  SELECT * INTO v_avant FROM public.maintenance_orders WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.ordre_travail_permis(v_avant.site_id, v_avant.vehicle_id) THEN
    RAISE EXCEPTION 'Ordre de travail introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF p_cloture THEN
    IF v_avant.status IS DISTINCT FROM 'in_progress' THEN
      RAISE EXCEPTION 'Seul un ordre en cours se termine (ordre % : %)', v_avant.work_order_number, v_avant.status USING ERRCODE = '22023';
    END IF;
    UPDATE public.maintenance_orders SET status = 'completed', completion_date = current_date, updated_at = now()
     WHERE id = p_id RETURNING * INTO n;
  ELSE
    IF v_avant.status IS DISTINCT FROM 'open' THEN
      RAISE EXCEPTION 'Seul un ordre ouvert se demarre (ordre % : %)', v_avant.work_order_number, v_avant.status USING ERRCODE = '22023';
    END IF;
    UPDATE public.maintenance_orders SET status = 'in_progress', started_at = now(), updated_at = now()
     WHERE id = p_id RETURNING * INTO n;
  END IF;
  PERFORM public.journaliser_referentiel('maintenance_orders', 'maintenance', p_id::text,
    CASE WHEN p_cloture THEN 'cloture' ELSE 'demarrage' END, to_jsonb(v_avant), to_jsonb(n), NULL);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.avancer_ordre_travail(uuid, boolean) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.avancer_ordre_travail(uuid, boolean) TO service_role;

CREATE OR REPLACE FUNCTION public.demarrer_ordre_travail(p_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.avancer_ordre_travail(p_id, false);
$$;
REVOKE EXECUTE ON FUNCTION public.demarrer_ordre_travail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.demarrer_ordre_travail(uuid) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cloturer_ordre_travail(p_id uuid)
RETURNS void
LANGUAGE sql
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT public.avancer_ordre_travail(p_id, true);
$$;
REVOKE EXECUTE ON FUNCTION public.cloturer_ordre_travail(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cloturer_ordre_travail(uuid) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Plans preventifs
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_plan_preventif(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.maintenance_schedules;
  n public.maintenance_schedules;
BEGIN
  PERFORM public.exiger_ecriture_maintenance();
  PERFORM public.champs_saisie(p_donnees, ARRAY['vehicle_id', 'title', 'maintenance_type', 'description', 'interval_km',
    'interval_days', 'last_maintenance_km', 'last_maintenance_date', 'estimated_cost']);

  IF p_id IS NOT NULL THEN
    SELECT * INTO v_avant FROM public.maintenance_schedules WHERE id = p_id FOR UPDATE;
    IF NOT FOUND OR NOT public.vehicule_permis(v_avant.vehicle_id) THEN
      RAISE EXCEPTION 'Planning introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
    END IF;
    PERFORM public.motif_obligatoire(p_motif, 'modifier un planning preventif');
    n := jsonb_populate_record(v_avant, p_donnees);
  ELSE
    n := jsonb_populate_record(NULL::public.maintenance_schedules, p_donnees);
  END IF;

  IF n.vehicle_id IS NULL OR NOT public.vehicule_permis(n.vehicle_id) THEN
    RAISE EXCEPTION 'Hors perimetre : engin a choisir dans votre perimetre' USING ERRCODE = '42501';
  END IF;

  -- frequency_type, frequency_value et echeances : normaliser_planning_maintenance.
  IF p_id IS NULL THEN
    INSERT INTO public.maintenance_schedules (vehicle_id, title, maintenance_type, description, interval_km, interval_days,
      last_maintenance_km, last_maintenance_date, estimated_cost, is_active, frequency_type, frequency_value)
    VALUES (n.vehicle_id, n.title, n.maintenance_type, n.description, n.interval_km, n.interval_days,
      n.last_maintenance_km, n.last_maintenance_date, n.estimated_cost, true, 'jours', 0)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('maintenance_schedules', 'maintenance', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  UPDATE public.maintenance_schedules SET
    vehicle_id = n.vehicle_id, title = n.title, maintenance_type = n.maintenance_type, description = n.description,
    interval_km = n.interval_km, interval_days = n.interval_days, last_maintenance_km = n.last_maintenance_km,
    last_maintenance_date = n.last_maintenance_date, estimated_cost = n.estimated_cost
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('maintenance_schedules', 'maintenance', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_plan_preventif(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_plan_preventif(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_plan_preventif(p_id uuid, p_actif boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.maintenance_schedules;
  n public.maintenance_schedules;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_maintenance();
  IF p_actif IS NULL THEN
    RAISE EXCEPTION 'Statut attendu : actif ou inactif' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, CASE WHEN p_actif THEN 'reactiver un planning' ELSE 'desactiver un planning' END);
  SELECT * INTO v_avant FROM public.maintenance_schedules WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.vehicule_permis(v_avant.vehicle_id) THEN
    RAISE EXCEPTION 'Planning introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  IF coalesce(v_avant.is_active, true) = p_actif THEN
    RAISE EXCEPTION 'Planning deja %', CASE WHEN p_actif THEN 'actif' ELSE 'desactive' END USING ERRCODE = '22023';
  END IF;
  UPDATE public.maintenance_schedules SET is_active = p_actif WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('maintenance_schedules', 'maintenance', p_id::text,
    CASE WHEN p_actif THEN 'reactivation' ELSE 'desactivation' END, to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_plan_preventif(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_plan_preventif(uuid, boolean, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 3. Articles de stock
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_article_stock(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.stock_items;
  n public.stock_items;
BEGIN
  PERFORM public.exiger_ecriture_stock();
  -- quantity_in_stock ne se saisit pas : il se calcule des mouvements (D-044).
  PERFORM public.champs_saisie(p_donnees, ARRAY['item_code', 'name', 'description', 'unit_of_measure', 'unit_price',
    'minimum_threshold', 'suivi']);

  IF p_id IS NULL THEN
    n := jsonb_populate_record(NULL::public.stock_items, p_donnees);
    IF nullif(btrim(coalesce(n.item_code, '')), '') IS NULL OR nullif(btrim(coalesce(n.name, '')), '') IS NULL THEN
      RAISE EXCEPTION 'Code et designation requis' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.stock_items (item_code, name, description, unit_of_measure, unit_price, minimum_threshold, suivi, active)
    VALUES (btrim(n.item_code), btrim(n.name), n.description, coalesce(nullif(btrim(n.unit_of_measure), ''), 'piece'),
      n.unit_price, coalesce(n.minimum_threshold, 0), coalesce(n.suivi, 'aucun'), true)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('stock_items', 'stock', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  SELECT * INTO v_avant FROM public.stock_items WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Article introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF v_avant.active = false THEN
    RAISE EXCEPTION 'Article archive : il ne se modifie plus' USING ERRCODE = '22023';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un article enregistre');
  n := jsonb_populate_record(v_avant, p_donnees);
  IF nullif(btrim(coalesce(n.item_code, '')), '') IS NULL OR nullif(btrim(coalesce(n.name, '')), '') IS NULL THEN
    RAISE EXCEPTION 'Code et designation requis' USING ERRCODE = '22023';
  END IF;
  -- garde_suivi_article : le suivi ne change que sans stock.
  UPDATE public.stock_items SET
    item_code = btrim(n.item_code), name = btrim(n.name), description = n.description,
    unit_of_measure = coalesce(nullif(btrim(n.unit_of_measure), ''), 'piece'), unit_price = n.unit_price,
    minimum_threshold = coalesce(n.minimum_threshold, 0), suivi = coalesce(n.suivi, 'aucun'), updated_at = now()
  WHERE id = p_id
  RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('stock_items', 'stock', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_article_stock(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_article_stock(uuid, jsonb, text) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.changer_statut_article_stock(p_id uuid, p_actif boolean, p_motif text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.stock_items;
  n public.stock_items;
  v_motif text;
BEGIN
  PERFORM public.exiger_ecriture_stock();
  IF p_actif IS NULL THEN
    RAISE EXCEPTION 'Statut attendu : actif ou archive' USING ERRCODE = '22023';
  END IF;
  v_motif := public.motif_obligatoire(p_motif, CASE WHEN p_actif THEN 'reactiver un article' ELSE 'archiver un article' END);
  SELECT * INTO v_avant FROM public.stock_items WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Article introuvable' USING ERRCODE = 'P0002';
  END IF;
  IF coalesce(v_avant.active, true) = p_actif THEN
    RAISE EXCEPTION 'Article deja %', CASE WHEN p_actif THEN 'actif' ELSE 'archive' END USING ERRCODE = '22023';
  END IF;
  IF NOT p_actif AND EXISTS (SELECT 1 FROM public.v_stock_depots d WHERE d.stock_item_id = p_id AND d.quantite <> 0) THEN
    RAISE EXCEPTION 'Article % : du stock reste en depot ; soldez-le (sortie, transfert ou inventaire) avant de l''archiver', v_avant.item_code
      USING ERRCODE = '22023';
  END IF;
  UPDATE public.stock_items SET active = p_actif, updated_at = now() WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('stock_items', 'stock', p_id::text,
    CASE WHEN p_actif THEN 'reactivation' ELSE 'archivage' END, to_jsonb(v_avant), to_jsonb(n), v_motif);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.changer_statut_article_stock(uuid, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.changer_statut_article_stock(uuid, boolean, text) TO authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 4. Depots
-- ---------------------------------------------------------------------------

CREATE OR REPLACE FUNCTION public.definir_depot(p_id uuid, p_donnees jsonb, p_motif text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_avant public.warehouses;
  n public.warehouses;
BEGIN
  PERFORM public.exiger_ecriture_stock();

  IF p_id IS NULL THEN
    PERFORM public.champs_saisie(p_donnees, ARRAY['code', 'name', 'warehouse_type', 'site_id', 'location']);
    n := jsonb_populate_record(NULL::public.warehouses, p_donnees);
    IF NOT public.site_permis(n.site_id) THEN
      RAISE EXCEPTION 'Hors perimetre : depot a creer sur un site permis' USING ERRCODE = '42501';
    END IF;
    INSERT INTO public.warehouses (code, name, warehouse_type, site_id, location, active)
    VALUES (btrim(n.code), btrim(n.name), coalesce(n.warehouse_type, 'main'), n.site_id, n.location, true)
    RETURNING * INTO n;
    PERFORM public.journaliser_referentiel('warehouses', 'stock', n.id::text, 'creation', NULL, to_jsonb(n), p_motif);
    RETURN n.id;
  END IF;

  -- Code et site figes : les mouvements et le perimetre s'y rattachent.
  PERFORM public.champs_saisie(p_donnees, ARRAY['name', 'warehouse_type', 'location']);
  SELECT * INTO v_avant FROM public.warehouses WHERE id = p_id FOR UPDATE;
  IF NOT FOUND OR NOT public.site_permis(v_avant.site_id) THEN
    RAISE EXCEPTION 'Depot introuvable ou hors de votre perimetre' USING ERRCODE = '42501';
  END IF;
  PERFORM public.motif_obligatoire(p_motif, 'modifier un depot');
  n := jsonb_populate_record(v_avant, p_donnees);
  UPDATE public.warehouses SET name = btrim(n.name), warehouse_type = n.warehouse_type, location = n.location, updated_at = now()
   WHERE id = p_id RETURNING * INTO n;
  PERFORM public.journaliser_referentiel('warehouses', 'stock', p_id::text, 'modification', to_jsonb(v_avant), to_jsonb(n), p_motif);
  RETURN p_id;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.definir_depot(uuid, jsonb, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.definir_depot(uuid, jsonb, text) TO authenticated, service_role;
