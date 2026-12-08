-- Tests R5 (D-282, migration 20270121090000_r5_passerelle_gps) : reception
-- par passerelle (Traccar, fichier de test). Message de test qualifie et
-- rattache au bon camion ; terminal inconnu, suspendu, remplace (par
-- appareil_remplacer), hors periode, hors service, de type tablette ;
-- doublon, donnee differee, precision absente, bornes ; point invalide ;
-- heure de capture absente ou ambigue ; adaptateur de test reserve aux
-- terminaux TEST- et marque simule ; journal brut (droits, coordonnees
-- retirees d'un refus, immuabilite, troncature, purge) ; supervision du
-- Dispatch lue dans positions_gps sous RLS ; enregistrement d'un terminal
-- de passerelle. Revue independante du 2026-12-08 (M1 a M7, m2, m3, m5,
-- m7, m10). Donnees synthetiques (aucune position reelle), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(76);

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
  p_fix boolean DEFAULT true, p_precision numeric DEFAULT 8) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_strip_nulls(jsonb_build_object('identifiant_terminal', p_terminal,
    'capture_le', to_char(p_capture AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"'),
    'latitude', p_lat, 'longitude', p_lon, 'precision_m', p_precision, 'vitesse_kmh', 18.52, 'cap_deg', 90,
    'fix_valide', p_fix, 'brut', jsonb_build_object('synthetique', true,
      'position', jsonb_build_object('latitude', p_lat, 'longitude', p_lon, 'address', 'adresse synthetique'),
      'device', jsonb_build_object('uniqueId', p_terminal))));
$$;
CREATE FUNCTION pg_temp.recevoir(p_fournisseur text, p_message jsonb) RETURNS jsonb
LANGUAGE sql AS $$ SELECT public.gps_recevoir_passerelle(p_fournisseur, jsonb_build_array(p_message)) -> 'messages' -> 0; $$;

-- Reglages lus par la qualification et la purge : fixes ici (le resultat ne
-- depend pas de la base hote ; tout est annule).
INSERT INTO public.settings (key, value) VALUES
  ('gps_retard_ancienne_minutes', '{"value": "60"}'), ('gps_bruts_conservation_jours', '{"value": "30"}'),
  ('gps_precision_imprecise_m', '{"value": "50"}'), ('gps_tolerance_futur_secondes', '{"value": "120"}'),
  ('gps_vitesse_max_kmh', '{"value": "150"}'), ('gps_precision_aberrante_m', '{"value": "500"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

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
  ('00000000-0000-4000-d282-0000000000b2', 'TEST-D282-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000b3', 'TEST-D282-C3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d282-0000000000a1');
-- TRC-1 sur C1 ; TRC-2 suspendu ; TRC-3 sur C2 (remplace plus bas par
-- TRC-4) ; TAB-6 tablette ; TRC-7 actif, jamais associe ; TRC-8 sur C3
-- (camion hors poste) ; REEL-5 terminal reel (non TEST-).
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, status, site_id) VALUES
  ('00000000-0000-4000-d282-0000000000e1', 'TEST-D282-TRC-1', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e2', 'TEST-D282-TRC-2', 'gps_tracker', 'boitier_gps', 'suspendu', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e3', 'TEST-D282-TRC-3', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e4', 'TEST-D282-TRC-4', 'gps_tracker', 'boitier_gps', 'en_attente', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e5', 'D282-REEL-5', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e6', 'TEST-D282-TAB-6', NULL, 'tablette', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e7', 'TEST-D282-TRC-7', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1'),
  ('00000000-0000-4000-d282-0000000000e8', 'TEST-D282-TRC-8', 'gps_tracker', 'boitier_gps', 'active', '00000000-0000-4000-d282-0000000000a1');
UPDATE public.iot_devices SET derniere_communication = NULL WHERE id = '00000000-0000-4000-d282-0000000000e7';
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, fin, motif) VALUES
  ('00000000-0000-4000-d282-0000000000e1', '00000000-0000-4000-d282-0000000000b1', 'boitier_gps', now() - interval '1 day', NULL, 'Test D282'),
  ('00000000-0000-4000-d282-0000000000e3', '00000000-0000-4000-d282-0000000000b2', 'boitier_gps', now() - interval '1 day', NULL, 'Test D282'),
  ('00000000-0000-4000-d282-0000000000e8', '00000000-0000-4000-d282-0000000000b3', 'boitier_gps', now() - interval '1 day', NULL, 'Test D282');
UPDATE public.iot_devices SET vehicle_id = '00000000-0000-4000-d282-0000000000b2' WHERE id = '00000000-0000-4000-d282-0000000000e3';
-- D-151 : C1 et C2 sont dans l'equipe d'un poste ouvert depuis 6 heures ; C3 non.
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
SELECT ok(NOT has_table_privilege('service_role', 'public.gps_messages_bruts', 'DELETE')
          AND NOT has_table_privilege('service_role', 'public.gps_messages_bruts', 'TRUNCATE')
          AND NOT has_table_privilege('service_role', 'public.gps_messages_bruts_purges', 'TRUNCATE')
          AND has_table_privilege('service_role', 'public.gps_messages_bruts', 'SELECT'),
  'service : lecture seulement, ecriture par les fonctions (m2)');
SELECT ok((SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_recevoir_passerelle(text, jsonb)'::regprocedure)
          AND (SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_purger_messages_bruts(timestamptz)'::regprocedure)
          AND (SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_enregistrer_terminal(text, text, uuid, text, text, text)'::regprocedure),
  'fonctions SECURITY DEFINER avec search_path vide');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('autre', '[{}]'::jsonb)$$, '22023', NULL, 'fournisseur inconnu refuse');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('traccar', '[]'::jsonb)$$, '22023', NULL, 'lot vide refuse');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('traccar', (SELECT jsonb_agg('{}'::jsonb) FROM generate_series(1, 501)))$$,
  '54000', NULL, 'lot de plus de 500 messages refuse');

-- 2. Message de test qualifie et rattache au bon camion ------------------------------------
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '1 minute', 10.95, -13.95)) ->> 'resultat',
  'acceptee', 'message Traccar accepte');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'),
  '00000000-0000-4000-d282-0000000000b1'::uuid, 'position rattachee au camion associe a l''heure de capture (C1)');
SELECT is((SELECT qualite || '|' || source || '|' || vitesse_kmh::text FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'),
  'bonne|boitier|18.52', 'position qualifiee (bonne), source boitier, vitesse en km/h conservee');
SELECT is((SELECT resultat || '|' || vehicle_id::text || '|' || (position_id IS NOT NULL)::text FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'acceptee|00000000-0000-4000-d282-0000000000b1|true', 'journal brut : resultat, camion et position');
SELECT ok((SELECT (corps ->> 'synthetique')::boolean AND corps -> 'position' ? 'latitude' FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'journal brut : message accepte conserve avec ses coordonnees');

-- 3. Doublon (nouvel essai de Traccar) ------------------------------------------------------
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '1 minute', 10.95, -13.95)) ->> 'resultat',
  'deja_recue', 'doublon : deja recue');
SELECT is((SELECT count(*)::integer FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'), 1,
  'doublon : aucune position en plus');
SELECT is((SELECT count(*)::integer FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'), 2,
  'doublon : le nouvel essai reste au journal brut');

-- 4. Terminal inconnu, suspendu, tablette, hors service ---------------------------------------
SELECT is(public.gps_recevoir_passerelle('traccar', jsonb_build_array(
            pg_temp.msg('TEST-D282-INCONNU', now() - interval '1 minute', 10.95, -13.95))) ->> 'terminal_inconnu',
  '1', 'terminal inconnu compte');
SELECT is((SELECT resultat FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-INCONNU'), 'terminal_inconnu',
  'terminal inconnu journalise (a enregistrer par gps_enregistrer_terminal)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-2', now() - interval '1 minute', 10.95, -13.95)) ->> 'motif',
  'suspendu', 'terminal suspendu : refuse avec son statut');
SELECT is((SELECT count(*)::integer FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e2'), 0,
  'terminal suspendu : aucune position');
SELECT ok((SELECT NOT (corps -> 'position' ? 'latitude') AND NOT (corps -> 'position' ? 'longitude') AND NOT (corps -> 'position' ? 'address')
                  AND corps -> 'device' ->> 'uniqueId' = 'TEST-D282-TRC-2'
             FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-2'),
  'journal brut : coordonnees et adresse retirees d''un message refuse (M3)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TAB-6', now() - interval '1 minute', 10.95, -13.95)) ->> 'motif',
  'type_non_passerelle', 'tablette : jamais recue par la passerelle, sans son jeton (m3)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-8', now() - interval '1 minute', 10.95, -13.95)) ->> 'motif',
  'hors_service', 'camion hors poste : position refusee (D-151, hors_service)');

-- 5. Remplacement, hors periode, donnee differee --------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000001');
SELECT ok(public.appareil_remplacer('00000000-0000-4000-d282-0000000000e3', '00000000-0000-4000-d282-0000000000e4',
            'Boitier defectueux (test D282)') IS NOT NULL, 'remplacement de TRC-3 par TRC-4 (appareil_remplacer)');
SELECT pg_temp.se_connecter(NULL);
SELECT is((SELECT (r ->> 'resultat') || '|' || (r ->> 'motif')
             FROM pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-3', now() - interval '1 minute', 10.95, -13.95)) AS r),
  'terminal_inactif|remplace', 'terminal remplace : refuse (statut remplace)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-3', now() - interval '3 hours', 10.90, -13.90)) ->> 'motif',
  'remplace', 'terminal remplace : un point en memoire anterieur au remplacement est refuse aussi (regle D-282)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-4', now() - interval '1 minute', 10.96, -13.96)) ->> 'motif',
  'appareil_non_associe', 'terminal de remplacement : capture anterieure a son association refusee (hors periode)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-4', now(), 10.96, -13.96)) ->> 'resultat',
  'acceptee', 'terminal de remplacement accepte des son association');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e4'),
  '00000000-0000-4000-d282-0000000000b2'::uuid, 'terminal de remplacement rattache a C2');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '3 hours', 10.90, -13.90)) ->> 'qualite',
  'ancienne', 'donnee differee : acceptee, qualite ancienne');
SELECT is((SELECT vehicle_id FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1'
             AND capture_le = now() - interval '3 hours'),
  '00000000-0000-4000-d282-0000000000b1'::uuid, 'donnee differee : rattachee au camion de l''heure de capture (C1)');

-- 6. Precision absente, bornes ----------------------------------------------------------------
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '20 seconds', 10.952, -13.952, true, NULL)) ->> 'qualite',
  'imprecise', 'precision non fournie (accuracy 0 de Traccar) : imprecise (M4)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '4 hours', 10.94, -13.94, true, NULL)) ->> 'qualite',
  'imprecise', 'donnee differee sans precision : imprecise, pas ancienne (M4, documente)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '35 seconds', 10.952, -13.952) || '{"cap_deg": 359.996}') ->> 'resultat',
  'acceptee', 'cap 359.996 : arrondi, ramene a 0, accepte (M1)');
SELECT is((SELECT cap_deg FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1' AND capture_le = now() - interval '35 seconds'),
  0::numeric, 'cap 359.996 enregistre a 0');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '33 seconds', 10.952, -13.952) || '{"vitesse_kmh": 121371.82, "altitude_m": 2000000}') ->> 'resultat',
  'acceptee', 'vitesse et altitude hors des bornes des colonnes : position acceptee sans elles (M1)');
SELECT is((SELECT coalesce(vitesse_kmh::text, 'nulle') || '|' || coalesce(altitude_m::text, 'nulle') || '|' || (details -> 'qualite_terminal' -> 'hors_bornes')::text
             FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1' AND capture_le = now() - interval '33 seconds'),
  'nulle|nulle|["vitesse_kmh", "altitude_m"]', 'valeurs hors bornes nommees, jamais inventees');

-- 7. Point invalide, messages illisibles, heure de capture ---------------------------------------
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-7', now() - interval '50 seconds', 10.95, -13.95, false)) ->> 'motif',
  'fix_invalide', 'point marque invalide par le terminal refuse');
SELECT is((SELECT derniere_communication FROM public.iot_devices WHERE id = '00000000-0000-4000-d282-0000000000e7'), now(),
  'point invalide : le terminal a communique (m5)');
SELECT is(public.gps_recevoir_passerelle('traccar', '[{"latitude": 10.9}, 3]'::jsonb) ->> 'invalide', '2',
  'message sans terminal et element non objet : invalides, journalises');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now(), 10.95, -13.95) - 'capture_le') ->> 'motif',
  'capture_absente', 'heure de capture absente : invalide (M2)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now(), 10.95, -13.95) || '{"capture_le": "pas une date"}') ->> 'motif',
  'champ_invalide', 'heure de capture illisible : invalide');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now(), 10.95, -13.95) || '{"capture_le": "now"}') ->> 'motif',
  'champ_invalide', 'heure de capture « now » refusee (m7)');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now(), 10.95, -13.95) || '{"capture_le": "2026-12-08T10:00:00"}') ->> 'motif',
  'champ_invalide', 'heure de capture sans fuseau refusee (m7)');

-- 8. Adaptateur de test sur fichier : terminaux TEST- seulement, marque simule ---------------
SELECT is(pg_temp.recevoir('fichier_test', pg_temp.msg('TEST-D282-TRC-1', now() - interval '30 seconds', 10.951, -13.951)) ->> 'qualite',
  'aberrante', 'fichier de test : position jamais qualifiee comme reelle');
SELECT ok((SELECT 'position_simulee' = ANY (motifs_qualite) FROM public.positions_gps
            WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1' AND capture_le = now() - interval '30 seconds'),
  'fichier de test : motif position_simulee');
SELECT is(pg_temp.recevoir('fichier_test', pg_temp.msg('D282-REEL-5', now() - interval '30 seconds', 10.951, -13.951)) ->> 'motif',
  'terminal_non_test', 'fichier de test : terminal reel refuse (M2)');
SELECT is(pg_temp.recevoir('fichier_test', pg_temp.msg('TEST-D282-TRC-1', now(), 10.95, -13.95) - 'capture_le') ->> 'motif',
  'capture_absente', 'fichier de test sans heure : refuse, jamais enregistre sans marque de simulation (M2)');

-- 9. Supervision du Dispatch sous RLS ----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT position_le FROM public.supervision_dispatch((now() AT TIME ZONE 'Africa/Conakry')::date,
             '00000000-0000-4000-d282-0000000000a1', '00000000-0000-4000-d282-0000000000f1')),
  now() - interval '33 seconds',
  'supervision (chef d''exploitation, RLS) : derniere position qualifiee (-33 s) ; plus recentes imprecise (-20 s) et simulee (-30 s) ignorees');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);

-- 10. Enregistrement d'un terminal de passerelle (M6) ---------------------------------------
SELECT throws_ok($$SELECT public.gps_enregistrer_terminal('TEST-D282-NOUVEAU', 'traceur', '00000000-0000-4000-d282-0000000000a1', 'Pose')$$,
  '42501', NULL, 'enregistrement : refuse sans droit de gestion de flotte');
SELECT ok(NOT has_function_privilege('anon', 'public.gps_enregistrer_terminal(text, text, uuid, text, text, text)', 'EXECUTE'),
  'enregistrement : ferme aux visiteurs');
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.gps_enregistrer_terminal('TEST-D282-TAB-9', 'tablette', '00000000-0000-4000-d282-0000000000a1', 'Pose')$$,
  '22023', NULL, 'enregistrement : une tablette passe par l''invitation');
SELECT throws_ok($$SELECT public.gps_enregistrer_terminal('TEST-D282-TRC-1', 'boitier_gps', '00000000-0000-4000-d282-0000000000a1', 'Pose')$$,
  '23505', NULL, 'enregistrement : identifiant deja connu refuse');
SELECT throws_ok($$SELECT public.gps_enregistrer_terminal('TEST-D282-NOUVEAU', 'traceur', '00000000-0000-4000-d282-0000000000a1', '')$$,
  '22023', NULL, 'enregistrement : motif obligatoire');
SELECT ok(public.gps_enregistrer_terminal('TEST-D282-NOUVEAU', 'traceur', '00000000-0000-4000-d282-0000000000a1',
            'Pose du traceur (test)', 'Modele X') IS NOT NULL, 'enregistrement d''un traceur par l''administrateur');
RESET ROLE;
SELECT is((SELECT statut || '|' || type_appareil || '|' || (jeton_hash IS NULL)::text FROM public.iot_devices WHERE device_id = 'TEST-D282-NOUVEAU'),
  'en_attente|traceur|true', 'terminal enregistre en attente, sans jeton');
SELECT ok(EXISTS (SELECT 1 FROM public.appareils_evenements a JOIN public.iot_devices d ON d.id = a.appareil_id
                   WHERE d.device_id = 'TEST-D282-NOUVEAU' AND a.evenement = 'enregistrement' AND (a.details ->> 'passerelle')::boolean),
  'enregistrement journalise');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-NOUVEAU', now() - interval '2 minutes', 10.95, -13.95)) ->> 'motif',
  'en_attente', 'terminal en attente : refuse jusqu''a son association');
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000001');
SELECT ok(public.appareil_associer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D282-NOUVEAU'),
            '00000000-0000-4000-d282-0000000000b1', 'Pose sur C1 (test)', now() - interval '5 minutes') IS NOT NULL,
  'association du traceur a C1 (appareil_associer)');
SELECT pg_temp.se_connecter(NULL);
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-NOUVEAU', now() - interval '2 minutes', 10.95, -13.95)) ->> 'resultat',
  'acceptee', 'traceur associe : position acceptee');

-- 10 bis. Contre-verification R5 (constat 7) : perimetre, bornes, identifiant, erreurs ----------
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d282-0000000000a2', 'Autre site D282', 'mine');
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.gps_enregistrer_terminal('TEST-D282-AUTRE', 'traceur', '00000000-0000-4000-d282-0000000000a2', 'Pose')$$,
  '42501', 'Site hors de votre perimetre', 'enregistrement : site hors du perimetre du chef refuse');
SELECT ok(public.gps_enregistrer_terminal('TEST-D282-SITE', 'traceur', '00000000-0000-4000-d282-0000000000a1', 'Pose (test)') IS NOT NULL,
  'enregistrement : site du perimetre du chef accepte');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
SELECT is((SELECT r ->> 'resultat' || '|' || (r ->> 'motif') FROM pg_temp.recevoir('traccar',
             pg_temp.msg(repeat('T', 129), now() - interval '1 minute', 10.95, -13.95)) AS r),
  'invalide|terminal_trop_long', 'identifiant de plus de 128 caracteres : invalide');
SELECT is(pg_temp.recevoir('traccar', pg_temp.msg('TEST-D282-TRC-1', now() - interval '50 seconds', 10.95, -13.95, true, 12345678)) ->> 'resultat',
  'acceptee', 'precision hors bornes : position conservee');
SELECT is((SELECT coalesce(precision_m::text, 'nulle') || '|' || (details -> 'qualite_terminal' -> 'hors_bornes')::text
             FROM public.positions_gps WHERE appareil_id = '00000000-0000-4000-d282-0000000000e1' ORDER BY id DESC LIMIT 1),
  'nulle|["precision_m"]', 'precision hors bornes : valeur mise a vide et signalee');
SELECT ok((SELECT position('WHEN others' IN p.prosrc) = 0 AND position('data_exception' IN p.prosrc) > 0
             FROM pg_proc p WHERE p.oid = 'public.gps_recevoir_passerelle(text, jsonb)'::regprocedure),
  'reception : seules les erreurs de donnee (22) et de contrainte (23) sont journalisees ; toute autre erreur remonte et Traccar renvoie (constat 1)');

-- 11. Journal brut : lecture, immuabilite, troncature, purge ----------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.gps_messages_bruts), 0, 'chef d''exploitation : journal brut non lisible');
SELECT throws_ok($$SELECT public.gps_recevoir_passerelle('traccar', '[{}]'::jsonb)$$, '42501', NULL,
  'compte connecte : reception par passerelle refusee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d282-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT count(*) FROM public.gps_messages_bruts WHERE identifiant_terminal LIKE 'TEST-D282-%') >= 20,
  'administrateur : journal brut lisible');
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$UPDATE public.gps_messages_bruts SET motif = 'x' WHERE identifiant_terminal = 'TEST-D282-TRC-1'$$, '42501', NULL,
  'journal brut : aucune mise a jour');
SELECT throws_ok($$TRUNCATE public.gps_messages_bruts_purges$$, '42501', NULL, 'journal des purges : aucune troncature (m2)');
SELECT throws_ok($$SELECT public.gps_purger_messages_bruts(now())$$, '22023', NULL, 'purge : limite trop recente refusee');
INSERT INTO public.gps_messages_bruts (fournisseur, recu_le, identifiant_terminal, resultat, corps)
VALUES ('traccar', now() - interval '40 days', 'TEST-D282-ANCIEN', 'terminal_inconnu', '{}');
SELECT ok((public.gps_purger_messages_bruts() ->> 'supprimes')::integer >= 1, 'purge : messages au-dela de la conservation supprimes');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-ANCIEN')
          AND EXISTS (SELECT 1 FROM public.gps_messages_bruts WHERE identifiant_terminal = 'TEST-D282-TRC-1'),
  'purge : seuls les messages anciens partent');
SELECT ok(EXISTS (SELECT 1 FROM public.gps_messages_bruts_purges WHERE supprimes >= 1 AND limite < now() - interval '29 days'
                   AND auteur IS NOT NULL AND auteur <> ''),
  'purge journalisee avec son auteur (M3)');
SET LOCAL ROLE service_role;
SELECT ok((public.gps_purger_messages_bruts() ->> 'supprimes') IS NOT NULL, 'purge appelable par service_role (tache planifiee hors superutilisateur)');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
