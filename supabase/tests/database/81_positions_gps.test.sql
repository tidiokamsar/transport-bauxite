-- Tests (D-156) : positions GPS et service de geolocalisation (migration
-- 20261203090000_positions_gps). PostGIS, droits, code chauffeur (contrat
-- 3.7), politique D-151, reception par lot et accuse, qualification,
-- idempotence, vue des dernieres positions et lecture D-151, boitier
-- (ingest_gps_data), fermeture, limitation des essais, purge. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(48);

-- Regle D-151 testee note exigee (D-212 la rend facultative en production).
INSERT INTO public.settings (key, value) VALUES ('geoloc_note_exigee', '{"value": "true"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', CASE WHEN p_jeton IS NULL THEN '{}' ELSE json_build_object('x-sigtb-jeton', p_jeton)::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d156-000000000001', 'chef.d156@exemple.invalid'),
  ('00000000-0000-4000-d156-000000000002', 'directeur.d156@exemple.invalid'),
  ('00000000-0000-4000-d156-000000000003', 'parc.d156@exemple.invalid'),
  ('00000000-0000-4000-d156-000000000004', 'exploitation.s2.d156@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d156-0000000000a1', 'Mine S1 D156', 'mine'),
  ('00000000-0000-4000-d156-0000000000a2', 'Mine S2 D156', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d156-000000000001', 'operations_manager', 'Chef D156', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-000000000002', 'director', 'Directeur D156', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-000000000003', 'fleet_manager', 'Parc D156', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-000000000004', 'operations_manager', 'Exploitation S2 D156', 'active', '00000000-0000-4000-d156-0000000000a2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d156-000000000001', 'drivers', 'ecriture'),
  ('00000000-0000-4000-d156-000000000003', 'drivers', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d156-0000000000b1', 'TEST-D156-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-0000000000b2', 'TEST-D156-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-0000000000b3', 'TEST-D156-C3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d156-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-d156-0000000000d1', 'Chauffeur Un D156', 'TEST-D156-P1', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-0000000000d2', 'Chauffeur Deux D156', 'TEST-D156-P2', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d156-0000000000a1');
-- Tablette sur C1, boitiers sur C2 (en poste) et C3 (hors poste).
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d156-0000000000e1', 'TEST-D156-TAB', 'telematic_unit', 'tablette', 'jeton-tablette-d156-0001', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-0000000000e2', 'TEST-D156-BOX2', 'gps_tracker', 'boitier_gps', 'jeton-boitier-d156-0002', 'active', '00000000-0000-4000-d156-0000000000a1'),
  ('00000000-0000-4000-d156-0000000000e3', 'TEST-D156-BOX3', 'gps_tracker', 'boitier_gps', 'jeton-boitier-d156-0003', 'active', '00000000-0000-4000-d156-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d156-0000000000e1', '00000000-0000-4000-d156-0000000000b1', 'tablette', now() - interval '1 day', 'Test D156'),
  ('00000000-0000-4000-d156-0000000000e2', '00000000-0000-4000-d156-0000000000b2', 'boitier_gps', now() - interval '1 day', 'Test D156'),
  ('00000000-0000-4000-d156-0000000000e3', '00000000-0000-4000-d156-0000000000b3', 'boitier_gps', now() - interval '1 day', 'Test D156');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d156-0000000000f1', 'test_d156', 'Poste D156', '00:00', '23:59', 99);
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut, ouvert_le) VALUES
  ('00000000-0000-4000-d156-0000000000f2', (now() AT TIME ZONE 'Africa/Conakry')::date, '00000000-0000-4000-d156-0000000000f1',
   '00000000-0000-4000-d156-0000000000a1', 'ouvert', now() - interval '3 hours');
INSERT INTO public.postes_equipe (poste_id, driver_id, vehicle_id) VALUES
  ('00000000-0000-4000-d156-0000000000f2', '00000000-0000-4000-d156-0000000000d1', '00000000-0000-4000-d156-0000000000b1'),
  ('00000000-0000-4000-d156-0000000000f2', NULL, '00000000-0000-4000-d156-0000000000b2');

-- 1. Socle ---------------------------------------------------------------------------
SELECT is((SELECT extnamespace::regnamespace::text FROM pg_extension WHERE extname = 'postgis'), 'extensions', 'PostGIS active dans le schema extensions');
SELECT ok((SELECT atttypid = 'extensions.geometry'::regtype AND format_type(atttypid, atttypmod) LIKE '%geometry(Point,4326)'
             FROM pg_attribute WHERE attrelid = 'public.positions_gps'::regclass AND attname = 'geom'),
  'colonne geom : extensions.geometry(Point,4326)');
SELECT ok(NOT has_table_privilege('anon', 'public.positions_gps', 'SELECT')
          AND NOT has_column_privilege('authenticated', 'public.chauffeurs_codes', 'code_hash', 'SELECT'),
  'positions fermees aux anonymes ; hachage du code illisible');
SELECT is((SELECT count(*)::int FROM information_schema.role_table_grants WHERE grantee IN ('anon', 'authenticated')
            AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE')
            AND table_name IN ('positions_gps', 'services_appareil', 'chauffeurs_codes', 'services_gps_journal', 'positions_gps_agregats', 'positions_gps_purges')), 0,
  'aucune ecriture directe');
SELECT ok(has_function_privilege('anon', 'public.appareil_envoyer_positions(jsonb)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_ouvrir_service(uuid, text)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_chauffeurs_affectes()', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.gps_recevoir(uuid, jsonb, uuid, timestamptz)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.gps_purger_positions(timestamptz)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.ingest_gps_data(text, numeric, numeric, numeric, numeric, numeric, timestamptz, numeric, uuid)', 'EXECUTE'),
  'API appareil ouvertes au jeton ; coeur, purge et boitier reserves au service');

-- 2. Code chauffeur -----------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_code_chauffeur('00000000-0000-4000-d156-0000000000d1', '482916')$$, '42501', NULL,
  'lecture seule des chauffeurs : code refuse');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_code_chauffeur('00000000-0000-4000-d156-0000000000d1', '123456')$$, '22023', NULL, 'code trop simple refuse');
SELECT lives_ok($$SELECT public.definir_code_chauffeur('00000000-0000-4000-d156-0000000000d1', '482916')$$, 'code defini par le chef');
RESET ROLE;
SELECT ok((SELECT code_hash LIKE '$2%' AND code_hash NOT LIKE '%482916%' FROM public.chauffeurs_codes WHERE driver_id = '00000000-0000-4000-d156-0000000000d1'),
  'seul le hachage bcrypt est conserve');

-- 3. Tablette : liste, refus, ouverture ------------------------------------------------
SELECT pg_temp.tablette(NULL);
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_envoyer_positions('[]'::jsonb)$$, '28000', NULL, 'sans jeton : refus 28000');
SELECT pg_temp.tablette('jeton-tablette-d156-0001');
SELECT is((SELECT array_agg(nom)::text FROM public.appareil_chauffeurs_affectes()), '{"Chauffeur Un D156"}', 'chauffeurs affectes au camion de la tablette');
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', gen_random_uuid(), 'latitude', 7.6,
            'longitude', -8.4, 'capture_le', now() - interval '20 seconds', 'precision_m', 5))) -> 'rejetees' -> 0 ->> 'code'), 'hors_service',
  'D-151 : position refusee sans service ouvert');
SELECT throws_ok($$SELECT public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d2', '482916')$$, '42501', NULL,
  'chauffeur non affecte au camion : refus 42501');
SELECT is((public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d1', '000111') ->> 'message'), 'code chauffeur incorrect',
  'code faux : message unique');
SELECT is(current_setting('response.status', true), '403', 'code faux : statut HTTP 403');
SELECT is((public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d1', '482916') -> 'service' ->> 'note_information_signee'), 'false',
  'note D-151 non signee : service non ouvert');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.positions_gps WHERE vehicle_id = '00000000-0000-4000-d156-0000000000b1'), 0, 'rien de conserve hors service');
SELECT is((SELECT count(*)::int FROM public.services_gps_journal WHERE driver_id = '00000000-0000-4000-d156-0000000000d1'
            AND evenement = 'essai_echoue'), 1, 'essai echoue journalise malgre le refus');
INSERT INTO public.notes_information_geoloc (driver_id, version_note, signee_le) VALUES ('00000000-0000-4000-d156-0000000000d1', 'v1', current_date);
SELECT pg_temp.tablette('jeton-tablette-d156-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.service', public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d1', '482916')::text, true);
SELECT ok((current_setting('t.service')::jsonb -> 'service' ->> 'en_service')::boolean
          AND (current_setting('t.service')::jsonb -> 'service' ->> 'session_id') IS NOT NULL
          AND (current_setting('t.service')::jsonb -> 'service' ->> 'chauffeur_nom') = 'Chauffeur Un D156'
          AND (current_setting('t.service')::jsonb -> 'service' ->> 'note_information_signee')::boolean, 'service ouvert : objet du contrat 3.7');

-- 4. Reception et qualification -----------------------------------------------------
-- Service ouvert depuis 2 heures (les captures du test precedent now()).
RESET ROLE;
UPDATE public.services_appareil SET ouvert_le = now() - interval '2 hours' WHERE driver_id = '00000000-0000-4000-d156-0000000000d1' AND ferme_le IS NULL;
SELECT pg_temp.tablette('jeton-tablette-d156-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.p1', gen_random_uuid()::text, true);
SELECT set_config('t.lot1', public.appareil_envoyer_positions(jsonb_build_object('lot_client_id', gen_random_uuid(), 'envoye_le', now(), 'positions', jsonb_build_array(
  jsonb_build_object('client_id', current_setting('t.p1'), 'sequence', 1, 'latitude', 7.6000, 'longitude', -8.4000, 'capture_le', now() - interval '10 seconds',
                     'precision_m', 5, 'vitesse_kmh', 30, 'cap_deg', 90, 'fournisseur', 'fused'),
  jsonb_build_object('client_id', gen_random_uuid(), 'sequence', 2, 'latitude', 97, 'longitude', -8.4, 'capture_le', now()),
  jsonb_build_object('client_id', gen_random_uuid(), 'sequence', 3, 'latitude', 7.6, 'longitude', -8.4),
  jsonb_build_object('client_id', gen_random_uuid(), 'sequence', 4, 'latitude', 7.6001, 'longitude', -8.4001, 'capture_le', now() - interval '5 seconds',
                     'precision_m', 80, 'vitesse_kmh', 28))))::text, true);
SELECT is((current_setting('t.lot1')::jsonb ->> 'acceptees')::int || '/' || (current_setting('t.lot1')::jsonb ->> 'refusees'), '2/2', 'accuse : 2 acceptees, 2 refusees');
SELECT is((SELECT string_agg(x ->> 'code', ',' ORDER BY (x ->> 'sequence')::int) FROM jsonb_array_elements(current_setting('t.lot1')::jsonb -> 'rejetees') x),
  'coordonnees_invalides,capture_absente', 'motifs de refus par position');
SELECT is((current_setting('t.lot1')::jsonb ->> 'derniere_sequence_acceptee')::int, 4, 'derniere sequence acceptee');
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', current_setting('t.p1'), 'latitude', 7.6, 'longitude', -8.4,
            'capture_le', now() - interval '10 seconds'))) -> 'positions' -> 0 ->> 'statut'), 'deja_recue', 'renvoi : deja_recue, rien de reecrit');
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('sequence', 50, 'latitude', 7.6002, 'longitude', -8.4002,
            'capture_le', now() - interval '4 seconds', 'precision_m', 6))) -> 'positions' -> 0 ->> 'statut')
          || '/' || (public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('sequence', 50, 'latitude', 7.6002, 'longitude', -8.4002,
            'capture_le', now() - interval '4 seconds', 'precision_m', 6))) -> 'positions' -> 0 ->> 'statut'),
  'acceptee/deja_recue', 'sans client_id : idempotence par (appareil, sequence)');
SELECT throws_ok($$SELECT public.appareil_envoyer_positions((SELECT jsonb_agg(jsonb_build_object('sequence', g, 'latitude', 7.6, 'longitude', -8.4,
  'capture_le', now())) FROM generate_series(1, 501) g))$$, '54000', NULL, 'lot de plus de 500 positions refuse');
RESET ROLE;
SELECT is((SELECT qualite || '|' || vehicle_id::text || '|' || driver_id::text || '|' || (service_id IS NOT NULL)::text || '|' || (capture_le < recu_le)::text
             FROM public.positions_gps WHERE client_id = current_setting('t.p1')::uuid),
  'bonne|00000000-0000-4000-d156-0000000000b1|00000000-0000-4000-d156-0000000000d1|true|true',
  'camion, chauffeur et service resolus ; capture et reception distinctes');
SELECT is((SELECT qualite FROM public.positions_gps WHERE vehicle_id = '00000000-0000-4000-d156-0000000000b1' AND sequence = 4), 'imprecise',
  'precision au-dela du seuil : imprecise');
SELECT ok((SELECT extensions.st_y(geom) = latitude FROM public.positions_gps WHERE client_id = current_setting('t.p1')::uuid), 'geom calculee depuis latitude et longitude');
-- Transmise en differe : seuil a 1 minute.
INSERT INTO public.settings (key, value) VALUES ('gps_retard_ancienne_minutes', '{"value": "1"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
INSERT INTO public.settings (key, value) VALUES ('gps_tolerance_futur_secondes', '{"value": "1"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SELECT pg_temp.tablette('jeton-tablette-d156-0001');
SET LOCAL ROLE anon;
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', gen_random_uuid(), 'latitude', 7.59, 'longitude', -8.40,
            'capture_le', now() - interval '30 minutes', 'precision_m', 5))) -> 'positions' -> 0 ->> 'qualite'), 'ancienne', 'transmise en differe : ancienne');
-- Tolerance ramenee a 1 s et capture a now() + 3 s : une capture a now() + 1 h
-- tombait le lendemain entre 23:00 et 24:00 UTC, hors du service du jour.
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', gen_random_uuid(), 'latitude', 7.6, 'longitude', -8.4,
            'capture_le', now() + interval '3 seconds', 'precision_m', 5))) -> 'positions' -> 0 -> 'motifs' ->> 0), 'capture_future',
  'capture dans le futur : aberrante');
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', gen_random_uuid(), 'latitude', 8.6, 'longitude', -8.4,
            'capture_le', now() - interval '1 second', 'precision_m', 5))) -> 'positions' -> 0 -> 'motifs' ->> 0), 'saut_vitesse_impossible',
  'saut de 111 km en 3 s : aberrante');
RESET ROLE;

-- 5. Boitiers (ingest_gps_data) -----------------------------------------------------
SELECT is((public.ingest_gps_data('TEST-D156-BOX2', 7.70, -8.30, 0, 45, 1200, now() - interval '1 hour', 4) -> 'positions' -> 0 ->> 'qualite'), 'ancienne',
  'boitier d''un camion en poste : heure de capture fournie conservee (differe au-dela du seuil)');
SELECT is((public.ingest_gps_data('TEST-D156-BOX2', 7.70, -8.30) -> 'positions' -> 0 ->> 'qualite'), 'non_qualifiee',
  'boitier sans heure de capture : non qualifiee, jamais datee de la reception');
SELECT is((public.ingest_gps_data('TEST-D156-BOX3', 7.70, -8.30, 0, 0, 0, now()) -> 'rejetees' -> 0 ->> 'code'), 'hors_service',
  'boitier d''un camion hors poste : refuse (D-151)');

-- 6. Lecture --------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT fraicheur || '|' || etat_gps || '|' || chauffeur_nom FROM public.v_dernieres_positions WHERE vehicle_id = '00000000-0000-4000-d156-0000000000b1'),
  'recente|anomalie|Chauffeur Un D156', 'direction : derniere position recente, anomalie signalee (derniere recue aberrante)');
SELECT is((SELECT fraicheur || '|' || etat_gps || '|' || est_actuelle::text FROM public.v_dernieres_positions WHERE vehicle_id = '00000000-0000-4000-d156-0000000000b2'),
  'hors_ligne|ancienne|false', 'position d''une heure : hors ligne, jamais presentee comme actuelle');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.positions_gps), 0, 'chef de parc (hors D-151) : aucune position');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000004');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_dernieres_positions WHERE vehicle_id::text LIKE '00000000-0000-4000-d156-%'), 0, 'exploitation d''un autre site : rien');
RESET ROLE;

-- 7. Fermeture et limitation des essais -----------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d156-0001');
SET LOCAL ROLE anon;
SELECT is((public.appareil_fermer_service() -> 'service' ->> 'session_id'), NULL, 'fermeture : plus de session');
SELECT is((public.appareil_envoyer_positions(jsonb_build_array(jsonb_build_object('client_id', gen_random_uuid(), 'latitude', 7.6, 'longitude', -8.4,
            'capture_le', now(), 'precision_m', 5))) ->> 'refusees')::int, 1, 'apres fermeture : positions refusees');
SELECT public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d1', '000111') FROM generate_series(1, 4);
SELECT is((public.appareil_ouvrir_service('00000000-0000-4000-d156-0000000000d1', '482916') ->> 'message'), 'trop de tentatives, reessayer plus tard',
  '5 echecs en 15 minutes : refus temporaire, meme avec le bon code');
RESET ROLE;
SELECT is((SELECT string_agg(evenement, ',' ORDER BY id) FROM public.services_gps_journal WHERE driver_id = '00000000-0000-4000-d156-0000000000d1'
            AND evenement IN ('service_ouvert', 'service_ferme', 'blocage')), 'service_ouvert,service_ferme,blocage', 'ouverture, fermeture et blocage journalises');
SELECT throws_ok($$UPDATE public.services_gps_journal SET motif = 'x'$$, '42501', NULL, 'journal immuable');

-- 8. Purge (conservation D-151) ------------------------------------------------------
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, capture_le, recu_le, source, qualite) VALUES
  ('00000000-0000-4000-d156-0000000000e2', '00000000-0000-4000-d156-0000000000b2', gen_random_uuid(), 7.0, -8.0, '2001-03-01 08:00Z', '2001-03-01 08:00Z', 'boitier', 'bonne'),
  ('00000000-0000-4000-d156-0000000000e2', '00000000-0000-4000-d156-0000000000b2', gen_random_uuid(), 7.01, -8.0, '2001-03-01 08:10Z', '2001-03-01 08:10Z', 'boitier', 'bonne');
SELECT throws_ok($$SELECT public.gps_purger_positions(now())$$, '22023', NULL, 'purge d''une periode recente refusee');
SELECT is((public.gps_purger_positions('2002-01-01'::timestamptz) ->> 'positions_supprimees')::int, 2, 'positions anciennes purgees');
SELECT ok((SELECT positions = 2 AND distance_m BETWEEN 1100 AND 1125 FROM public.positions_gps_agregats
            WHERE vehicle_id = '00000000-0000-4000-d156-0000000000b2' AND jour = '2001-03-01')
          AND EXISTS (SELECT 1 FROM public.positions_gps_purges WHERE avant = '2002-01-01'::timestamptz),
  'agregats conserves (distance 1,1 km) et purge journalisee');

-- 9. Reinitialisation du code ---------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d156-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.reinitialiser_code_chauffeur('00000000-0000-4000-d156-0000000000d1', 'Code oublie')$$, 'code reinitialise');
RESET ROLE;
SELECT is((SELECT code_hash FROM public.chauffeurs_codes WHERE driver_id = '00000000-0000-4000-d156-0000000000d1'), NULL, 'ancien code retire');

SELECT * FROM finish();
ROLLBACK;
