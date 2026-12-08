-- Tests (D-217) : points de controle avant depart par type d'engin, controle saisi
-- depuis la tablette (migration 20261230110000_controle_depart_par_type). Regle D-054
-- commune au bureau et a la tablette ; porte appareil_synchroniser seule ; idempotence ;
-- depart refuse sans controle quand le reglage est actif. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(42);

CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', CASE WHEN p_jeton IS NULL THEN '{}' ELSE json_build_object('x-sigtb-jeton', p_jeton)::text END, true);
$$;
CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

DELETE FROM public.habilitations_requises;
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.settings WHERE key = 'controle_depart_exige';

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d217-000000000001', 'admin.d217@exemple.invalid'),
  ('00000000-0000-4000-d217-000000000002', 'exploitation.d217@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d217-000000000001', 'admin', 'Admin D217', 'active', NULL),
  ('00000000-0000-4000-d217-000000000002', 'operations_manager', 'Exploitation D217', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d217-0000000000a1', 'Mine D217', 'mine'),
  ('00000000-0000-4000-d217-0000000000a2', 'Port D217', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d217-0000000000b1', 'TEST-D217-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d217-0000000000a1'),
  ('00000000-0000-4000-d217-0000000000b2', 'TEST-D217-L1', 'Test', 0, 'loader', 'active', '00000000-0000-4000-d217-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d217-0000000000d1', 'Chauffeur D217', 'TEST-D217-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d217-0000000000e1', 'TEST-D217-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d217-0001', 'active', '00000000-0000-4000-d217-0000000000a1'),
  ('00000000-0000-4000-d217-0000000000e2', 'TEST-D217-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d217-0002', 'active', '00000000-0000-4000-d217-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d217-0000000000e1', '00000000-0000-4000-d217-0000000000b1', 'tablette', now() - interval '1 day', 'Test D217'),
  ('00000000-0000-4000-d217-0000000000e2', '00000000-0000-4000-d217-0000000000b2', 'tablette', now() - interval '1 day', 'Test D217');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d217-0000000000c1', '00000000-0000-4000-d217-0000000000e1', '00000000-0000-4000-d217-0000000000b1',
   '00000000-0000-4000-d217-0000000000d1', now() - interval '3 hours');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-d217-0000000000f1', 'TEST-D217-V1', current_date, '00000000-0000-4000-d217-0000000000b1',
   '00000000-0000-4000-d217-0000000000d1', '00000000-0000-4000-d217-0000000000a1', '00000000-0000-4000-d217-0000000000a2', 'ASSIGNED');

-- 1. Socle et droits -------------------------------------------------------------------------------
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'appareil_enregistrer_controle_depart' AND actif AND decision = 'D-217'),
  ARRAY['appareil'], 'liste blanche : controle par l''appareil seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_enregistrer_controle_depart(uuid, timestamptz, jsonb, numeric, text)', 'EXECUTE'),
  'enregistrement : ni anon ni authenticated en appel direct');
SELECT ok(NOT has_function_privilege('authenticated', 'public.controle_depart_creer(uuid, jsonb, uuid, uuid, timestamptz, numeric, text, uuid, text, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.controle_depart_creer(uuid, jsonb, uuid, uuid, timestamptz, numeric, text, uuid, text, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_points_controle_depart(uuid)', 'EXECUTE'),
  'regle commune et lecture interne fermees aux comptes');
SELECT ok(has_function_privilege('anon', 'public.appareil_points_controle_depart()', 'EXECUTE'),
  'lecture des points ouverte au jeton (anon)');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_enregistrer_controle_depart', 'appareil_points_controle_depart', 'controle_depart_creer',
                              'enregistrer_controle_depart', 'definir_point_controle_depart', 'appareil_listes_terrain')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 6, 'SECURITY DEFINER avec search_path vide');

-- 2. Parametrage des points par type ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_point_controle_depart(NULL, '{"libelle":"X","categorie":"autre","bloquant":true,"types_vehicule":["tipper"]}'::jsonb)$$,
  '42501', NULL, 'points : administrateur seulement');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_point_controle_depart(NULL, '{"libelle":"X","categorie":"autre","bloquant":true,"types_vehicule":["fusee"]}'::jsonb)$$,
  '22023', NULL, 'type d''engin inconnu refuse');
SELECT throws_ok($$SELECT public.definir_point_controle_depart(NULL, '{"libelle":"X","categorie":"autre","bloquant":true,"types_vehicule":"tipper"}'::jsonb)$$,
  '22023', NULL, 'types d''engin : liste exigee');
SELECT set_config('t.p_tous', public.definir_point_controle_depart(NULL, '{"libelle":"Freins D217","categorie":"freinage","bloquant":true,"ordre":1}'::jsonb)::text, true);
SELECT set_config('t.p_benne', public.definir_point_controle_depart(NULL,
  '{"libelle":"Verin de benne D217","categorie":"securite","bloquant":false,"ordre":2,"types_vehicule":["tipper","tipper","flatbed"]}'::jsonb)::text, true);
SELECT set_config('t.p_godet', public.definir_point_controle_depart(NULL,
  '{"libelle":"Dents du godet D217","categorie":"securite","bloquant":true,"ordre":3,"types_vehicule":["loader","excavator"]}'::jsonb)::text, true);
SELECT set_config('t.p_vide', public.definir_point_controle_depart(NULL,
  '{"libelle":"Extincteur D217","categorie":"securite","bloquant":false,"ordre":4,"types_vehicule":[]}'::jsonb)::text, true);
RESET ROLE;
SELECT is((SELECT types_vehicule FROM public.points_controle_depart WHERE id = current_setting('t.p_benne')::uuid),
  ARRAY['flatbed', 'tipper'], 'types enregistres sans doublon');
SELECT ok((SELECT types_vehicule IS NULL FROM public.points_controle_depart WHERE id = current_setting('t.p_vide')::uuid)
          AND (SELECT types_vehicule IS NULL FROM public.points_controle_depart WHERE id = current_setting('t.p_tous')::uuid),
  'liste vide ou absente : point applicable a tous');
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok(format($$SELECT public.definir_point_controle_depart(%L, '{"libelle":"Extincteur D217"}'::jsonb, 'Libelle confirme')$$, current_setting('t.p_vide')),
  'modification sans la cle types_vehicule');
RESET ROLE;
SELECT ok((SELECT types_vehicule IS NULL FROM public.points_controle_depart WHERE id = current_setting('t.p_vide')::uuid),
  'types conserves quand la cle est absente');
SELECT is((SELECT jsonb_array_length(public.terrain_points_controle_depart('00000000-0000-4000-d217-0000000000b1'))), 3,
  'benne : points communs et points de benne');
SELECT ok(NOT (public.terrain_points_controle_depart('00000000-0000-4000-d217-0000000000b1') @> jsonb_build_array(jsonb_build_object('id', current_setting('t.p_godet')))),
  'benne : point de godet exclu');
SELECT is((SELECT array_agg(x ->> 'libelle' ORDER BY (x ->> 'ordre')::int) FROM jsonb_array_elements(public.terrain_points_controle_depart('00000000-0000-4000-d217-0000000000b2')) x),
  ARRAY['Freins D217', 'Dents du godet D217', 'Extincteur D217'], 'chargeuse : points communs et de godet, dans l''ordre');

-- 3. Bureau : regle commune filtree par type -----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.enregistrer_controle_depart('00000000-0000-4000-d217-0000000000b1',
  jsonb_build_array(jsonb_build_object('point', %L, 'resultat', 'conforme'), jsonb_build_object('point', %L, 'resultat', 'conforme')), p_date => now())$$,
  current_setting('t.p_tous'), current_setting('t.p_vide')), '22023', NULL, 'bureau : point de benne non renseigne, refus');
SELECT set_config('t.c_bureau', public.enregistrer_controle_depart('00000000-0000-4000-d217-0000000000b2',
  jsonb_build_array(jsonb_build_object('point', current_setting('t.p_tous'), 'resultat', 'conforme'),
                    jsonb_build_object('point', current_setting('t.p_godet'), 'resultat', 'conforme'),
                    jsonb_build_object('point', current_setting('t.p_vide'), 'resultat', 'sans_objet')), p_date => now())::text, true);
RESET ROLE;
SELECT is((SELECT resultat || '|' || source || '|' || (appareil_id IS NULL)::text FROM public.controles_depart WHERE id = current_setting('t.c_bureau')::uuid),
  'conforme|bureau|true', 'bureau : chargeuse controlee sans le point de benne, source bureau');

-- 4. Tablette : lecture des points ----------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d217-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.lecture', public.appareil_points_controle_depart()::text, true);
SELECT set_config('t.listes', public.appareil_listes_terrain()::text, true);
RESET ROLE;
SELECT ok((current_setting('t.lecture')::jsonb -> 'vehicule' ->> 'type') = 'tipper'
          AND jsonb_array_length(current_setting('t.lecture')::jsonb -> 'points') = 3
          AND (current_setting('t.lecture')::jsonb ->> 'controle_depart_exige')::boolean = false,
  'lecture par jeton : points du camion de la tablette, exigence lue');
SELECT ok((current_setting('t.listes')::jsonb ?& ARRAY['serveur_le', 'vehicule', 'causes_immobilisation', 'unites_compteur', 'moments_releve',
                                                      'unites_poids', 'voyages', 'points_controle_depart', 'controle_depart_exige'])
          AND (current_setting('t.listes')::jsonb -> 'vehicule' ?& ARRAY['id', 'immatriculation'])
          AND jsonb_array_length(current_setting('t.listes')::jsonb -> 'points_controle_depart') = 3,
  'listes terrain : champs des APK 0.2.0 et 0.3.0 conserves, points ajoutes');
SELECT pg_temp.tablette(NULL);
SELECT throws_ok($$SELECT public.appareil_points_controle_depart()$$, '28000', NULL, 'lecture sans jeton : refus 28000');

-- 5. Tablette : enregistrement -----------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d217-0001');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now(), '[]'::jsonb)$$, '42501', NULL,
  'appel RPC direct par anon refuse, meme avec jeton');
RESET ROLE;
SELECT throws_ok(format($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now(),
  jsonb_build_array(jsonb_build_object('point', %L, 'resultat', 'conforme')))$$, current_setting('t.p_tous')), '22023', NULL,
  'tablette : point applicable non renseigne, refus');
SELECT throws_ok(format($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now(),
  jsonb_build_array(jsonb_build_object('point', %L, 'resultat', 'conforme'), jsonb_build_object('point', %L, 'resultat', 'conforme'),
                    jsonb_build_object('point', %L, 'resultat', 'conforme')), 'NaN'::numeric)$$,
  current_setting('t.p_tous'), current_setting('t.p_benne'), current_setting('t.p_vide')), '22023', NULL, 'compteur NaN refuse');
SELECT throws_ok($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now() + interval '1 hour', '[]'::jsonb)$$, '22023', NULL,
  'heure de capture future refusee');
SELECT pg_temp.tablette('jeton-tablette-d217-0002');
SELECT throws_ok($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now(), '[]'::jsonb)$$, 'P0001',
  'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture', 'refus sans service ouvert');

-- Reglage actif : le depart est refuse sans controle, puis tant que le controle est non conforme.
-- Horodatages ancres a midi du jour : le garde compare effectue_le et survenu_le au
-- meme jour ; now() brut rendait le test sensible au passage de minuit pendant la
-- suite complete (constate le 2026-11-28, rejeu franchissant 00:00).
SELECT set_config('t.horodatage', (CASE WHEN extract(hour from now()) = 0 AND extract(minute from now()) < 30
                    THEN now() ELSE now() - interval '30 minutes' END)::text, true);
INSERT INTO public.settings (key, value, category) VALUES ('controle_depart_exige', '{"value": "true"}', 'hse');
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.avancer_voyage('00000000-0000-4000-d217-0000000000f1', 'AT_LOADING', current_setting('t.horodatage')::timestamptz)$$, '22023',
  'Depart refuse : aucun controle avant depart du camion ce jour', 'reglage actif : depart refuse sans controle');
RESET ROLE;

SELECT pg_temp.tablette('jeton-tablette-d217-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd217-sync-1', 'fonction', 'appareil_enregistrer_controle_depart', 'capture_le', current_setting('t.horodatage')::timestamptz,
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d217-000000000c01', 'capture_le', current_setting('t.horodatage')::timestamptz,
      'compteur_km', 120345, 'note', 'Controle du matin',
      'points', jsonb_build_array(
        jsonb_build_object('point', current_setting('t.p_tous'), 'resultat', 'non_conforme', 'observation', 'Pedale molle'),
        jsonb_build_object('point', current_setting('t.p_benne'), 'resultat', 'conforme'),
        jsonb_build_object('point', current_setting('t.p_vide'), 'resultat', 'conforme'))))))::text, true);
RESET ROLE;
SELECT is(current_setting('t.sync')::jsonb -> 0 ->> 'accuse', 'accepte', 'synchronisation : controle accepte');
SELECT set_config('t.c1', current_setting('t.sync')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'controle_id', true);
SELECT is(current_setting('t.sync')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'resultat', 'non_conforme',
  'reponse : resultat calcule par le serveur (point bloquant non conforme)');
SELECT ok((SELECT source = 'tablette' AND appareil_id = '00000000-0000-4000-d217-0000000000e1' AND vehicle_id = '00000000-0000-4000-d217-0000000000b1'
             AND driver_id = '00000000-0000-4000-d217-0000000000d1' AND trip_id = '00000000-0000-4000-d217-0000000000f1'
             AND compteur_km = 120345 AND saisi_par IS NULL
             FROM public.controles_depart WHERE id = current_setting('t.c1')::uuid),
  'controle : camion, chauffeur et voyage derives par le serveur, source tablette');
SELECT is((SELECT count(*)::int FROM public.controles_depart_points WHERE controle_id = current_setting('t.c1')::uuid), 3,
  'points du controle : les seuls points applicables');
SELECT ok((SELECT type = 'controle_depart' AND statut = 'non_requise' AND gravite = 'elevee' AND source_table = 'controles_depart'
             AND source_id = current_setting('t.c1') FROM public.evenements_operationnels
            WHERE emetteur = 'appareil:00000000-0000-4000-d217-0000000000e1' AND client_id = '00000000-0000-4000-d217-000000000c01'),
  'trace terrain : evenement non_requise rattache au controle');
SELECT is(EXISTS (SELECT 1 FROM public.v_alertes_candidates a WHERE a.regle = 'controle_non_conforme' AND a.reference_id = current_setting('t.c1')::uuid),
  public.regle_alerte_en_service('controle_non_conforme'), 'non conforme : alerte candidate comme pour le bureau (regle en service)');

-- Idempotence : meme client_id, nouvelle operation de synchronisation.
SET LOCAL ROLE anon;
SELECT set_config('t.sync2', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd217-sync-2', 'fonction', 'appareil_enregistrer_controle_depart',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d217-000000000c01', 'capture_le', current_setting('t.horodatage')::timestamptz, 'points', '[]'::jsonb))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync2')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'controle_id') = current_setting('t.c1')
          AND (current_setting('t.sync2')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'deja_recu')::boolean,
  'idempotence : meme client_id, meme controle, rien de recree');
SELECT is((SELECT count(*)::int FROM public.controles_depart WHERE vehicle_id = '00000000-0000-4000-d217-0000000000b1'), 1,
  'un seul controle pour le camion');

SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.avancer_voyage('00000000-0000-4000-d217-0000000000f1', 'AT_LOADING', current_setting('t.horodatage')::timestamptz)$$, '22023',
  'Depart refuse : dernier controle avant depart non conforme', 'reglage actif : depart refuse apres controle tablette non conforme');
RESET ROLE;

-- Apres reparation : nouveau controle de la tablette, avec reserves ; le depart passe
-- apres la levee motivee du defaut bloquant (D-232, D-277).
SELECT pg_temp.tablette('jeton-tablette-d217-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.sync3', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd217-sync-3', 'fonction', 'appareil_enregistrer_controle_depart',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d217-000000000c02', 'capture_le', current_setting('t.horodatage')::timestamptz,
      'points', jsonb_build_array(
        jsonb_build_object('point', current_setting('t.p_tous'), 'resultat', 'conforme'),
        jsonb_build_object('point', current_setting('t.p_benne'), 'resultat', 'non_conforme', 'observation', 'Fuite legere'),
        jsonb_build_object('point', current_setting('t.p_vide'), 'resultat', 'conforme'))))))::text, true);
RESET ROLE;
SELECT is(current_setting('t.sync3')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'resultat', 'reserves',
  'point non bloquant non conforme : avec reserves');
-- D-277 : un point de nouveau conforme ne leve pas le defaut bloquant ouvert au
-- premier controle (D-232) ; le camion reste bloque HSE jusqu'a la levee,
-- decision motivee de la maintenance (ou de l'administrateur).
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule
            WHERE vehicle_id = '00000000-0000-4000-d217-0000000000b1' AND statut = 'ouvert' AND bloquant), 1,
  'controle avec reserves : le defaut bloquant reste ouvert (D-232)');
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.avancer_voyage('00000000-0000-4000-d217-0000000000f1', 'AT_LOADING', current_setting('t.horodatage')::timestamptz)$$, '22023',
  'Depart refuse : camion TEST-D217-C1 bloque HSE (defaut_bloquant) : reaffecter le voyage depuis le Dispatch, ou lever le blocage',
  'avant la levee : depart refuse, camion bloque HSE (D-277)');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.lever_defaut_vehicule(d.id, 'Reparation faite et verifiee', NULL) FROM public.defauts_vehicule d
                   WHERE d.vehicle_id = '00000000-0000-4000-d217-0000000000b1' AND d.statut = 'ouvert' AND d.bloquant$$,
  'levee du defaut bloquant par une decision motivee (D-232), prealable au depart (D-277)');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule
            WHERE vehicle_id = '00000000-0000-4000-d217-0000000000b1' AND statut = 'ouvert' AND bloquant), 0,
  'defaut bloquant leve');
SELECT pg_temp.se_connecter('00000000-0000-4000-d217-000000000002');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.avancer_voyage('00000000-0000-4000-d217-0000000000f1', 'AT_LOADING', current_setting('t.horodatage')::timestamptz)$$,
  'reglage actif : depart autorise apres controle avec reserves et levee du defaut bloquant');
SELECT throws_ok($$SELECT public.appareil_enregistrer_controle_depart(gen_random_uuid(), now(), '[]'::jsonb)$$, '42501', NULL,
  'appel RPC direct par un compte refuse');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
