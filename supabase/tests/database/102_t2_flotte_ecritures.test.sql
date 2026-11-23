-- Tests T2-05, T2-06 (D-195 proposee) : engins, chauffeurs et habilitations
-- par fonctions serveur. Droit refuse, perimetre de site, statut motive,
-- journal ecrit. Tout est annule.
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

SELECT plan(17);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b102-0000000000a1', 'Mine T102', 'mine'),
  ('00000000-0000-4000-b102-0000000000a2', 'Port T102', 'port');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b102-000000000001', 'flotte.t102@exemple.invalid'),
  ('00000000-0000-4000-b102-000000000002', 'comptable.t102@exemple.invalid');
-- Responsable de flotte borne au site A.
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b102-000000000001', 'fleet_manager', 'Flotte T102', 'active', '00000000-0000-4000-b102-0000000000a1'),
  ('00000000-0000-4000-b102-000000000002', 'accountant', 'Comptable T102', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- Engin et chauffeur du site B (hors perimetre du responsable).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b102-0000000000e2', 'T102-B', 'Camion', 40, 'tipper', '00000000-0000-4000-b102-0000000000a2');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-b102-0000000000c2', 'Chauffeur B', 'P-B', 'C', '2030-01-01', '2001-01-01', '00000000-0000-4000-b102-0000000000a2');

SELECT ok(NOT has_function_privilege('anon', 'public.definir_vehicule(uuid, jsonb, text)', 'execute'),
  'anon n''execute pas definir_vehicule');

-- Droit refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-b102-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_chauffeur(NULL, '{"name":"X","license_number":"P","license_category":"C","license_expiry":"2030-01-01","hire_date":"2001-01-01"}'::jsonb) $$,
  '42501', NULL, 'sans ecriture chauffeurs : creation refusee');
RESET ROLE;

-- Engins : perimetre et journal.
SELECT pg_temp.se_connecter('00000000-0000-4000-b102-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE e102 AS SELECT public.definir_vehicule(NULL,
  '{"registration":"T102-A","brand_model":"Camion","capacity_tonnes":40,"vehicle_type":"tipper","site_id":"00000000-0000-4000-b102-0000000000a1"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_vehicule(NULL, '{"registration":"T102-X","brand_model":"Camion","capacity_tonnes":40,"vehicle_type":"tipper","site_id":"00000000-0000-4000-b102-0000000000a2"}'::jsonb) $$,
  '42501', NULL, 'profil borne : creation sur un autre site refusee');
SELECT throws_ok($$ SELECT public.definir_vehicule('00000000-0000-4000-b102-0000000000e2', '{"brand_model":"Autre"}'::jsonb) $$,
  '42501', NULL, 'profil borne : engin d''un autre site non modifiable');
SELECT throws_ok($$ SELECT public.definir_vehicule((SELECT id FROM e102), '{"site_id":"00000000-0000-4000-b102-0000000000a2"}'::jsonb) $$,
  '42501', NULL, 'profil borne : transfert vers un site non permis refuse');
SELECT throws_ok($$ SELECT public.definir_vehicule((SELECT id FROM e102), '{"status":"sold"}'::jsonb) $$,
  '42501', NULL, 'statut d''engin non saisissable (actions dediees)');
SELECT lives_ok($$ SELECT public.definir_vehicule((SELECT id FROM e102), '{"brand_model":"Camion benne"}'::jsonb) $$,
  'modification sur son site');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.journal_flotte WHERE vehicle_id = (SELECT id FROM e102)
            AND action IN ('creation', 'modification')), 2, 'creation et modification au journal de la flotte');

-- Chauffeurs : statut motive.
SELECT pg_temp.se_connecter('00000000-0000-4000-b102-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c102 AS SELECT public.definir_chauffeur(NULL,
  '{"name":"Chauffeur A","license_number":"P-A","license_category":"C","license_expiry":"2030-01-01","hire_date":"2001-01-01","site_id":"00000000-0000-4000-b102-0000000000a1"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_chauffeur((SELECT id FROM c102), '{"status":"suspended"}'::jsonb) $$,
  '42501', NULL, 'statut par la fiche refuse : action dediee');
SELECT throws_ok($$ SELECT public.changer_statut_chauffeur((SELECT id FROM c102), 'suspended', NULL) $$,
  '22023', NULL, 'suspension sans motif refusee');
SELECT lives_ok($$ SELECT public.changer_statut_chauffeur((SELECT id FROM c102), 'suspended', 'Permis retire') $$,
  'suspension motivee');
SELECT throws_ok($$ SELECT public.changer_statut_chauffeur('00000000-0000-4000-b102-0000000000c2', 'suspended', 'x') $$,
  '42501', NULL, 'chauffeur d''un autre site hors perimetre');

-- Habilitations : revocation motivee, exigence reservee a l'administrateur.
CREATE TEMP TABLE h102 AS SELECT public.definir_habilitation_chauffeur(jsonb_build_object(
  'driver_id', (SELECT id FROM c102), 'type', 'visite_medicale', 'libelle', 'Aptitude 2001', 'delivre_le', '2001-01-01')) AS id;
SELECT throws_ok($$ SELECT public.revoquer_habilitation_chauffeur((SELECT id FROM h102), ' ') $$,
  '22023', NULL, 'revocation sans motif refusee');
SELECT lives_ok($$ SELECT public.revoquer_habilitation_chauffeur((SELECT id FROM h102), 'Inaptitude') $$,
  'revocation motivee');
SELECT throws_ok($$ SELECT public.definir_habilitation_requise('acces_site', true, NULL) $$,
  '42501', NULL, 'exigence du dispatch reservee a l''administrateur');
RESET ROLE;

SELECT is((SELECT motif FROM public.journal_referentiels WHERE table_cible = 'drivers' AND ligne_id = (SELECT id FROM c102)::text
            AND operation = 'statut'), 'Permis retire', 'motif du statut au journal commun');
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'habilitations_chauffeur'
            AND ligne_id = (SELECT id FROM h102)::text), 2, 'saisie et revocation de l''habilitation au journal');

SELECT * FROM finish();
ROLLBACK;
