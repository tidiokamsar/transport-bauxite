-- Test D-263 (migration 20270116090000) : droits et perimetre de site des
-- saisies directes. Droit d'ecriture du module exige (carburant pour un
-- plein, maintenance pour un pointage) ; un compte rattache a un site ne
-- saisit ni sur la cuve ni sur le site d'un autre ; le site du plein vient
-- de la cuve, celui du pointage du poste ou du site choisi, jamais du site de
-- l'engin ; un valideur hors du site ne valide pas. Jeu isole, annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(10);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Jeu de donnees commun aux tests 300 a 309 ---------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000001', 'pompiste1.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000002', 'pompiste2.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000003', 'valideur.d263@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d263-0000000000a1', 'Mine D263', 'mine'),
  ('00000000-0000-4000-d263-0000000000a2', 'Port D263', 'port');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000001', 'operations_manager', 'Pompiste Un D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000002', 'operations_manager', 'Pompiste Deux D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000003', 'operations_manager', 'Valideur D263', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d263-000000000001', '00000000-0000-4000-d263-000000000002',
                                          '00000000-0000-4000-d263-000000000003']::uuid[]) u,
                             unnest(ARRAY['fuel', 'maintenance', 'vehicles']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Postes de test seuls actifs (la deduction du poste par l'heure en depend).
UPDATE public.work_shifts SET is_active = false;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, is_active) VALUES
  ('00000000-0000-4000-d263-0000000000e1', 'd263_jour', 'Jour D263', '06:00', '18:00', 92631, true),
  ('00000000-0000-4000-d263-0000000000e2', 'd263_nuit', 'Nuit D263', '18:00', '06:00', 92632, true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'TEST-D263-C1', 'Cuve D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 30000),
  ('00000000-0000-4000-d263-0000000000c2', 'TEST-D263-C2', 'Cuve port D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a2', 30000);
-- Le camion est rattache au port : le site du plein vient de la cuve.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b1', 'TEST-D263-CAM1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b2', 'TEST-D263-CHG1', 'Test', 0, 'loader', 'active', NULL);


INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000004', 'lecteur.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000005', 'port.d263@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000004', 'operations_manager', 'Lecteur D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000005', 'operations_manager', 'Agent du port D263', 'active', '00000000-0000-4000-d263-0000000000a2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d263-000000000004', 'fuel', 'lecture'),
  ('00000000-0000-4000-d263-000000000004', 'maintenance', 'lecture'),
  ('00000000-0000-4000-d263-000000000005', 'fuel', 'ecriture'),
  ('00000000-0000-4000-d263-000000000005', 'maintenance', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b4', 'TEST-D263-CHG-PORT', 'Test', 0, 'loader', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b5', 'TEST-D263-CAM-MINE', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a1');

-- 1. Droits du module ----------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-lecteur-p01', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '42501', NULL,
  'plein refuse sans ecriture carburant');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-lecteur-q01', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')$$, '42501', NULL,
  'pointage refuse sans ecriture maintenance');
RESET ROLE;

-- 2. Compte rattache au port ------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000005');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-port-p-mine', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '42501', NULL,
  'plein sur la cuve de la mine refuse a un compte du port');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-port-p-eng', '00000000-0000-4000-d263-0000000000b5', 50, 100,
  '00000000-0000-4000-d263-0000000000c2', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '42501', NULL,
  'engin hors du perimetre du compte refuse');
SELECT set_config('t.port', public.saisir_plein_terrain('d263-port-p-ok1', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  '00000000-0000-4000-d263-0000000000c2', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')::text, true);
SELECT is((current_setting('t.port')::jsonb ->> 'site_id')::uuid, '00000000-0000-4000-d263-0000000000a2'::uuid,
  'plein sur la cuve du port : fiche du port');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-port-q-mine', '00000000-0000-4000-d263-0000000000b4', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')$$, '42501', NULL,
  'pointage sur le site de la mine refuse a un compte du port');
SELECT set_config('t.portq', public.saisir_pointage_terrain('d263-port-q-ok1', '00000000-0000-4000-d263-0000000000b4', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a2', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
SELECT is((current_setting('t.portq')::jsonb ->> 'site_id')::uuid, '00000000-0000-4000-d263-0000000000a2'::uuid,
  'pointage au port : fiche du port');
RESET ROLE;

-- 3. Site deduit de l'objet, jamais du site de l'engin -------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.mine', public.saisir_pointage_terrain('d263-mine-q-ok1', '00000000-0000-4000-d263-0000000000b4', 20, 28, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e2', '2001-06-10')::text, true);
RESET ROLE;
SELECT is((SELECT site_id FROM public.fiches_terrain WHERE id = (current_setting('t.mine')::jsonb ->> 'fiche_id')::uuid),
  '00000000-0000-4000-d263-0000000000a1'::uuid, 'chargeuse rattachee au port pointee a la mine : fiche de la mine (site choisi)');

-- 4. Validation hors du site ------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000005');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.valider_fiche(%L, 'vu')$$, current_setting('t.mine')::jsonb ->> 'fiche_id'), '42501', NULL,
  'un valideur du port ne valide pas une fiche de la mine');
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v WHERE v.objet_id = (current_setting('t.mine')::jsonb ->> 'fiche_id')::uuid),
  0, 'la fiche de la mine n''apparait pas dans Mon travail du port');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
