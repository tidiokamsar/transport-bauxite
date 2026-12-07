/*
  R0 remediation: keep row-level site/module visibility on vehicles, but stop
  granting every authenticated profile direct SELECT on sensitive fleet
  columns. Column grants are global to the Postgres role, so sensitive values
  are exposed through a module-checked server function for fleet readers only.
  The legacy columns remain intact for rollback and trusted server functions.
*/

REVOKE SELECT ON TABLE public.vehicles FROM anon, authenticated;

DO $$
DECLARE
  v_colonnes text;
BEGIN
  SELECT string_agg(format('%I', a.attname), ', ' ORDER BY a.attnum)
    INTO v_colonnes
    FROM pg_attribute a
   WHERE a.attrelid = 'public.vehicles'::regclass
     AND a.attnum > 0 AND NOT a.attisdropped
     AND a.attname NOT IN ('chassis_number', 'gps_device_id', 'gps_device_active', 'purchase_cost', 'current_value');
  IF v_colonnes IS NULL THEN
    RAISE EXCEPTION 'Aucune colonne autorisee trouvee sur public.vehicles';
  END IF;
  EXECUTE format('GRANT SELECT (%s) ON TABLE public.vehicles TO authenticated', v_colonnes);
END;
$$;

-- Le registre invoker ne porte plus la valeur confidentielle. La colonne
-- conserve son nom pour compatibilite API et retourne NULL ; l'ecran Parc la
-- charge via vehicule_champs_confidentiels, qui verifie le droit cote serveur.
CREATE OR REPLACE VIEW public.v_vehicules WITH (security_invoker = true) AS
SELECT v.id, v.registration, v.brand_model, v.year, v.vehicle_type, v.capacity_tonnes, NULL::text AS chassis_number, v.site_id,
       v.status, v.insurance_expiry, v.technical_inspection_expiry,
       v.propriete, v.proprietaire, v.exploitant, v.transporteur, v.contrat_id,
       public.reference_contrat_flotte(v.contrat_id) AS contrat_reference,
       v.statut_admin, v.statut_admin_depuis, v.statut_admin_motif,
       m.reference AS voyage_en_cours,
       CASE WHEN v.statut_admin = 'reforme' OR v.status::text = 'sold' THEN 'reforme'
            WHEN v.statut_admin = 'suspendu' THEN 'suspendu'
            WHEN v.status::text = 'immobilized' THEN 'immobilise'
            WHEN v.status::text = 'maintenance' THEN 'en_maintenance'
            WHEN m.reference IS NOT NULL THEN 'en_mission'
            ELSE 'disponible' END AS statut_operationnel
  FROM public.vehicles v
  LEFT JOIN LATERAL (SELECT public.voyage_en_cours_vehicule(v.id) AS reference) m ON true;

CREATE OR REPLACE FUNCTION public.vehicule_champs_confidentiels(p_vehicle uuid)
RETURNS TABLE (
  chassis_number text,
  gps_device_id text,
  gps_device_active boolean,
  purchase_cost numeric,
  current_value numeric
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
  SELECT v.chassis_number, v.gps_device_id, v.gps_device_active, v.purchase_cost, v.current_value
    FROM public.vehicles v
   WHERE v.id = p_vehicle
     AND (public.has_module_view('vehicles') OR public.is_admin())
     AND public.site_permis(v.site_id);
$$;
REVOKE ALL ON FUNCTION public.vehicule_champs_confidentiels(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.vehicule_champs_confidentiels(uuid) TO authenticated;
COMMENT ON FUNCTION public.vehicule_champs_confidentiels(uuid) IS
  'R0 remediation : donnees sensibles de flotte, seulement au lecteur du module vehicles ou a l''administrateur actif, dans le perimetre du site. Le role PostgREST authenticated ne dispose pas du SELECT direct sur ces colonnes.';
