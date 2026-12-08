-- Tests R5 (D-282, migration 20270121090000_r5_passerelle_gps) : reception
-- par passerelle (Traccar, fichier de test). Message de test qualifie et
-- rattache au bon camion ; terminal inconnu, remplace, suspendu, hors
-- periode, doublon, donnee differee ; point invalide ; adaptateur de test
-- marque simule ; journal brut (droits, immuabilite, purge) ; supervision du
-- Dispatch lue dans positions_gps. Donnees synthetiques (aucune position
-- reelle), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(38);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

-- Message normalise par l'adaptateur (memes champs que l'Edge iot-ingestion).
CREATE FUNCTION pg_temp.msg(p_terminal text, p_capture timestamptz, p_lat double precision, p_lon double precision,
  p_fix boolean DEFAULT true) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_strip_nulls(jsonb_build_object('identifiant_terminal', p_terminal, 'capture_le', p_capture,
    'latitude', p_lat, 'longitude', p_lon, 'precision_m', 8, 'vitesse_kmh', 18.52, 'cap_deg', 90,
    'fix_valide', p_fix, 'brut', jsonb_build_object('synthetique', true, 'device', jsonb_build_object('uniqueId', p_terminal))));
$$;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d282-000000000001', 'admin.d282@exemple.invalid'),
  ('00000000-0000-4000-d282-000000000002', 'chef.d282@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d282-0000000000a1', 'Mine D282', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d282-000000000001', 'admin', 'Admin D282', 'active', NULL),
  ('00000000-0000-4000-d282-000000000002', 'operations_manager', 'Chef D282', 'active', '00000000-0000-4000-d282-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d282-0000000000b1', 'TEST-D282-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000b2', 'TEST-D282-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d282-0000000000a1');
-- TRC-1 sur C1 ; TRC-2 suspendu ; TRC-3 sur C2 jusqu'a il y a 2 heures,
-- remplace par TRC-4 ensuite.
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, status, site_id) VALUES
  ('00000000-0000-4000-d282-0000000000e1', 'TEST-D282-TRC-1', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e2', 'TEST-D282-TRC-2', 'gps_tracker', 'boitier_gps', 'suspendu', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e3', 'TEST-D282-TRC-3', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e4', 'TEST-D282-TRC-4', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, fin, motif) VALUES
  ('00000000-0000-4000-d282-0000000000e1', '00000000-0000-4000-d282-0000000000b1', 'boitier_gps', now() - interval '1 day', NULL, 'Test D282'),
  ('00000000-0000-4000-d282-0000000000e3', '00000000-0000-4000-d282-0000000000b2', 'boitier_gps', now() - interval '1 day', now() - interval '2 hours', 'Test D282'),
  ('00000000-0000-4000-d282-0000000000e4', '00000000-0000-4000-d282-0000000000b2', 'boitier_gps', now() - interval '2 hours', NULL, 'Test D282 remplacement');
-- D-151 : les deux camions sont dans l'equipe d'un poste ouvert depuis 6 heures.
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d282-0000000000f1', 'test_d282', 'Poste D282', '00:00', '23:59', 99);
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut, ouvert_le) VALUES
  ('00000000-0000-4000-d282-0000000000f2', (now() AT TIME ZONE 'Africa/Conakry')::date, '00000000-0000-4000-d282-0000000000f1',
   '00000000-0000-4000-d282-0000000000a1', 'ouvert', now() - interval '6 hours');
INSERT INTO public.postes_equipe (poste_id, driver_id, vehicle_id) VALUES
  ('00000000-0000-4000-d282-0000000000f2', NULL, '00000000-0000-4000-d282-0000000000b1'),
  ('00000000-0000-4000-d282-0000000000f2', NULL, '00000000-0000-4000-d282-0000000000b2');
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-d282-000000000071', 'TEST-D282-V1', (now() AT TIME ZONE 'Africa/Conakry')::date,
   '00000000-0000-4000-d282-0000000000f1', '00000000-0000-4000-d282-0000000000b1', NULL, '00000000-0000-4000-d282-0000000000a1', 'PLANNED');

-- 1. Socle et droits ------------------------------------------------------------------
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.gps_messages_bruts'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.gps_messages_bruts_purges'::regclass),
  'RLS active sur le journal brut et le journal des purges');
SELECT ok(NOT has_function_privilege('authenticated', 'public.gps_recevoir_passerelle(text, jsonb)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.gps_recevoir_passerelle(text, jsonb)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.gps_recevoir_passerelle(text, jsonb)', 'EXECUTE'),
  'gps_recevoir_passerelle : service seulement');
SELECT ok(NOT has_function_privilege('authenticated', 'public.gps_purger_messages_bruts(timestamptz)', 'EXECUTE')
          AND NOT has_table_privilege('authenticated', 'public.gps_messages_bruts', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.gps_messages_bruts', 'DELETE'),
  'purge et ecriture du journal brut fermees aux comptes');
SELECT ok((SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_recevoir_passerelle(text, jsonb)'::regprocedure)
          AND (SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_purger_messages_bruts(timestamptz)'::regprocedure),
  'fonctions SECURITY DEFINER avec search_path vide');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('autre', '[{}]'::jsonb)$$, '22023', NULL, 'fournisseur inconnu refuse');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('traccar', '[]'::jsonb)$$, '22023', NULL, 'lot vide refuse');

-- 2. Message de test qualifie et rattache au bon camion ------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-1', now() - interval '1 minute', 10.95, -13.95))) -> 'messages' -> 0 ->> 'resultat',
  'acceptee', 'message Traccar accepte');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'),
  '00000000-0000-4000-d282-0000000000b1'::uuid, 'position rattachee au camion associe a l''heure de capture (C1)');
SELECT is((SELECT qualite || '|' || source || '|' || vitesse_kmh::text FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'),
  'bonne|boitier|18.52', 'position qualifiee (bonne), source boitier, vitesse en km/h conservee');
SELECT is((SELECT resultat || '|' || vehicle_id::text || '|' || (position_id IS NOT NULL)::text FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'acceptee|00000000-0000-4000-d282-0000000000b1|true', 'journal brut : resultat, camion et position');
SELECT ok((SELECT (corps ->> 'synthetique')::boolean FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'journal brut : message recu conserve');

-- 3. Doublon (nouvel essai de Traccar) ------------------------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-1', now() - interval '1 minute', 10.95, -13.95))) -> 'messages' -> 0 ->> 'resultat',
  'deja_recue', 'doublon : deja recue');
SELECT is((SELECT count(*)::integer FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'), 1,
  'doublon : aucune position en plus');
SELECT is((SELECT count(*)::integer FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'), 2,
  'doublon : le nouvel essai reste au journal brut');

-- 4. Terminal inconnu, suspendu ------------------------------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-INCONNU', now() - interval '1 minute', 10.95, -13.95))) ->> 'terminal_inconnu',
  '1', 'terminal inconnu compte');
SELECT is((SELECT resultat FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-INCONNU'), 'terminal_inconnu',
  'terminal inconnu journalise (a enregistrer dans Appareils)');
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-2', now() - interval '1 minute', 10.95, -13.95))) -> 'messages' -> 0 ->> 'motif',
  'suspendu', 'terminal suspendu : refuse avec son statut');
SELECT is((SELECT count(*)::integer FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e2'), 0,
  'terminal suspendu : aucune position');

-- 5. Remplace, hors periode, donnee differee ---------------------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-3', now() - interval '1 minute', 10.95, -13.95))) -> 'messages' -> 0 ->> 'motif',
  'appareil_non_associe', 'terminal remplace : capture apres la fin de son association refusee (hors periode)');
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-3', now() - interval '3 hours', 10.90, -13.90))) -> 'messages' -> 0 ->> 'qualite',
  'ancienne', 'donnee differee : acceptee, qualite ancienne');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e3'),
  '00000000-0000-4000-d282-0000000000b2'::uuid, 'donnee differee : rattachee au camion de l''heure de capture (C2)');
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-4', now() - interval '1 minute', 10.96, -13.96))) -> 'messages' -> 0 ->> 'resultat',
  'acceptee', 'terminal de remplacement accepte');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e4'),
  '00000000-0000-4000-d282-0000000000b2'::uuid, 'terminal de remplacement rattache a C2');

-- 6. Point invalide, messages illisibles ---------------------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-1', now() - interval '50 seconds', 10.95, -13.95, false))) -> 'messages' -> 0 ->> 'motif',
  'fix_invalide', 'point marque invalide par le terminal refuse');
SELECT is((SELECT count(*)::integer FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'), 1,
  'point invalide : aucune position');
SELECT is(public.gps_recevoir_passerelle('traccar', '[{"latitude": 10.9}, 3]'::jsonb) ->> 'invalide', '2',
  'message sans terminal et element non objet : invalides, journalises');
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(jsonb_build_object(
            'identifiant_terminal', 'TEST-D282-TRC-1', 'capture_le', 'pas une date', 'latitude', 10.9, 'longitude', -13.9))) -> 'messages' -> 0 ->> 'motif',
  'champ_invalide', 'heure de capture illisible : invalide');

-- 7. Adaptateur de test sur fichier : marque simule ----------------------------------------
SELECT is(public.gps_recevoir_passerelle('fichier_test', jsonb_build_array(
            pg_temp.msg('TEST-D282-TRC-1', now() - interval '30 seconds', 10.951, -13.951))) -> 'messages' -> 0 ->> 'qualite',
  'aberrante', 'fichier de test : position jamais qualifiee comme reelle');
SELECT ok((SELECT 'position_simulee' = ANY (motifs_qualite) FROM public.positions_gps
            WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1' AND capture_le = now() - interval '30 seconds'),
  'fichier de test : motif position_simulee');
SELECT is((SELECT position_le FROM public.supervision_dispatch((now() AT TIME ZONE 'Africa/Conakry')::date,
             '00000000-0000-4000-d282-0000000000a1', '00000000-0000-4000-d282-0000000000f1')),
  now() - interval '1 minute', 'supervision du Dispatch : derniere position qualifiee, la position simulee est ignoree');

-- 8. Journal brut : lecture, immuabilite, purge --------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.gps_messages_bruts), 0, 'chef d''exploitation : journal brut non lisible');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('traccar', '[{}]'::jsonb)$$, '42501', NULL,
  'compte connecte : reception par passerelle refusee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT count(*) FROM public.gps_messages_bruts WHERE identifiant_terminal LIKE 'TEST-D282-%') >= 10,
  'administrateur : journal brut lisible');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$UPDATE public.gps_messages_bruts SET motif = 'x' WHERE identifiant_terminal = 'TEST-D282-TRC-1'$$, '42501', NULL,
  'journal brut : aucune mise a jour');
SELECT throws_ok($$SELECT public.gps_purger_messages_bruts(now())$$, '22023', NULL, 'purge : limite trop recente refusee');
INSERT INTO public.gps_messages_bruts (fournisseur, recu_le, identifiant_terminal, resultat, corps)
VALUES ('traccar', now() - interval '40 days', 'TEST-D282-ANCIEN', 'terminal_inconnu', '{}');
SELECT ok((public.gps_purger_messages_bruts() ->> 'supprimes')::integer >= 1, 'purge : messages au-dela de la conservation supprimes');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-ANCIEN')
          AND EXISTS (SELECT 1 FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'purge : seuls les messages anciens partent');
SELECT ok(EXISTS (SELECT 1 FROM public.gps_messages_bruts_purges WHERE supprimes >= 1 AND limite < now() - interval '29 days'),
  'purge journalisee');

SELECT * FROM finish();
ROLLBACK;
