-- D-276. La table du parc reste accessible par le droit Flotte.
DROP POLICY IF EXISTS lecture_contrats_finance ON public.vehicles;

-- Projection des colonnes employées par les calculs sous RLS. Les fonctions
-- de calcul ont un propriétaire sans BYPASSRLS pour leurs autres jointures.
CREATE SCHEMA IF NOT EXISTS sigtb_calcul;
REVOKE ALL ON SCHEMA sigtb_calcul FROM PUBLIC;
DO $$
BEGIN
  IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'sigtb_lecteur_calcul') THEN
    CREATE ROLE sigtb_lecteur_calcul NOLOGIN INHERIT NOSUPERUSER NOBYPASSRLS IN ROLE authenticated;
  END IF;
  IF EXISTS (SELECT FROM pg_roles WHERE rolname='sigtb_lecteur_calcul' AND (rolcanlogin OR rolsuper OR rolbypassrls))
     OR pg_has_role('authenticated','sigtb_lecteur_calcul','MEMBER') THEN
    RAISE EXCEPTION 'Role de calcul incompatible';
  END IF;
END $$;
REVOKE USAGE ON SCHEMA sigtb_calcul FROM authenticated;
GRANT USAGE ON SCHEMA sigtb_calcul TO sigtb_lecteur_calcul, service_role;
CREATE OR REPLACE VIEW sigtb_calcul.engins WITH (security_barrier=true) AS
SELECT v.id, v.registration, v.site_id, v.vehicle_type, v.status,
       CASE WHEN public.has_module_view('contracts') OR public.has_module_view('vehicles') OR public.is_admin()
            THEN v.capacity_tonnes END AS capacity_tonnes,
       CASE WHEN public.has_module_view('contracts') OR public.has_module_view('vehicles') OR public.is_admin()
            THEN v.contrat_id END AS contrat_id
FROM public.vehicles v
WHERE public.site_permis(v.site_id)
  AND (public.has_module_view('contracts') OR public.has_module_view('invoices')
       OR public.has_module_view('costs') OR public.has_module_view('vehicles') OR public.is_admin());

CREATE OR REPLACE VIEW public.engins_contrats_finance WITH (security_barrier=true) AS
SELECT id, registration FROM sigtb_calcul.engins;
REVOKE ALL ON public.engins_contrats_finance FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.engins_contrats_finance TO authenticated, service_role;
REVOKE ALL ON sigtb_calcul.engins FROM PUBLIC, anon, authenticated;
GRANT SELECT ON sigtb_calcul.engins TO sigtb_lecteur_calcul, service_role;

-- Relation PostgREST pour la dépense, bornée au même répertoire.
CREATE OR REPLACE FUNCTION public.engin_du_cout(public.costs)
RETURNS SETOF public.engins_contrats_finance ROWS 1 LANGUAGE sql STABLE SECURITY INVOKER
SET search_path = '' AS $$ SELECT e.* FROM public.engins_contrats_finance e WHERE e.id = $1.vehicle_id $$;
REVOKE ALL ON FUNCTION public.engin_du_cout(public.costs) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.engin_du_cout(public.costs) TO authenticated, service_role;

ALTER POLICY lecture ON public.releves_compteur USING (
  (public.has_module_view('trips') OR public.has_module_view('contracts'))
  AND EXISTS (SELECT 1 FROM public.engins_contrats_finance v WHERE v.id = releves_compteur.vehicle_id)
);

-- Conserver les définitions et privilèges existants. Changer exclusivement
-- la relation de lecture des engins dans les cinq calculs concernés.
DO $$
DECLARE cible regprocedure; definition text;
BEGIN
  FOREACH cible IN ARRAY ARRAY[
    'public.fiabilite_engins(timestamptz,timestamptz)'::regprocedure,
    'public.realise_engagements(date,date)'::regprocedure,
    'public.mesures_loueur(uuid,date,date)'::regprocedure,
    'public.mes_validations()'::regprocedure,
    'public.disponibilite_engins(date,date,uuid)'::regprocedure]
  LOOP
    definition := pg_get_functiondef(cible);
    IF position('public.vehicles v' in definition) > 0 THEN
      EXECUTE replace(definition, 'public.vehicles v', 'sigtb_calcul.engins v');
    ELSIF position('sigtb_calcul.engins v' in definition) = 0 THEN
      RAISE EXCEPTION 'Jointure engins inattendue dans %', cible;
    END IF;
    -- Ce propriétaire hérite des permissions authenticated et reste soumis
    -- aux politiques RLS avec le JWT du demandeur sur les autres tables.
    EXECUTE format('ALTER FUNCTION %s SECURITY DEFINER', cible);
    EXECUTE format('ALTER FUNCTION %s OWNER TO sigtb_lecteur_calcul', cible);
  END LOOP;
END $$;
