-- Tests (D-213) : etapes de la rotation declarees par la tablette, confirmees ou
-- rejetees par le bureau (migration 20261226090000_etapes_voyage_tablette).
-- La tablette ne fait jamais avancer le voyage ; jeton, service et voyage engage
-- exiges ; transitions permises depuis l'etat effectif ; idempotence ; droits et
-- perimetre du bureau. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(53);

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

-- Controle avant depart et habilitations non exiges ici (annule en fin).
DELETE FROM public.settings WHERE key = 'controle_depart_exige';
DELETE FROM public.habilitations_requises;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d213-000000000001', 'pointeur.d213@exemple.invalid'),
  ('00000000-0000-4000-d213-000000000002', 'hors.perimetre.d213@exemple.invalid'),
  ('00000000-0000-4000-d213-000000000003', 'lecteur.d213@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d213-0000000000a1', 'Mine D213', 'mine'),
  ('00000000-0000-4000-d213-0000000000a2', 'Port D213', 'depot'),
  ('00000000-0000-4000-d213-0000000000a3', 'Autre site D213', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d213-000000000001', 'operations_manager', 'Pointeur D213', 'active', '00000000-0000-4000-d213-0000000000a1'),
  ('00000000-0000-4000-d213-000000000002', 'operations_manager', 'Hors perimetre D213', 'active', '00000000-0000-4000-d213-0000000000a3'),
  ('00000000-0000-4000-d213-000000000003', 'driver', 'Lecteur D213', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- Le camion est rattache a un AUTRE site que celui du voyage : le site de l'evenement est
-- celui du voyage (les camions servent tous les sites).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d213-0000000000b1', 'TEST-D213-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d213-0000000000a3'),
  ('00000000-0000-4000-d213-0000000000b2', 'TEST-D213-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d213-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d213-0000000000d1', 'Chauffeur D213', 'TEST-D213-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d213-0000000000e1', 'TEST-D213-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d213-0001', 'active', '00000000-0000-4000-d213-0000000000a1'),
  ('00000000-0000-4000-d213-0000000000e2', 'TEST-D213-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d213-0002', 'active', '00000000-0000-4000-d213-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d213-0000000000e1', '00000000-0000-4000-d213-0000000000b1', 'tablette', now() - interval '1 day', 'Test D213'),
  ('00000000-0000-4000-d213-0000000000e2', '00000000-0000-4000-d213-0000000000b2', 'tablette', now() - interval '1 day', 'Test D213');
-- Service ouvert sur la premiere tablette seulement.
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d213-0000000000c1', '00000000-0000-4000-d213-0000000000e1', '00000000-0000-4000-d213-0000000000b1',
   '00000000-0000-4000-d213-0000000000d1', now() - interval '3 hours');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-d213-0000000000f1', 'TEST-D213-V1', current_date, '00000000-0000-4000-d213-0000000000b1',
   '00000000-0000-4000-d213-0000000000d1', '00000000-0000-4000-d213-0000000000a1', '00000000-0000-4000-d213-0000000000a2', 'ASSIGNED');

-- 1. Socle et droits -------------------------------------------------------------------------
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'appareil_declarer_etape_voyage' AND actif AND decision = 'D-213'),
  ARRAY['appareil'], 'liste blanche : declaration d''etape pour l''appareil seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_declarer_etape_voyage(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE'),
  'declaration : ni anon ni authenticated en appel direct (porte appareil_synchroniser seulement)');
SELECT ok(has_function_privilege('authenticated', 'public.confirmer_etape_voyage(uuid, text)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.rejeter_etape_voyage(uuid, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.confirmer_etape_voyage(uuid, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.rejeter_etape_voyage(uuid, text)', 'EXECUTE'),
  'confirmation et rejet : comptes seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.terrain_voyage_engage(uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_voyage_engage(uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_etapes_en_attente(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.etape_voyage_a_traiter(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.etapes_voyage_declarables()', 'EXECUTE'),
  'fonctions internes fermees aux comptes et a anon');
SELECT ok(NOT has_table_privilege('anon', 'public.v_etapes_voyage_a_confirmer', 'SELECT')
          AND has_table_privilege('authenticated', 'public.v_etapes_voyage_a_confirmer', 'SELECT'),
  'file du bureau : lecture par les comptes seulement');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_declarer_etape_voyage', 'confirmer_etape_voyage', 'rejeter_etape_voyage', 'etape_voyage_a_traiter',
                              'terrain_voyage_engage', 'terrain_etapes_en_attente', 'gps_objet_service')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 7,
  'SECURITY DEFINER avec search_path vide');

-- 2. Jeton, association, service --------------------------------------------------------------
SELECT pg_temp.tablette(NULL);
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING')$$, '28000', NULL,
  'sans jeton : refus 28000');
SELECT pg_temp.tablette('jeton-tablette-d213-0001');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING')$$, '42501', NULL,
  'appel RPC direct par anon refuse, meme avec jeton');
RESET ROLE;
SELECT pg_temp.tablette('jeton-tablette-d213-0002');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING')$$, 'P0001',
  'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture', 'refus sans service ouvert');

-- 3. Valeurs et transitions refusees ------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d213-0001');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'WEIGHED_OUT')$$, '22023', NULL,
  'pesee non declarable par la tablette');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'CANCELLED')$$, '22023', NULL,
  'exception non declarable par la tablette');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'LOADING')$$, '22023', NULL,
  'transition non permise depuis l''etat courant (affecte vers en chargement) refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now() + interval '1 hour', 'AT_LOADING')$$, '22023', NULL,
  'heure de capture future refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING', NULL, 7.6, -8.4)$$, '22023', NULL,
  'position sans son heure refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING', NULL, 7.6, -8.4, 'NaN'::numeric, now())$$, '22023', NULL,
  'precision NaN refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING', NULL, 'NaN'::double precision, -8.4, NULL, now())$$, '22023', NULL,
  'latitude NaN refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now(), 'AT_LOADING', NULL, NULL, NULL, NULL, NULL, '00000000-0000-4000-d213-0000000000ff')$$,
  '22023', NULL, 'voyage envoye different du voyage engage : refus');

-- 4. Declaration par la porte de l'appareil -------------------------------------------------------
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd213-sync-1', 'fonction', 'appareil_declarer_etape_voyage', 'capture_le', now() - interval '40 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d213-000000000c01', 'capture_le', now() - interval '40 minutes',
                                 'etape', 'AT_LOADING', 'latitude', 7.6, 'longitude', -8.4, 'precision_m', 6,
                                 'position_capture_le', now() - interval '40 minutes',
                                 'trip_id', '00000000-0000-4000-d213-0000000000f1', 'driver_id', '00000000-0000-4000-d213-0000000000d1'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id') IS NOT NULL,
  'synchronisation : etape acceptee, evenement cree');
SELECT set_config('t.e1', current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id', true);
SELECT ok((SELECT type = 'etape_voyage' AND statut = 'a_qualifier' AND source = 'chauffeur' AND module = 'trips'
             AND trip_id = '00000000-0000-4000-d213-0000000000f1' AND vehicle_id = '00000000-0000-4000-d213-0000000000b1'
             AND driver_id = '00000000-0000-4000-d213-0000000000d1' AND service_id = '00000000-0000-4000-d213-0000000000c1'
             AND site_id = '00000000-0000-4000-d213-0000000000a1' AND auteur IS NULL
             AND capture_le = now() - interval '40 minutes' AND latitude = 7.6 AND position_capture_le IS NOT NULL
             AND donnees ->> 'etape' = 'AT_LOADING' AND donnees ->> 'etat_depuis' = 'ASSIGNED'
             FROM pg_temp.ev(current_setting('t.e1'))),
  'evenement a qualifier : camion, chauffeur, voyage fixes par le serveur ; site du voyage (pas du camion) ; heure et position conservees');
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-d213-0000000000f1'), 'ASSIGNED',
  'la tablette ne fait pas avancer le voyage');
SELECT is((SELECT count(*)::int FROM public.trip_events WHERE trip_id = '00000000-0000-4000-d213-0000000000f1'), 0,
  'aucun evenement du voyage cree par la tablette');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle WHERE evenement_id = current_setting('t.e1')::uuid), 0,
  'aucun dossier au centre de controle pour une etape declaree (file propre)');

-- 5. Idempotence --------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d213-0001');
SELECT is(public.appareil_declarer_etape_voyage('00000000-0000-4000-d213-000000000c01', now(), 'LOADING'),
  current_setting('t.e1')::uuid, 'idempotence : meme client_id, meme evenement, valeurs du renvoi ignorees');
SET LOCAL ROLE anon;
SELECT is(public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd213-sync-1', 'fonction', 'appareil_declarer_etape_voyage', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d213-000000000c01', 'capture_le', now(), 'etape', 'AT_LOADING')))) -> 0 ->> 'accuse',
  'deja_recu', 'porte : operation deja recue, jamais rejouee');
RESET ROLE;
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur('00000000-0000-4000-d213-000000000c01', now(), 'km', 10, 'autre')$$, '23505', NULL,
  'client_id deja employe pour une etape : conflit pour un autre type');

-- 6. Enchainement hors ligne : etat effectif = derniere etape en attente -----------------------------
SELECT set_config('t.e2', public.appareil_declarer_etape_voyage('00000000-0000-4000-d213-000000000c02', now() - interval '30 minutes', 'LOADING')::text, true);
SELECT is((pg_temp.ev(current_setting('t.e2'))).donnees ->> 'etat_depuis', 'AT_LOADING',
  'etape suivante acceptee depuis l''etape encore en attente de confirmation');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now() - interval '29 minutes', 'LOADING')$$, '22023', NULL,
  'meme etape declaree deux fois : refus lisible (attendre la confirmation)');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now() - interval '29 minutes', 'AT_LOADING')$$, '22023', NULL,
  'retour en arriere refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now() - interval '35 minutes', 'LOADED')$$, '22023', NULL,
  'etape anterieure a la derniere etape declaree : refus (ordre)');

-- 7. Objet service de la tablette ------------------------------------------------------------------
SELECT set_config('t.service', public.gps_objet_service('00000000-0000-4000-d213-0000000000e1')::text, true);
SELECT ok((current_setting('t.service')::jsonb ->> 'trip_id') = '00000000-0000-4000-d213-0000000000f1'
          AND (current_setting('t.service')::jsonb ->> 'trip_etat') = 'ASSIGNED'
          AND (current_setting('t.service')::jsonb ->> 'trip_reference') = 'TEST-D213-V1'
          AND (current_setting('t.service')::jsonb ? 'session_id') AND (current_setting('t.service')::jsonb ? 'collecte_autorisee'),
  'objet service : voyage engage, etat et reference ; champs de l''APK 0.2.0 conserves');
SELECT is((SELECT array_agg(x ->> 'etape') FROM jsonb_array_elements(current_setting('t.service')::jsonb -> 'etapes_en_attente') x),
  ARRAY['AT_LOADING', 'LOADING'], 'objet service : etapes en attente dans l''ordre de capture');

-- 8. File du bureau, droits et perimetre ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d213-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT array_agg(etape || ':' || confirmable::text || ':' || precedentes_en_attente::text ORDER BY capture_le)
             FROM public.v_etapes_voyage_a_confirmer WHERE trip_id = '00000000-0000-4000-d213-0000000000f1'),
  ARRAY['AT_LOADING:true:0', 'LOADING:false:1'], 'file du bureau : etapes du voyage, confirmable dans l''ordre seulement');
SELECT ok((SELECT immatriculation = 'TEST-D213-C1' AND chauffeur_nom = 'Chauffeur D213' AND trip_reference = 'TEST-D213-V1' AND position_fournie
             FROM public.v_etapes_voyage_a_confirmer WHERE id = current_setting('t.e1')::uuid),
  'file du bureau : camion, chauffeur, voyage, position fournie');
SELECT throws_ok(format('SELECT public.confirmer_etape_voyage(%L)', current_setting('t.e2')), '22023', NULL,
  'confirmation hors ordre refusee (etape precedente non confirmee)');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d213-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_etapes_voyage_a_confirmer WHERE trip_id = '00000000-0000-4000-d213-0000000000f1'), 0,
  'hors perimetre : file vide');
SELECT throws_ok(format('SELECT public.confirmer_etape_voyage(%L)', current_setting('t.e1')), 'P0002', NULL,
  'hors perimetre : confirmation refusee (introuvable)');
SELECT throws_ok(format('SELECT public.rejeter_etape_voyage(%L, %L)', current_setting('t.e1'), 'Motif hors perimetre'), 'P0002', NULL,
  'hors perimetre : rejet refuse');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-d213-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.confirmer_etape_voyage(%L)', current_setting('t.e1')), '42501', NULL,
  'sans droit d''ecriture sur les voyages : confirmation refusee');
RESET ROLE;

-- 9. Confirmation : le voyage avance, sous l'identite du confirmateur, a l'heure de capture ----------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d213-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.te', public.confirmer_etape_voyage(current_setting('t.e1')::uuid, 'Vu au poste de chargement')::text, true);
SELECT throws_ok(format('SELECT public.confirmer_etape_voyage(%L)', current_setting('t.e1')), '22023', NULL,
  'etape deja confirmee : refus');
RESET ROLE;
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-d213-0000000000f1'), 'AT_LOADING',
  'confirmation : le voyage avance par avancer_voyage');
SELECT ok((SELECT etat_avant = 'ASSIGNED' AND etat_apres = 'AT_LOADING' AND survenu_le = now() - interval '40 minutes'
             AND auteur = '00000000-0000-4000-d213-000000000001' AND note LIKE '%' || current_setting('t.e1') || '%'
             FROM public.trip_events WHERE id = current_setting('t.te')::uuid),
  'evenement du voyage : heure de capture de la declaration, auteur = confirmateur, declaration citee');
SELECT ok((SELECT statut = 'qualifie' AND objet_type = 'voyage' AND objet_id = '00000000-0000-4000-d213-0000000000f1'
             AND qualifie_par = '00000000-0000-4000-d213-000000000001' AND commentaire_qualification = 'Vu au poste de chargement'
             FROM pg_temp.ev(current_setting('t.e1'))),
  'declaration qualifiee et rattachee au voyage');
SELECT is((SELECT array_agg(action ORDER BY le, action) FROM public.evenements_operationnels_journal WHERE evenement_id = current_setting('t.e1')::uuid),
  ARRAY['creation', 'qualification', 'rattachement'], 'journal de la declaration : creation, qualification, rattachement');

-- 10. Rejet motive : le voyage ne change pas ------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d213-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format('SELECT public.rejeter_etape_voyage(%L, %L)', current_setting('t.e2'), 'non'), '22023', NULL,
  'rejet sans motif suffisant refuse');
SELECT lives_ok(format('SELECT public.rejeter_etape_voyage(%L, %L)', current_setting('t.e2'), 'Chargeuse en panne, pas encore charge'),
  'rejet motive');
SELECT throws_ok(format('SELECT public.rejeter_etape_voyage(%L, %L)', current_setting('t.e2'), 'Deuxieme rejet'), '22023', NULL,
  'etape deja rejetee : decision definitive');
SELECT is((SELECT count(*)::int FROM public.v_etapes_voyage_a_confirmer WHERE trip_id = '00000000-0000-4000-d213-0000000000f1'), 0,
  'file du bureau videe apres decision');
RESET ROLE;
SELECT ok((SELECT statut = 'rejete' AND motif_rejet = 'Chargeuse en panne, pas encore charge' AND objet_id IS NULL
             FROM pg_temp.ev(current_setting('t.e2'))),
  'declaration rejetee avec son motif, jamais rattachee');
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-d213-0000000000f1'), 'AT_LOADING',
  'rejet : le voyage ne change pas');
SELECT ok((public.gps_objet_service('00000000-0000-4000-d213-0000000000e1') -> 'derniere_etape_rejetee' ->> 'motif') = 'Chargeuse en panne, pas encore charge'
          AND jsonb_array_length(public.gps_objet_service('00000000-0000-4000-d213-0000000000e1') -> 'etapes_en_attente') = 0
          AND (public.gps_objet_service('00000000-0000-4000-d213-0000000000e1') ->> 'trip_etat') = 'AT_LOADING',
  'objet service : etat confirme, rejet et son motif rendus a la tablette');

-- 11. La tablette redeclare depuis l'etat confirme -------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d213-0001');
SELECT lives_ok($$SELECT public.appareil_declarer_etape_voyage(gen_random_uuid(), now() - interval '10 minutes', 'LOADING')$$,
  'nouvelle declaration depuis l''etat confirme');
SELECT ok((SELECT bool_and(d.id IS NULL) FROM public.evenements_operationnels e
             LEFT JOIN public.dossiers_controle d ON d.evenement_id = e.id
            WHERE e.type = 'etape_voyage' AND e.trip_id = '00000000-0000-4000-d213-0000000000f1'),
  'aucune etape declaree n''ouvre de dossier, meme apres decision');
SELECT is((SELECT count(*)::int FROM public.evenements_operationnels WHERE type = 'etape_voyage' AND trip_id = '00000000-0000-4000-d213-0000000000f1'), 3,
  'declarations conservees (aucune suppression)');

SELECT * FROM finish();
ROLLBACK;
