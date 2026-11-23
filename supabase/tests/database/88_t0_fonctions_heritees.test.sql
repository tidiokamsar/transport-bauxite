-- Tests T0-02, T0-03 (D-191) : fonction de positions aleatoires fermee,
-- journal d'activite a chemin fige et auteur force. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;

SELECT plan(7);

SELECT is(to_regprocedure('public.generate_random_position_in_zone(numeric, numeric, integer)'), NULL,
  'la fonction de positions aleatoires n''est plus dans public');
SELECT ok(NOT has_function_privilege('anon', 'archive_bolt.generate_random_position_in_zone(numeric, numeric, integer)', 'EXECUTE'),
  'anon n''execute pas la fonction archivee');
SELECT ok(NOT has_function_privilege('authenticated', 'archive_bolt.generate_random_position_in_zone(numeric, numeric, integer)', 'EXECUTE'),
  'authenticated n''execute pas la fonction archivee');

SELECT ok((SELECT proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.log_user_activity(text, jsonb)'::regprocedure),
  'log_user_activity a un search_path fige');
SELECT ok(NOT has_function_privilege('anon', 'public.log_user_activity(text, jsonb)', 'EXECUTE'),
  'anon n''execute pas log_user_activity');

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b688-000000000001', 'a.t088@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b688-000000000001', 'admin', 'Admin T088', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;

SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$ SELECT public.log_user_activity('essai', '{}') $$, '42501', NULL, 'sans session : refus');

SELECT pg_temp.se_connecter('00000000-0000-4000-b688-000000000001');
SELECT public.log_user_activity('essai_t088', '{"user_id":"00000000-0000-4000-b688-0000000000ff"}');
SELECT is((SELECT user_id FROM public.user_activity_logs WHERE action = 'essai_t088'),
  '00000000-0000-4000-b688-000000000001'::uuid, 'l''auteur est celui de la session');

SELECT * FROM finish();
ROLLBACK;
