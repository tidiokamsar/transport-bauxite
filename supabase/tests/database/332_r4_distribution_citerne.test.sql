-- Tests R4 du recentrage (kit 07, migration 20270120100000_r4_distribution_aires) :
-- distribution par la citerne mobile. La citerne doit etre stationnee dans une
-- aire de distribution autorisee et en service ; un engin immobilise, bloque HSE
-- ou charge est refuse, sauf derogation HSE autorisee par un AUTRE compte
-- habilite hse avec motif. Jeu isole ; fuseau UTC ; tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(10);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000332a01', 'Site R4 distribution (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000332e01', 'test_r4_dist', 'Shift dist R4', '06:00', '18:00', 332);
INSERT INTO public.infrastructures_site (id, site_id, code, libelle, type, statut, aire_distribution) VALUES
  ('00000000-0000-4000-9000-000000332901', '00000000-0000-4000-9000-000000332a01', 'AIRE-DIST', 'Aire de distribution R4', 'station_carburant', 'en_service', true),
  ('00000000-0000-4000-9000-000000332902', '00000000-0000-4000-9000-000000332a01', 'AIRE-SUSP', 'Aire suspendue R4', 'station_carburant', 'suspendue', true);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000332b01', 'TEST-D4-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332b02', 'TEST-D4-B02', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332b03', 'TEST-D4-CIT', 'Citerne dist R4', 0, 'tanker', 'active', '00000000-0000-4000-9000-000000332a01');
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, vehicle_id) VALUES
  ('00000000-0000-4000-9000-000000332c01', 'TEST-D4-CIT', 'Citerne mobile dist R4', 'citerne_mobile',
   '00000000-0000-4000-9000-000000332a01', 8000, '00000000-0000-4000-9000-000000332b03');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'fuel.d4@exemple.invalid'),
  ('00000000-0000-4000-9000-000000332d02', 'hse.d4@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'logistician', 'Pompiste R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332d02', 'operations_manager', 'Agent HSE R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'fuel', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d02', 'hse', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000332f01', 'Chauffeur R4 dist', 'TEST-D4-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000332a01');
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description, statut, declare_par) VALUES
  ('00000000-0000-4000-9000-000000332b02', now() - interval '2 hours', 'panne', 'loueur',
   'Immobilisation de test distribution', 'ouverte', '00000000-0000-4000-9000-000000332d01');

-- Fiche carburant saisissable du quart (distribution par la citerne).
INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, stockage_id, agent, etat, version)
VALUES ('TEST-D4-FC-1', 'carburant', current_date, '00000000-0000-4000-9000-000000332a01',
        '00000000-0000-4000-9000-000000332e01', '00000000-0000-4000-9000-000000332c01',
        'Pompiste R4', 'a_saisir', 1);

-- 1. Stationner hors d'une aire en service : refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332902', now() - interval '1 hour')$$,
  '22023', NULL, 'stationnement dans une aire suspendue : refuse');
SELECT lives_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332901', now() - interval '1 hour')$$,
  'citerne stationnee dans l''aire de distribution autorisee');

-- 2. Distribution d'un litre a l'engin sain : acceptee.
SELECT lives_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 1,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b01',
                     'driver_id', '00000000-0000-4000-9000-000000332f01',
                     'distribue_le', now(), 'litres', 120, 'compteur_km', 120000,
                     'index_pompe_debut', 1000, 'index_pompe_fin', 1120,
                     'destinataire_confirme', true, 'destinataire_nom', 'Chauffeur R4 dist'))$$,
  'distribution dans l''aire autorisee : acceptee');

-- 3-4. Engin immobilise : refuse sans derogation, refuse si la derogation est le saisisseur.
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 2,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b02',
                     'distribue_le', now(), 'litres', 80, 'compteur_km', 121500))$$,
  '22023', NULL, 'engin immobilise sans derogation : refuse');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 2,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b02',
                     'distribue_le', now(), 'litres', 80, 'compteur_km', 121500,
                     'derogation_hse_par', '00000000-0000-4000-9000-000000332d01',
                     'derogation_hse_motif', 'Auto-derogation interdite'))$$,
  '22023', NULL, 'derogation par le saisisseur lui-meme : refuse');

-- 5. Derogation HSE legitime (autre compte habilite, motif compris) : acceptee.
SELECT lives_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 2,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b02',
                     'distribue_le', now(), 'litres', 80, 'compteur_km', 121500,
                     'derogation_hse_par', '00000000-0000-4000-9000-000000332d02',
                     'derogation_hse_motif', 'Repli autorise par l''HSE : plein avant remorquage securise'))$$,
  'derogation HSE legitime : distribution acceptee');

-- 6-7. Derogation par un compte sans le droit hse, ou sans motif : refusees.
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 3,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b02',
                     'distribue_le', now(), 'litres', 50, 'compteur_km', 122000,
                     'derogation_hse_par', '00000000-0000-4000-9000-000000332d01',
                     'derogation_hse_motif', 'Le pompiste ne decide pas de la HSE'))$$,
  '22023', NULL, 'derogation par un compte sans droit hse : refusee');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 3,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b02',
                     'distribue_le', now(), 'litres', 50, 'compteur_km', 122000,
                     'derogation_hse_par', '00000000-0000-4000-9000-000000332d02'))$$,
  '22023', NULL, 'derogation sans motif : refusee');

-- 8. Citerne sortant de l'aire : la distribution suivante est refusee.
UPDATE public.positions_citerne SET jusqu_a = now() WHERE stockage_id = '00000000-0000-4000-9000-000000332c01' AND jusqu_a IS NULL;
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 4,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b01',
                     'distribue_le', now(), 'litres', 60))$$,
  '22023', NULL, 'distribution apres sortie de l''aire : refusee');

-- 9. RLS : la position de la citerne n'est lisible qu'avec le droit fuel.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332f01');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.positions_citerne), 0,
  'sans droit fuel : aucune position de citerne lisible');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
