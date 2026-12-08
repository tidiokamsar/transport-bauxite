-- Tests (D-159) : evenements operationnels et declarations terrain
-- (migration 20261203110000_evenements_terrain). Droits, declarations par
-- la tablette (jeton, service, idempotence, aucune operation metier),
-- synchronisation de l'appareil, photos par l'appareil (pieces et storage),
-- detection GPS (arret prolonge, perte et reprise de communication,
-- deduplication), qualification et perimetre, immuabilite. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(47);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', CASE WHEN p_jeton IS NULL THEN '{}' ELSE json_build_object('x-sigtb-jeton', p_jeton)::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d159-000000000001', 'exploitation.d159@exemple.invalid'),
  ('00000000-0000-4000-d159-000000000002', 'exploitation.s2.d159@exemple.invalid'),
  ('00000000-0000-4000-d159-000000000003', 'parc.d159@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d159-0000000000a1', 'Mine S1 D159', 'mine'),
  ('00000000-0000-4000-d159-0000000000a2', 'Mine S2 D159', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d159-000000000001', 'operations_manager', 'Exploitation D159', 'active', '00000000-0000-4000-d159-0000000000a1'),
  ('00000000-0000-4000-d159-000000000002', 'operations_manager', 'Exploitation S2 D159', 'active', '00000000-0000-4000-d159-0000000000a2'),
  ('00000000-0000-4000-d159-000000000003', 'fleet_manager', 'Parc D159', 'active', '00000000-0000-4000-d159-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d159-0000000000b1', 'TEST-D159-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d159-0000000000a1'),
  ('00000000-0000-4000-d159-0000000000b2', 'TEST-D159-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d159-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-d159-0000000000d1', 'Chauffeur Un D159', 'TEST-D159-P1', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d159-0000000000a1');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d159-0000000000e1', 'TEST-D159-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d159-0001', 'active', '00000000-0000-4000-d159-0000000000a1'),
  ('00000000-0000-4000-d159-0000000000e2', 'TEST-D159-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d159-0002', 'active', '00000000-0000-4000-d159-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d159-0000000000e1', '00000000-0000-4000-d159-0000000000b1', 'tablette', now() - interval '1 day', 'Test D159'),
  ('00000000-0000-4000-d159-0000000000e2', '00000000-0000-4000-d159-0000000000b2', 'tablette', now() - interval '1 day', 'Test D159');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d159-0000000000c1', '00000000-0000-4000-d159-0000000000e1', '00000000-0000-4000-d159-0000000000b1',
   '00000000-0000-4000-d159-0000000000d1', now() - interval '2 hours');

-- 1. Socle et droits ---------------------------------------------------------------------
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.evenements_operationnels'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.evenements_operationnels_journal'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.evenements_types'::regclass),
  'RLS active sur les trois tables');
SELECT ok(NOT has_table_privilege('authenticated', 'public.evenements_operationnels', 'SELECT')
          AND NOT has_table_privilege('authenticated', 'public.evenements_operationnels', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.evenements_operationnels_journal', 'INSERT')
          AND has_table_privilege('authenticated', 'public.v_evenements_operationnels', 'SELECT')
          AND NOT has_table_privilege('anon', 'public.v_evenements_operationnels', 'SELECT'),
  'aucune ecriture directe ; lecture par la vue, fermee aux anonymes');
SELECT ok(has_function_privilege('anon', 'public.declarer_evenement_terrain(uuid, text, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_synchroniser(jsonb)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_enregistrer_piece(uuid, text, text, bigint, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.synchroniser_saisies_mobile(jsonb)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.detecter_evenements_gps(timestamptz)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.qualifier_evenement(uuid, text, text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.sync_traiter_lot(jsonb, text)', 'EXECUTE'),
  'API appareil ouvertes au jeton ; detection et coeur de synchronisation reserves au service');
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'declarer_evenement_terrain'), ARRAY['appareil', 'compte'],
  'liste blanche : declaration ouverte a l''appareil');
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'saisir_ligne_rotation'), ARRAY['compte'],
  'liste blanche : operations existantes reservees aux comptes');

-- 2. Declarations par la tablette ----------------------------------------------------------
SELECT pg_temp.tablette(NULL);
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'panne', now())$$, '28000', NULL, 'sans jeton : refus 28000');
SELECT pg_temp.tablette('jeton-tablette-d159-0001');
SELECT set_config('t.client', gen_random_uuid()::text, true);
SELECT set_config('t.panne', public.declarer_evenement_terrain(current_setting('t.client')::uuid, 'panne', now() - interval '5 minutes',
  'Fuite hydraulique', NULL, NULL, 7.6, -8.4, 6, now() - interval '5 minutes')::text, true);
SELECT is(public.declarer_evenement_terrain(current_setting('t.client')::uuid, 'panne', now() - interval '5 minutes', 'Renvoi'),
  current_setting('t.panne')::uuid, 'idempotence : meme client_id, meme evenement');
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'pause', now())$$, '22023', NULL, 'pause sans phase refusee');
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'panne', now() + interval '1 hour')$$, '22023', NULL,
  'heure de capture future refusee');
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'panne', now(), NULL, NULL, NULL, 7.6, -8.4)$$, '22023', NULL,
  'position sans heure de capture refusee (jamais estimee)');
SELECT set_config('t.pause', public.declarer_pause(gen_random_uuid(), 'debut', now() - interval '3 minutes')::text, true);
SELECT set_config('t.arrivee', public.declarer_arrivee(gen_random_uuid(), now() - interval '2 minutes', NULL, NULL, NULL, NULL, NULL,
  gen_random_uuid(), '00000000-0000-4000-d159-0000000000ff')::text, true);
RESET ROLE;
SELECT ok((SELECT type = 'panne' AND source = 'chauffeur' AND statut = 'a_qualifier' AND gravite = 'elevee' AND module = 'maintenance'
             AND vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND driver_id = '00000000-0000-4000-d159-0000000000d1'
             AND service_id = '00000000-0000-4000-d159-0000000000c1' AND appareil_id = '00000000-0000-4000-d159-0000000000e1'
             AND site_id = '00000000-0000-4000-d159-0000000000a1' AND capture_le = now() - interval '5 minutes' AND recu_le = now()
             AND auteur IS NULL AND latitude = 7.6
             FROM public.evenements_operationnels WHERE id = current_setting('t.panne')::uuid),
  'panne : camion de l''association, chauffeur du service, heures de capture et de reception distinctes, a qualifier');
SELECT is((SELECT count(*)::int FROM public.evenements_operationnels WHERE emetteur = 'appareil:00000000-0000-4000-d159-0000000000e1'
            AND client_id = current_setting('t.client')), 1, 'une seule ligne pour le client_id');
SELECT is((SELECT count(*)::int FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1')
          + (SELECT count(*)::int FROM public.incidents WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1'), 0,
  'aucune immobilisation ni incident cree automatiquement');
SELECT ok((SELECT type = 'pause_debut' AND statut = 'non_requise' AND donnees ->> 'phase' = 'debut'
             FROM public.evenements_operationnels WHERE id = current_setting('t.pause')::uuid), 'pause : phase debut, sans qualification requise');
SELECT ok((SELECT type = 'arrivee_declaree' AND trip_id IS NULL AND driver_id = '00000000-0000-4000-d159-0000000000d1'
             AND donnees -> 'incoherences' ? 'voyage_hors_camion' AND donnees -> 'incoherences' ? 'chauffeur_different_du_service'
             FROM public.evenements_operationnels WHERE id = current_setting('t.arrivee')::uuid),
  'arrivee : voyage et chauffeur incoherents conserves dans donnees, jamais substitues');
SELECT ok((SELECT count(*) = 1 FROM public.evenements_operationnels_journal WHERE evenement_id = current_setting('t.panne')::uuid AND action = 'creation'),
  'creation journalisee');

-- 3. Synchronisation de l'appareil ----------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d159-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd159-sync-1', 'fonction', 'declarer_evenement_terrain', 'capture_le', now() - interval '1 minute',
    'args', jsonb_build_object('p_client_id', gen_random_uuid(), 'p_type', 'accident', 'p_capture_le', now() - interval '1 minute',
                               'p_description', 'Accrochage leger')),
  jsonb_build_object('client_id', 'd159-sync-2', 'fonction', 'saisir_ligne_rotation', 'args', jsonb_build_object('p_rang', 1))))::text, true);
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id') IS NOT NULL,
  'synchronisation : declaration acceptee, resultat.id cible des photos');
SELECT is(current_setting('t.sync')::jsonb -> 1 ->> 'code', 'operation_interdite', 'synchronisation : operation des comptes refusee a l''appareil');
SELECT is(public.appareil_synchroniser(jsonb_build_array(jsonb_build_object('client_id', 'd159-sync-1', 'fonction', 'declarer_evenement_terrain',
  'args', '{}'::jsonb))) -> 0 ->> 'accuse', 'deja_recu', 'synchronisation : renvoi du meme client_id = deja_recu');
SELECT pg_temp.tablette(NULL);
SELECT throws_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, '28000', NULL, 'synchronisation de l''appareil sans jeton : refus');
RESET ROLE;
SELECT ok((SELECT gravite = 'critique' AND statut = 'a_qualifier' FROM public.evenements_operationnels
            WHERE id = (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id')::uuid), 'accident synchronise : critique, a qualifier');

-- 4. Photos par l'appareil ------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d159-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.piece', public.appareil_enregistrer_piece(current_setting('t.panne')::uuid, 'photo1.jpg', 'image/jpeg', 1234,
  repeat('a', 64))::text, true);
SELECT ok((current_setting('t.piece')::jsonb ->> 'chemin') LIKE 'evenement_operationnel/' || current_setting('t.panne') || '/%.jpg',
  'photo enregistree : chemin sous l''evenement');
SELECT is((public.appareil_enregistrer_piece(current_setting('t.panne')::uuid, 'photo1.jpg', 'image/jpeg', 1234, repeat('a', 64)) ->> 'id'),
  current_setting('t.piece')::jsonb ->> 'id', 'meme empreinte : piece existante renvoyee (reprise)');
SELECT throws_ok($$SELECT public.appareil_enregistrer_piece(current_setting('t.panne')::uuid, 'releve.csv', 'text/csv', 100)$$, '22023', NULL,
  'types de D-083 inchanges : CSV refuse');
SELECT lives_ok($$INSERT INTO storage.objects (bucket_id, name, metadata)
  VALUES ('pieces', current_setting('t.piece')::jsonb ->> 'chemin', '{"size": 1234, "mimetype": "image/jpeg"}')$$,
  'storage : depot de l''appareil sur le chemin fixe par le serveur');
SELECT throws_ok($$INSERT INTO storage.objects (bucket_id, name, metadata) VALUES ('pieces', 'evenement_operationnel/autre.jpg', '{}')$$,
  '42501', NULL, 'storage : depot hors chemin enregistre refuse');
SELECT is(public.appareil_confirmer_piece((current_setting('t.piece')::jsonb ->> 'id')::uuid), 'deposee', 'photo confirmee par l''appareil');
SELECT pg_temp.tablette('jeton-tablette-d159-0002');
SELECT throws_ok($$SELECT public.appareil_enregistrer_piece(current_setting('t.panne')::uuid, 'photo2.jpg', 'image/jpeg', 10)$$, 'P0002', NULL,
  'autre tablette : evenement introuvable');
RESET ROLE;
SELECT ok((SELECT depose_par IS NULL AND appareil_id = '00000000-0000-4000-d159-0000000000e1' AND module = 'maintenance'
             FROM public.pieces_jointes WHERE id = (current_setting('t.piece')::jsonb ->> 'id')::uuid),
  'piece de l''appareil : deposant = appareil, module de l''evenement');

-- 5. Detection GPS ---------------------------------------------------------------------------
-- Cinq positions bonnes au meme endroit, vitesse nulle, de -50 a -20 min.
INSERT INTO public.positions_gps (appareil_id, vehicle_id, driver_id, service_id, client_id, latitude, longitude, precision_m, vitesse_kmh,
                                  capture_le, recu_le, source, qualite)
SELECT '00000000-0000-4000-d159-0000000000e1', '00000000-0000-4000-d159-0000000000b1', '00000000-0000-4000-d159-0000000000d1',
       '00000000-0000-4000-d159-0000000000c1', gen_random_uuid(), 7.6, -8.4 + g * 0.00001, 5, 0,
       now() - interval '1 minute' * (50 - g * 7.5), now() - interval '1 minute' * (50 - g * 7.5), 'tablette', 'bonne'
  FROM generate_series(0, 4) g;
-- Comptes bornes au vehicule de test : la detection parcourt tous les
-- vehicules, dont les engins reels de la production (positions GPS reelles).
SELECT public.detecter_evenements_gps(now());
SELECT is(ARRAY[(SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('arret_prolonge')), (SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('perte_communication')), (SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('reprise_communication'))], ARRAY[1, 1, 0],
  'detection : un arret prolonge et une perte de communication');
SELECT ok((SELECT capture_le = now() - interval '50 minutes' AND (donnees ->> 'duree_minutes')::int = 30 AND statut = 'a_qualifier'
             AND source = 'gps' AND source_table = 'positions_gps'
             FROM public.evenements_operationnels WHERE type = 'arret_prolonge' AND vehicle_id = '00000000-0000-4000-d159-0000000000b1'),
  'arret : debut a la premiere capture, duree entre captures (aucune heure inventee)');
SELECT ok((SELECT capture_le = now() - interval '20 minutes' AND (donnees ->> 'derniere_reception_le')::timestamptz = now() - interval '20 minutes'
             FROM public.evenements_operationnels WHERE type = 'perte_communication' AND vehicle_id = '00000000-0000-4000-d159-0000000000b1'),
  'perte : derniere capture recue');
SELECT public.detecter_evenements_gps(now());
SELECT is(ARRAY[(SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('arret_prolonge', 'perte_communication', 'reprise_communication')), (SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('arret_prolonge', 'perte_communication') AND condition_levee_le IS NOT NULL)], ARRAY[2, 0],
  'deduplication : rien de plus au second passage');
INSERT INTO public.positions_gps (appareil_id, vehicle_id, driver_id, service_id, client_id, latitude, longitude, precision_m, vitesse_kmh,
                                  capture_le, recu_le, source, qualite)
VALUES ('00000000-0000-4000-d159-0000000000e1', '00000000-0000-4000-d159-0000000000b1', '00000000-0000-4000-d159-0000000000d1',
        '00000000-0000-4000-d159-0000000000c1', gen_random_uuid(), 7.61, -8.4, 5, 40, now() + interval '30 seconds', now() + interval '1 minute',
        'tablette', 'bonne');
SELECT public.detecter_evenements_gps(now() + interval '2 minutes');
SELECT is(ARRAY[(SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('reprise_communication')), (SELECT count(*)::int FROM public.evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('arret_prolonge', 'perte_communication') AND condition_levee_le IS NOT NULL)], ARRAY[1, 2],
  'reprise : perte et arret leves, reprise creee');
SELECT ok((SELECT bool_and(condition_levee_le IS NOT NULL) FROM public.evenements_operationnels
            WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1' AND type IN ('arret_prolonge', 'perte_communication'))
          AND (SELECT capture_le = now() + interval '30 seconds' AND statut = 'non_requise' FROM public.evenements_operationnels
                WHERE type = 'reprise_communication' AND vehicle_id = '00000000-0000-4000-d159-0000000000b1'),
  'levees datees par les positions ; reprise a l''heure de capture de la position revenue');

-- 6. Qualification et lecture ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d159-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.qualifier_evenement(current_setting('t.panne')::uuid)$$, '42501', NULL, 'chef de parc : qualification refusee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d159-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.qualifier_evenement(current_setting('t.panne')::uuid)$$, 'P0002', NULL, 'exploitation d''un autre site : introuvable');
SELECT is((SELECT count(*)::int FROM public.v_evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1'), 0,
  'lecture : rien hors perimetre');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d159-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT count(*) >= 6 FROM public.v_evenements_operationnels WHERE vehicle_id = '00000000-0000-4000-d159-0000000000b1')
          AND (SELECT nb_pieces = 1 FROM public.v_evenements_operationnels WHERE id = current_setting('t.panne')::uuid),
  'lecture : exploitation du site, photo comptee');
SELECT lives_ok($$SELECT public.qualifier_evenement(current_setting('t.panne')::uuid, 'critique', 'Camion arrete en piste')$$, 'qualification par l''exploitation');
SELECT throws_ok($$SELECT public.rejeter_evenement(current_setting('t.pause')::uuid, 'non')$$, '22023', NULL, 'rejet sans motif suffisant refuse');
SELECT lives_ok($$SELECT public.marquer_doublon_evenement(current_setting('t.arrivee')::uuid, current_setting('t.panne')::uuid, 'Meme fait')$$,
  'doublon marque');
SELECT throws_ok($$SELECT public.qualifier_evenement(current_setting('t.arrivee')::uuid)$$, '22023', NULL, 'doublon : decision definitive');
SELECT throws_ok($$SELECT public.rattacher_evenement(current_setting('t.panne')::uuid, 'immobilisation', gen_random_uuid())$$, 'P0002', NULL,
  'rattachement a un objet inexistant refuse');
RESET ROLE;
SELECT ok((SELECT statut = 'qualifie' AND gravite = 'critique' AND qualifie_par = '00000000-0000-4000-d159-000000000001'
             FROM public.evenements_operationnels WHERE id = current_setting('t.panne')::uuid)
          AND (SELECT array_agg(action ORDER BY le, action)::text FROM public.evenements_operationnels_journal
                WHERE evenement_id = current_setting('t.panne')::uuid) = '{creation,qualification}',
  'qualification enregistree et journalisee');
SELECT throws_ok($$UPDATE public.evenements_operationnels SET description = 'reecrit' WHERE id = current_setting('t.panne')::uuid$$, '42501', NULL,
  'evenement immuable hors qualification');
SELECT throws_ok($$DELETE FROM public.evenements_operationnels WHERE id = current_setting('t.panne')::uuid$$, '42501', NULL,
  'aucune suppression d''evenement');

SELECT * FROM finish();
ROLLBACK;
