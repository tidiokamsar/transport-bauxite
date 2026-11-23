/*
  # T0-02, T0-03 : fermeture de fonctions heritees (D-191)

  1. `generate_random_position_in_zone` fabrique des positions aleatoires et
     restait executable par `anon` et `authenticated`, sans aucun appelant
     (regle 1 : aucune donnee inventee). Droits revoques, fonction deplacee
     dans `archive_bolt` (reversible, jamais supprimee).
  2. `log_user_activity` est SECURITY DEFINER sans `search_path` : chemin fige
     et table qualifiee. L'auteur reste `auth.uid()`.

  Retour arriere : `ALTER FUNCTION archive_bolt.generate_random_position_in_zone
  (numeric, numeric, integer) SET SCHEMA public` puis GRANT d'origine.
*/
CREATE SCHEMA IF NOT EXISTS archive_bolt;

DO $$
BEGIN
  IF to_regprocedure('public.generate_random_position_in_zone(numeric, numeric, integer)') IS NOT NULL THEN
    REVOKE ALL ON FUNCTION public.generate_random_position_in_zone(numeric, numeric, integer)
      FROM PUBLIC, anon, authenticated, service_role;
    ALTER FUNCTION public.generate_random_position_in_zone(numeric, numeric, integer) SET SCHEMA archive_bolt;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.log_user_activity(p_action text, p_details jsonb DEFAULT '{}'::jsonb)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Session requise' USING ERRCODE = '42501';
  END IF;
  INSERT INTO public.user_activity_logs (user_id, action, details, created_at)
  VALUES (auth.uid(), p_action, coalesce(p_details, '{}'::jsonb), now());
END;
$$;
REVOKE EXECUTE ON FUNCTION public.log_user_activity(text, jsonb) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.log_user_activity(text, jsonb) TO authenticated;
