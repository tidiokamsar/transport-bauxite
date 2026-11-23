-- Tests T2-04 (D-195 proposee) : distances de reference par fonctions
-- serveur. Droit refuse, desactivation motivee, journal ecrit, une seule
-- distance active par trajet. Tout est annule.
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

SELECT plan(10);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b101-000000000001', 'contrats.t101@exemple.invalid'),
  ('00000000-0000-4000-b101-000000000002', 'comptable.t101@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b101-000000000001', 'contract_manager', 'Contrats T101', 'active'),
  ('00000000-0000-4000-b101-000000000002', 'accountant', 'Comptable T101', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b101-0000000000a1', 'Mine T101', 'mine'),
  ('00000000-0000-4000-b101-0000000000a2', 'Port T101', 'port');

SELECT ok(NOT has_function_privilege('anon', 'public.definir_distance_reference(jsonb)', 'execute'),
  'anon n''execute pas definir_distance_reference');

-- Droit refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-b101-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_distance_reference('{"site_depart_id":"00000000-0000-4000-b101-0000000000a1","site_arrivee_id":"00000000-0000-4000-b101-0000000000a2","distance_km":42,"source":"Mesure"}'::jsonb) $$,
  '42501', NULL, 'sans ecriture contrats : distance refusee');
RESET ROLE;

-- Creation journalisee.
SELECT pg_temp.se_connecter('00000000-0000-4000-b101-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d101 AS SELECT public.definir_distance_reference(
  '{"site_depart_id":"00000000-0000-4000-b101-0000000000a1","site_arrivee_id":"00000000-0000-4000-b101-0000000000a2","distance_km":42.5,"source":"Mesure GPS"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_distance_reference('{"site_depart_id":"00000000-0000-4000-b101-0000000000a1","site_arrivee_id":"00000000-0000-4000-b101-0000000000a2","distance_km":40,"source":"Contrat"}'::jsonb) $$,
  '23505', NULL, 'une seule distance active par trajet');
SELECT throws_ok($$ SELECT public.definir_distance_reference('{"site_depart_id":"00000000-0000-4000-b101-0000000000a2","site_arrivee_id":"00000000-0000-4000-b101-0000000000a1","distance_km":40,"source":"Contrat","actif":false}'::jsonb) $$,
  '42501', NULL, 'champ actif non saisissable');
SELECT throws_ok($$ SELECT public.desactiver_distance_reference((SELECT id FROM d101), '') $$,
  '22023', NULL, 'desactivation sans motif refusee');
SELECT lives_ok($$ SELECT public.desactiver_distance_reference((SELECT id FROM d101), 'Nouvelle piste') $$,
  'desactivation motivee');
SELECT throws_ok($$ SELECT public.desactiver_distance_reference((SELECT id FROM d101), 'Encore') $$,
  '22023', NULL, 'deja desactivee');
RESET ROLE;

SELECT is((SELECT actif FROM public.distances_reference WHERE id = (SELECT id FROM d101)), false, 'distance desactivee');
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'distances_reference'
            AND ligne_id = (SELECT id FROM d101)::text AND auteur = '00000000-0000-4000-b101-000000000001'), 2,
  'creation et desactivation au journal, auteur renseigne');
SELECT is((SELECT motif FROM public.journal_referentiels WHERE table_cible = 'distances_reference'
            AND ligne_id = (SELECT id FROM d101)::text AND operation = 'desactivation'), 'Nouvelle piste',
  'motif de la desactivation au journal');

SELECT * FROM finish();
ROLLBACK;
