-- Tests (D-215) : mission de la tablette, consignes du dispatch au chauffeur avec
-- accuse de lecture, demande d'assistance (migration 20261230090000_mission_consignes_chauffeur).
-- Droits (fonctions appareil_* fermees aux appels directs), perimetre du bureau
-- (voyage, site du poste, jamais le site du camion), lecture limitee au camion de
-- la tablette, idempotence de l'accuse, aucune valeur inventee. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(63);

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
CREATE FUNCTION pg_temp.ev(p_id text) RETURNS public.evenements_operationnels
LANGUAGE sql AS $$ SELECT * FROM public.evenements_operationnels WHERE id = p_id::uuid $$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d215-000000000001', 'pointeur.d215@exemple.invalid'),
  ('00000000-0000-4000-d215-000000000002', 'hors.perimetre.d215@exemple.invalid'),
  ('00000000-0000-4000-d215-000000000003', 'lecteur.d215@exemple.invalid'),
  ('00000000-0000-4000-d215-000000000004', 'global.d215@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d215-0000000000a1', 'Mine D215', 'mine'),
  ('00000000-0000-4000-d215-0000000000a2', 'Port D215', 'depot'),
  ('00000000-0000-4000-d215-0000000000a3', 'Autre site D215', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d215-000000000001', 'operations_manager', 'Pointeur D215', 'active', '00000000-0000-4000-d215-0000000000a1'),
  ('00000000-0000-4000-d215-000000000002', 'operations_manager', 'Hors perimetre D215', 'active', '00000000-0000-4000-d215-0000000000a3'),
  ('00000000-0000-4000-d215-000000000003', 'driver', 'Lecteur D215', 'active', NULL),
  ('00000000-0000-4000-d215-000000000004', 'operations_manager', 'Global D215', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- Camion C1 rattache a l'AUTRE site (a3) : le perimetre suit le voyage et le poste, jamais le camion.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d215-0000000000b1', 'TEST-D215-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d215-0000000000a3'),
  ('00000000-0000-4000-d215-0000000000b2', 'TEST-D215-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d215-0000000000a1'),
  ('00000000-0000-4000-d215-0000000000b3', 'TEST-D215-CH', 'Chargeuse', 0, 'loader', 'active', '00000000-0000-4000-d215-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d215-0000000000d1', 'Chauffeur D215', 'TEST-D215-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d215-0000000000e1', 'TEST-D215-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d215-0001', 'active', '00000000-0000-4000-d215-0000000000a1'),
  ('00000000-0000-4000-d215-0000000000e2', 'TEST-D215-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d215-0002', 'active', '00000000-0000-4000-d215-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d215-0000000000e1', '00000000-0000-4000-d215-0000000000b1', 'tablette', now() - interval '1 day', 'Test D215'),
  ('00000000-0000-4000-d215-0000000000e2', '00000000-0000-4000-d215-0000000000b2', 'tablette', now() - interval '1 day', 'Test D215');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d215-0000000000c1', '00000000-0000-4000-d215-0000000000e1', '00000000-0000-4000-d215-0000000000b1',
   '00000000-0000-4000-d215-0000000000d1', now() - interval '3 hours');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d215-000000000051', 'jour_d215', 'Jour D215', '06:00', '18:00', 96);
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-d215-000000000061', current_date, '00000000-0000-4000-d215-000000000051', '00000000-0000-4000-d215-0000000000a1', 'ouvert'),
  ('00000000-0000-4000-d215-000000000062', current_date - 1, '00000000-0000-4000-d215-000000000051', '00000000-0000-4000-d215-0000000000a1', 'cloture');
INSERT INTO public.postes_equipe (poste_id, vehicle_id, present) VALUES
  ('00000000-0000-4000-d215-000000000061', '00000000-0000-4000-d215-0000000000b2', true);
-- Voyage engage de C1 (avec chargeuse, poste), un voyage suivant planifie du meme poste, un
-- voyage d'un autre jour (hors liste), un voyage sans chargeuse ni destination pour C2.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat, shift_id,
  shift_sequence, loader_vehicle_id, estimated_distance_km) VALUES
  ('00000000-0000-4000-d215-0000000000f1', 'TEST-D215-V1', current_date, '00000000-0000-4000-d215-0000000000b1',
   '00000000-0000-4000-d215-0000000000d1', '00000000-0000-4000-d215-0000000000a1', '00000000-0000-4000-d215-0000000000a2', 'ASSIGNED',
   '00000000-0000-4000-d215-000000000051', 1, '00000000-0000-4000-d215-0000000000b3', 42),
  ('00000000-0000-4000-d215-0000000000f2', 'TEST-D215-V2', current_date, '00000000-0000-4000-d215-0000000000b1',
   NULL, '00000000-0000-4000-d215-0000000000a1', '00000000-0000-4000-d215-0000000000a2', 'PLANNED',
   '00000000-0000-4000-d215-000000000051', 2, NULL, NULL),
  ('00000000-0000-4000-d215-0000000000f3', 'TEST-D215-V3', current_date + 3, '00000000-0000-4000-d215-0000000000b1',
   NULL, '00000000-0000-4000-d215-0000000000a1', '00000000-0000-4000-d215-0000000000a2', 'PLANNED',
   '00000000-0000-4000-d215-000000000051', 1, NULL, NULL),
  ('00000000-0000-4000-d215-0000000000f4', 'TEST-D215-V4', current_date, '00000000-0000-4000-d215-0000000000b2',
   NULL, '00000000-0000-4000-d215-0000000000a1', NULL, 'ASSIGNED', NULL, NULL, NULL, NULL);

-- 1. Socle et droits --------------------------------------------------------------------------
SELECT is((SELECT array_agg(fonction || ':' || array_to_string(emetteurs, ',') ORDER BY fonction) FROM public.sync_operations_autorisees
            WHERE fonction IN ('appareil_accuser_lecture_consigne', 'appareil_demander_assistance') AND actif AND decision = 'D-215'),
  ARRAY['appareil_accuser_lecture_consigne:appareil', 'appareil_demander_assistance:appareil'],
  'liste blanche : accuse de lecture et demande d''assistance pour l''appareil seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_accuser_lecture_consigne(uuid, timestamptz, uuid, uuid)', 'EXECUTE'),
  'accuse de lecture : ni anon ni authenticated en appel direct');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_demander_assistance(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE'),
  'demande d''assistance : ni anon ni authenticated en appel direct');
SELECT ok(has_function_privilege('authenticated', 'public.envoyer_consigne_chauffeur(text, text, uuid, uuid, uuid, integer)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.annuler_consigne_chauffeur(uuid, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.envoyer_consigne_chauffeur(text, text, uuid, uuid, uuid, integer)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.annuler_consigne_chauffeur(uuid, text)', 'EXECUTE'),
  'envoi et annulation : comptes seulement');
SELECT ok(NOT has_function_privilege('authenticated', 'public.terrain_mission(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_voyages_suivants(uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.terrain_consignes_camion(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_consignes_camion(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.consigne_chauffeur_permise(text, uuid, uuid)', 'EXECUTE'),
  'fonctions internes fermees aux comptes et a anon');
SELECT ok(NOT has_table_privilege('anon', 'public.consignes_chauffeur', 'SELECT')
          AND NOT has_table_privilege('anon', 'public.v_consignes_chauffeur', 'SELECT')
          AND NOT has_table_privilege('authenticated', 'public.consignes_chauffeur', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.consignes_chauffeur', 'UPDATE')
          AND NOT has_table_privilege('authenticated', 'public.consignes_chauffeur_lectures', 'INSERT')
          AND has_table_privilege('authenticated', 'public.v_consignes_chauffeur', 'SELECT'),
  'tables : aucune ecriture directe ; lecture par les comptes seulement');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_accuser_lecture_consigne', 'appareil_demander_assistance', 'envoyer_consigne_chauffeur',
                              'annuler_consigne_chauffeur', 'consigne_chauffeur_permise', 'terrain_mission', 'terrain_voyages_suivants',
                              'terrain_consignes_camion', 'gps_objet_service', 'dossier_ouvrir_evenement')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 10,
  'SECURITY DEFINER avec search_path vide');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.consignes_chauffeur'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.consignes_chauffeur_lectures'::regclass),
  'RLS active sur les deux tables');

-- 2. Mission de la tablette (objet service) --------------------------------------------------------
SELECT set_config('t.s1', public.gps_objet_service('00000000-0000-4000-d215-0000000000e1')::text, true);
SELECT ok((current_setting('t.s1')::jsonb ? 'session_id') AND (current_setting('t.s1')::jsonb ? 'collecte_autorisee')
          AND (current_setting('t.s1')::jsonb ? 'etapes_en_attente') AND (current_setting('t.s1')::jsonb ? 'derniere_etape_rejetee')
          AND (current_setting('t.s1')::jsonb ->> 'trip_reference') = 'TEST-D215-V1'
          AND (current_setting('t.s1')::jsonb ->> 'trip_etat') = 'ASSIGNED',
  'objet service : champs des APK 0.2.0 et 0.3.0 conserves');
SELECT ok((SELECT m ->> 'reference' = 'TEST-D215-V1' AND m ->> 'etat' = 'ASSIGNED' AND m ->> 'site_chargement' = 'Mine D215'
             AND m ->> 'destination' = 'Port D215' AND m ->> 'chargeuse' = 'TEST-D215-CH' AND m ->> 'immatriculation' = 'TEST-D215-C1'
             AND m ->> 'chauffeur_nom' = 'Chauffeur D215' AND m ->> 'poste_libelle' LIKE 'Jour D215 du %' AND (m ->> 'ordre')::int = 1
             AND (m ->> 'distance_prevue_km')::numeric = 42
             FROM (SELECT current_setting('t.s1')::jsonb -> 'mission' AS m) x),
  'mission : reference, etat, chargement, destination, chargeuse, poste du voyage engage');
SELECT is((SELECT array_agg(x ->> 'reference') FROM jsonb_array_elements(current_setting('t.s1')::jsonb -> 'voyages_suivants') x),
  ARRAY['TEST-D215-V2'], 'voyages suivants : ceux du meme poste seulement, hors voyage engage');
SELECT is(jsonb_array_length(current_setting('t.s1')::jsonb -> 'consignes'), 0, 'aucune consigne : liste vide');
SELECT set_config('t.s2', public.gps_objet_service('00000000-0000-4000-d215-0000000000e2')::text, true);
SELECT ok((SELECT m ->> 'reference' = 'TEST-D215-V4' AND m -> 'destination' = 'null'::jsonb AND m -> 'chargeuse' = 'null'::jsonb
             AND m -> 'poste_libelle' = 'null'::jsonb AND m -> 'distance_prevue_km' = 'null'::jsonb
             FROM (SELECT current_setting('t.s2')::jsonb -> 'mission' AS m) x),
  'mission : valeur absente = null, jamais inventee (sans service ouvert)');

-- 3. Envoi par le bureau : droits et perimetre --------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Rouler doucement', '00000000-0000-4000-d215-0000000000f1')$$,
  '42501', NULL, 'sans droit d''ecriture sur les voyages : envoi refuse');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Rouler doucement', '00000000-0000-4000-d215-0000000000f1')$$,
  'P0002', NULL, 'voyage hors perimetre (meme si le camion est rattache a son site) : introuvable');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Consigne au poste', NULL, '00000000-0000-4000-d215-000000000061')$$,
  'P0002', NULL, 'poste hors perimetre : introuvable');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Consigne au camion', NULL, NULL, '00000000-0000-4000-d215-0000000000b1')$$,
  '42501', NULL, 'camion seul : refuse a un profil de site');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('inconnue', 'Rouler doucement', '00000000-0000-4000-d215-0000000000f1')$$,
  '22023', NULL, 'categorie inconnue refusee');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', '  ', '00000000-0000-4000-d215-0000000000f1')$$,
  '22023', NULL, 'texte vide refuse');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Deux cibles', '00000000-0000-4000-d215-0000000000f1', '00000000-0000-4000-d215-000000000061')$$,
  '22023', NULL, 'deux destinataires refuses');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Trop longue', '00000000-0000-4000-d215-0000000000f1', NULL, NULL, 100)$$,
  '22023', NULL, 'duree de validite hors bornes refusee');
SELECT throws_ok($$SELECT public.envoyer_consigne_chauffeur('information', 'Poste clos', NULL, '00000000-0000-4000-d215-000000000062')$$,
  '22023', NULL, 'poste clos : refus');
SELECT set_config('t.g1', public.envoyer_consigne_chauffeur('itineraire', 'Passer par la piste nord, pont ferme',
  '00000000-0000-4000-d215-0000000000f1')::text, true);
SELECT ok((current_setting('t.g1')::jsonb ->> 'cible') = 'voyage' AND (current_setting('t.g1')::jsonb ->> 'camions')::int = 1,
  'consigne au voyage : un camion destinataire');
SELECT set_config('t.g2', public.envoyer_consigne_chauffeur('securite', 'Pluie : vitesse 30 km/h sur la piste',
  NULL, '00000000-0000-4000-d215-000000000061')::text, true);
SELECT ok((current_setting('t.g2')::jsonb ->> 'cible') = 'poste' AND (current_setting('t.g2')::jsonb ->> 'camions')::int = 2,
  'consigne au poste : equipe et voyages du poste, deux camions');
SELECT is((SELECT array_agg(immatriculation ORDER BY immatriculation) FROM public.v_consignes_chauffeur
            WHERE groupe_id = (current_setting('t.g2')::jsonb ->> 'groupe_id')::uuid),
  ARRAY['TEST-D215-C1', 'TEST-D215-C2'], 'bureau : une ligne par camion du poste');
SELECT ok((SELECT bool_and(lu_le IS NULL AND NOT expiree AND emise_par_nom = 'Pointeur D215' AND site_nom = 'Mine D215')
             FROM public.v_consignes_chauffeur WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1'),
  'bureau : non lu, non expire, emetteur et site');
SELECT throws_ok($$INSERT INTO public.consignes_chauffeur (groupe_id, cible, vehicle_id, categorie, texte, emise_par, expire_le)
                   VALUES (gen_random_uuid(), 'camion', '00000000-0000-4000-d215-0000000000b1', 'information', 'Directe',
                           '00000000-0000-4000-d215-000000000001', now() + interval '1 hour')$$,
  '42501', NULL, 'ecriture directe refusee (fonction serveur seulement)');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_consignes_chauffeur WHERE immatriculation LIKE 'TEST-D215-%'), 0,
  'hors perimetre : aucune consigne visible (vue)');
SELECT is((SELECT count(*)::int FROM public.consignes_chauffeur WHERE vehicle_id IN ('00000000-0000-4000-d215-0000000000b1', '00000000-0000-4000-d215-0000000000b2')), 0,
  'hors perimetre : aucune consigne visible (table, RLS)');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000004');
SET LOCAL ROLE authenticated;
SELECT set_config('t.g3', public.envoyer_consigne_chauffeur('attente', 'Attendre au parc C2', NULL, NULL, '00000000-0000-4000-d215-0000000000b2')::text, true);
SELECT ok((current_setting('t.g3')::jsonb ->> 'cible') = 'camion', 'profil sans site : consigne a un camion seul');
SELECT is((SELECT count(*)::int FROM public.v_consignes_chauffeur WHERE immatriculation LIKE 'TEST-D215-%'), 4,
  'profil sans site : toutes les consignes visibles');
RESET ROLE;

-- 4. Lecture par la tablette : son camion seulement ---------------------------------------------------
SELECT set_config('t.s1', public.gps_objet_service('00000000-0000-4000-d215-0000000000e1')::text, true);
SELECT is((SELECT array_agg(x ->> 'categorie' ORDER BY x ->> 'categorie') FROM jsonb_array_elements(current_setting('t.s1')::jsonb -> 'consignes') x),
  ARRAY['itineraire', 'securite'], 'tablette C1 : ses consignes (voyage et poste)');
SELECT ok((SELECT bool_and(x -> 'lu_le' = 'null'::jsonb) FROM jsonb_array_elements(current_setting('t.s1')::jsonb -> 'consignes') x),
  'tablette C1 : non lues');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements(public.gps_objet_service('00000000-0000-4000-d215-0000000000e1') -> 'consignes') x
            WHERE x ->> 'texte' = 'Attendre au parc C2'), 0,
  'tablette C1 : la consigne d''un autre camion est invisible');
SELECT is(jsonb_array_length(public.gps_objet_service('00000000-0000-4000-d215-0000000000e2') -> 'consignes'), 2,
  'tablette C2 : consigne du poste et consigne du camion');
SELECT set_config('t.c1', (SELECT id::text FROM public.consignes_chauffeur WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1' AND cible = 'voyage'), true);
SELECT set_config('t.c2', (SELECT id::text FROM public.consignes_chauffeur WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b2' AND cible = 'camion'), true);

-- 5. Accuse de lecture par la porte de l'appareil -------------------------------------------------------
SELECT pg_temp.tablette(NULL);
SELECT throws_ok(format('SELECT public.appareil_accuser_lecture_consigne(gen_random_uuid(), now(), %L)', current_setting('t.c1')), '28000', NULL,
  'sans jeton : refus 28000');
SELECT pg_temp.tablette('jeton-tablette-d215-0001');
SET LOCAL ROLE anon;
SELECT throws_ok(format('SELECT public.appareil_accuser_lecture_consigne(gen_random_uuid(), now(), %L)', current_setting('t.c1')), '42501', NULL,
  'appel RPC direct par anon refuse, meme avec jeton');
RESET ROLE;
SELECT throws_ok(format('SELECT public.appareil_accuser_lecture_consigne(gen_random_uuid(), now(), %L)', current_setting('t.c2')), 'P0002', NULL,
  'consigne d''un autre camion : introuvable');
SELECT throws_ok(format('SELECT public.appareil_accuser_lecture_consigne(gen_random_uuid(), now() + interval ''1 hour'', %L)', current_setting('t.c1')), '22023', NULL,
  'heure de lecture future refusee');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd215-lu-1', 'fonction', 'appareil_accuser_lecture_consigne', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d215-000000000c01', 'capture_le', now(),
                                 'consigne_id', current_setting('t.c1'), 'driver_id', '00000000-0000-4000-d215-0000000000d1'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id') IS NOT NULL,
  'synchronisation : accuse de lecture accepte');
SELECT set_config('t.e1', current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id', true);
SELECT ok((SELECT type = 'consigne_lue' AND statut = 'non_requise' AND vehicle_id = '00000000-0000-4000-d215-0000000000b1'
             AND driver_id = '00000000-0000-4000-d215-0000000000d1' AND trip_id = '00000000-0000-4000-d215-0000000000f1'
             AND site_id = '00000000-0000-4000-d215-0000000000a1' AND donnees ->> 'consigne_id' = current_setting('t.c1')
             AND NOT (donnees ? 'incoherences')
             FROM pg_temp.ev(current_setting('t.e1'))),
  'accuse : camion et chauffeur fixes par le serveur, site du voyage, aucune incoherence');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle WHERE evenement_id = current_setting('t.e1')::uuid), 0,
  'accuse de lecture : aucun dossier au centre de controle');
SELECT ok((SELECT lu_le = now() AND evenement_id = current_setting('t.e1')::uuid
             AND appareil_id = '00000000-0000-4000-d215-0000000000e1'
             FROM public.consignes_chauffeur_lectures WHERE consigne_id = current_setting('t.c1')::uuid),
  'accuse enregistre avec l''heure de lecture de la tablette');

-- Idempotence : meme client_id, autre client_id, porte rejouee.
SELECT pg_temp.tablette('jeton-tablette-d215-0001');
SELECT is(public.appareil_accuser_lecture_consigne('00000000-0000-4000-d215-000000000c01', now(), current_setting('t.c1')::uuid),
  current_setting('t.e1')::uuid, 'idempotence : meme client_id, meme evenement');
SELECT is(public.appareil_accuser_lecture_consigne(gen_random_uuid(), now(), current_setting('t.c1')::uuid),
  current_setting('t.e1')::uuid, 'deuxieme accuse (autre client_id) : premier accuse renvoye, rien de nouveau');
SET LOCAL ROLE anon;
SELECT is(public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd215-lu-1', 'fonction', 'appareil_accuser_lecture_consigne', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d215-000000000c01', 'capture_le', now(), 'consigne_id', current_setting('t.c1'))))) -> 0 ->> 'accuse',
  'deja_recu', 'porte : operation deja recue, jamais rejouee');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.consignes_chauffeur_lectures WHERE consigne_id = current_setting('t.c1')::uuid), 1, 'un seul accuse par consigne');
SELECT is((SELECT count(*)::int FROM public.evenements_operationnels WHERE type = 'consigne_lue' AND vehicle_id = '00000000-0000-4000-d215-0000000000b1'), 1,
  'un seul evenement de lecture');
SELECT throws_ok($$SELECT public.appareil_demander_assistance('00000000-0000-4000-d215-000000000c01', now(), 'panne')$$, '23505', NULL,
  'client_id deja employe pour un accuse : conflit pour un autre type');
SELECT ok((SELECT x -> 'lu_le' <> 'null'::jsonb FROM jsonb_array_elements(public.gps_objet_service('00000000-0000-4000-d215-0000000000e1') -> 'consignes') x
            WHERE x ->> 'id' = current_setting('t.c1')),
  'tablette : consigne marquee lue');

-- 6. Bureau : lu avec l'heure, annulation ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d215-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT lu_le = now() AND lu_par_chauffeur_nom = 'Chauffeur D215' AND lu_recu_le IS NOT NULL
             FROM public.v_consignes_chauffeur WHERE id = current_setting('t.c1')::uuid),
  'bureau : lu, heure de lecture et chauffeur');
SELECT throws_ok(format('SELECT public.annuler_consigne_chauffeur(%L, %L)', current_setting('t.c1'), 'non'), '22023', NULL,
  'annulation sans motif suffisant refusee');
SELECT lives_ok(format('SELECT public.annuler_consigne_chauffeur(%L, %L)',
  (SELECT id FROM public.consignes_chauffeur WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1' AND cible = 'poste'), 'Pluie terminee, consigne levee'),
  'annulation motivee');
SELECT throws_ok($$UPDATE public.consignes_chauffeur SET texte = 'modifie' WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1'$$,
  '42501', NULL, 'modification directe refusee');
RESET ROLE;
SELECT throws_ok($$UPDATE public.consignes_chauffeur SET texte = 'modifie' WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1'$$,
  '42501', NULL, 'garde : texte d''une consigne immuable, meme pour le proprietaire de la table');
SELECT throws_ok($$DELETE FROM public.consignes_chauffeur_lectures$$, '42501', NULL, 'garde : accuse de lecture jamais supprime');
SELECT is((SELECT array_agg(x ->> 'categorie') FROM jsonb_array_elements(public.gps_objet_service('00000000-0000-4000-d215-0000000000e1') -> 'consignes') x),
  ARRAY['itineraire'], 'tablette : consigne annulee retiree');
SELECT pg_temp.tablette('jeton-tablette-d215-0001');
SELECT throws_ok(format('SELECT public.appareil_accuser_lecture_consigne(gen_random_uuid(), now(), %L)',
  (SELECT id FROM public.consignes_chauffeur WHERE vehicle_id = '00000000-0000-4000-d215-0000000000b1' AND cible = 'poste')), '22023', NULL,
  'consigne annulee : accuse refuse');

-- 7. Demande d'assistance -------------------------------------------------------------------------------
SELECT throws_ok($$SELECT public.appareil_demander_assistance(gen_random_uuid(), now(), 'inconnu')$$, '22023', NULL, 'motif inconnu refuse');
SELECT throws_ok($$SELECT public.appareil_demander_assistance(gen_random_uuid(), now(), 'autre')$$, '22023', NULL, 'motif autre sans description refuse');
SELECT throws_ok($$SELECT public.appareil_demander_assistance(gen_random_uuid(), now(), 'panne', NULL, 7.6, -8.4, 'NaN'::numeric, now())$$, '22023', NULL,
  'precision NaN refusee');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd215-aide-1', 'fonction', 'appareil_demander_assistance', 'capture_le', now() - interval '2 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d215-000000000c02', 'capture_le', now() - interval '2 minutes',
                                 'motif', 'crevaison', 'description', 'Pneu arriere gauche', 'latitude', 7.6, 'longitude', -8.4,
                                 'precision_m', 9, 'position_capture_le', now() - interval '2 minutes',
                                 'trip_id', '00000000-0000-4000-d215-0000000000f2'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte', 'synchronisation : demande d''assistance acceptee');
SELECT ok((SELECT type = 'demande_assistance' AND statut = 'a_qualifier' AND gravite = 'elevee'
             AND vehicle_id = '00000000-0000-4000-d215-0000000000b1' AND trip_id = '00000000-0000-4000-d215-0000000000f1'
             AND site_id = '00000000-0000-4000-d215-0000000000a1' AND donnees ->> 'motif' = 'crevaison'
             AND donnees -> 'incoherences' ? 'voyage_different_du_voyage_engage'
             AND donnees ->> 'voyage_declare' = '00000000-0000-4000-d215-0000000000f2'
             FROM pg_temp.ev(current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id')),
  'assistance : a qualifier, voyage engage derive par le serveur, voyage envoye different conserve comme incoherence');

SELECT * FROM finish();
ROLLBACK;
