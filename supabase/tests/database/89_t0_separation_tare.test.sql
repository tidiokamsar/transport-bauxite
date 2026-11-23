-- Tests T0-04 (D-191) : une tare ne peut pas etre validee par la personne
-- qui l'a proposee. Tout est annule.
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

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b689-000000000001', 'a1.t089@exemple.invalid'),
  ('00000000-0000-4000-b689-000000000002', 'a2.t089@exemple.invalid'),
  ('00000000-0000-4000-b689-000000000003', 'parc.t089@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b689-000000000001', 'admin', 'Admin A', 'active', NULL),
  ('00000000-0000-4000-b689-000000000002', 'admin', 'Admin B', 'active', NULL),
  ('00000000-0000-4000-b689-000000000003', 'fleet_manager', 'Chef de parc', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b689-0000000000a1', 'Site T089', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b689-0000000000b1', 'TEST-T089-1', 'Test', 40, 'tipper', '00000000-0000-4000-b689-0000000000a1'),
  ('00000000-0000-4000-b689-0000000000b2', 'TEST-T089-2', 'Test', 40, 'tipper', '00000000-0000-4000-b689-0000000000a1');

-- L'administrateur A propose, A ne peut pas valider, B valide.
SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000001');
CREATE TEMP TABLE t089 AS
  SELECT public.proposer_tare('00000000-0000-4000-b689-0000000000b1', 18, NULL, NULL, 'Pesee a vide') AS id;
SELECT throws_ok($$ SELECT public.valider_tare((SELECT id FROM t089), 'Validation par le proposant') $$,
  '42501', 'Separation des taches : la tare doit etre validee par une autre personne que celle qui l''a proposee',
  'le proposant ne valide pas sa propre tare');
SELECT is((SELECT statut FROM public.tare_references WHERE id = (SELECT id FROM t089)), 'proposee',
  'la proposition reste en attente');

SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000002');
SELECT lives_ok($$ SELECT public.valider_tare((SELECT id FROM t089), 'Validation par un second administrateur') $$,
  'un autre administrateur valide');
SELECT is((SELECT valide_par FROM public.tare_references WHERE id = (SELECT id FROM t089)),
  '00000000-0000-4000-b689-000000000002'::uuid, 'le validateur est journalise');
SELECT is((SELECT count(*)::int FROM public.journal_tare WHERE reference_id = (SELECT id FROM t089) AND action = 'validation'),
  1, 'une ligne de validation au journal');

-- Delegation (D-064) : un delegue qui detient le droit en propre agit en son
-- nom. Seul un administrateur valide une tare et tout administrateur detient
-- le droit flotte en propre : la delegation ne change rien, seule compte la
-- personne qui a propose.
INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b689-000000000004', 'a3.t089@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b689-000000000004', 'admin', 'Admin C', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000004');
CREATE TEMP TABLE t089c AS
  SELECT public.proposer_tare('00000000-0000-4000-b689-0000000000b1', 18.2, NULL, NULL, 'Nouvelle pesee a vide') AS id;
INSERT INTO public.delegations_droits (delegant, delegue, module, niveau, debut, fin, motif)
VALUES ('00000000-0000-4000-b689-000000000004', '00000000-0000-4000-b689-000000000001', 'vehicles', 'ecriture',
        now() - interval '1 day', now() + interval '1 day', 'Interim T089');
SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000001');
SELECT lives_ok($$ SELECT public.valider_tare((SELECT id FROM t089c), 'Validation par un administrateur delegue') $$,
  'administrateur delegue mais titulaire du droit en propre : valide (D-064)');

-- Parcours nominal : le chef de parc propose, l'administrateur valide.
SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000003');
CREATE TEMP TABLE t089b AS
  SELECT public.proposer_tare('00000000-0000-4000-b689-0000000000b2', 17.5, NULL, NULL, 'Pesee a vide') AS id;
SELECT pg_temp.se_connecter('00000000-0000-4000-b689-000000000001');
SELECT lives_ok($$ SELECT public.valider_tare((SELECT id FROM t089b), 'Validation administrateur') $$,
  'proposition du chef de parc validee par l''administrateur');

SELECT * FROM finish();
ROLLBACK;
