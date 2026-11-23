/*
  # T0-11 : fonctions de `public` fermees aux appels sans compte (D-191)

  Constat sur base rejouee le 2026-11-23 : 98 fonctions de `public` etaient
  executables par `anon` (droit herite de PUBLIC ou accorde par la base de
  reference Bolt), dont 26 SECURITY DEFINER. Aucune politique RLS ne vise
  `anon` : seules les fonctions d'appareil a jeton (D-152, D-156, D-159) et
  les gardes lues par les politiques du stockage doivent rester appelables
  sans session.

  Pour chaque autre fonction : le droit de `authenticated` et de
  `service_role` est d'abord rendu explicite s'il existait (aucun ecran ne
  perd un acces), puis PUBLIC et `anon` sont revoques. Idempotent.

  Deux fonctions SECURITY DEFINER sans chemin fige recoivent un `search_path`.

  Retour arriere : `GRANT EXECUTE ON FUNCTION <f> TO anon` au cas par cas.
*/
DO $$
DECLARE r record;
BEGIN
  FOR r IN
    SELECT p.oid::regprocedure AS f,
           has_function_privilege('authenticated', p.oid, 'EXECUTE') AS auth,
           has_function_privilege('service_role', p.oid, 'EXECUTE') AS svc
      FROM pg_proc p
     WHERE p.pronamespace = 'public'::regnamespace
       AND p.prokind IN ('f', 'p')
       AND has_function_privilege('anon', p.oid, 'EXECUTE')
       AND p.proname NOT LIKE 'appareil\_%'
       AND p.proname NOT IN ('declarer_arrivee', 'declarer_evenement_terrain', 'declarer_pause',
                             'is_admin', 'has_module_write',
                             'piece_stockage_depot_permis', 'piece_stockage_lecture_permis')
       AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
  LOOP
    IF r.auth THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated', r.f); END IF;
    IF r.svc THEN EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO service_role', r.f); END IF;
    EXECUTE format('REVOKE EXECUTE ON FUNCTION %s FROM PUBLIC, anon', r.f);
  END LOOP;
END $$;

ALTER FUNCTION public.is_authenticated() SET search_path = '';

DO $$
BEGIN
  IF to_regprocedure('public.update_user_password(uuid, text)') IS NOT NULL THEN
    -- crypt et gen_salt vivent dans le schema extensions.
    ALTER FUNCTION public.update_user_password(uuid, text) SET search_path = extensions;
    REVOKE EXECUTE ON FUNCTION public.update_user_password(uuid, text) FROM PUBLIC, anon, authenticated;
  END IF;
END $$;
