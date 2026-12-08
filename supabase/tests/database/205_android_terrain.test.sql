-- Tests (D-221) : saisies structurees de la tablette Android (migration
-- 20261222090000_android_terrain). Ticket de pesee, releve de compteur,
-- carburant recu, immobilisation : jeton exige, camion et chauffeur fixes par le
-- serveur, valeurs impossibles refusees, ecarts consignes jamais corriges,
-- aucune piece metier creee, liste blanche reservee a l'appareil, refus puis
-- correction liee (D-210) par la porte de l'appareil, listes de choix bornees
-- au camion. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(57);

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

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-d221-000000000001', 'exploitation.d221@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d221-0000000000a1', 'Mine D221', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d221-000000000001', 'operations_manager', 'Exploitation D221', 'active', '00000000-0000-4000-d221-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d221-0000000000b1', 'TEST-D221-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d221-0000000000a1'),
  ('00000000-0000-4000-d221-0000000000b2', 'TEST-D221-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d221-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-d221-0000000000d1', 'Chauffeur D221', 'TEST-D221-P1', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d221-0000000000a1');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d221-0000000000e1', 'TEST-D221-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d221-0001', 'active', '00000000-0000-4000-d221-0000000000a1'),
  ('00000000-0000-4000-d221-0000000000e2', 'TEST-D221-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d221-0002', 'active', '00000000-0000-4000-d221-0000000000a1');
-- Seule la premiere tablette est associee a un camion.
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d221-0000000000e1', '00000000-0000-4000-d221-0000000000b1', 'tablette', now() - interval '1 day', 'Test D221');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d221-0000000000c1', '00000000-0000-4000-d221-0000000000e1', '00000000-0000-4000-d221-0000000000b1',
   '00000000-0000-4000-d221-0000000000d1', now() - interval '2 hours');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id) VALUES
  ('00000000-0000-4000-d221-0000000000f1', 'TEST-D221-V1', current_date, '00000000-0000-4000-d221-0000000000b1'),
  ('00000000-0000-4000-d221-0000000000f2', 'TEST-D221-V2', current_date, '00000000-0000-4000-d221-0000000000b2');

-- 1. Socle et droits -------------------------------------------------------------------------
SELECT is((SELECT array_agg(fonction ORDER BY fonction) FROM public.sync_operations_autorisees
            WHERE decision = 'D-221' AND emetteurs = ARRAY['appareil'] AND actif
              AND NOT ('22023' = ANY (codes_conflit))),
  ARRAY['appareil_declarer_immobilisation', 'appareil_declarer_reception_carburant', 'appareil_declarer_releve_compteur', 'appareil_declarer_ticket_pesee'],
  'liste blanche : quatre saisies, appareil seulement, valeur refusee = refus (pas d''arbitrage)');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_declarer_ticket_pesee(uuid, timestamptz, text, text, numeric, numeric, numeric, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_declarer_releve_compteur(uuid, timestamptz, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.appareil_declarer_reception_carburant(uuid, timestamptz, numeric, text, numeric, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.appareil_declarer_immobilisation(uuid, text, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_listes_terrain()', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_synchroniser(jsonb)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.terrain_saisie_creer(text, uuid, timestamptz, text, jsonb, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_saisie_creer(text, uuid, timestamptz, text, jsonb, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_saisie_existante(uuid, text)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.terrain_nombre_fini(numeric)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.terrain_causes_immobilisation()', 'EXECUTE'),
  'saisies seulement par la porte appareil_synchroniser (aucun appel RPC direct) ; listes au jeton ; internes fermees');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_declarer_ticket_pesee', 'appareil_declarer_releve_compteur', 'appareil_declarer_reception_carburant',
                              'appareil_declarer_immobilisation', 'terrain_saisie_creer', 'terrain_saisie_existante', 'appareil_listes_terrain')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 7,
  'SECURITY DEFINER avec search_path vide');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_declarer_ticket_pesee', 'appareil_declarer_releve_compteur', 'appareil_declarer_reception_carburant', 'appareil_declarer_immobilisation')), 4,
  'une seule signature par fonction (appel par la porte de synchronisation)');
SELECT ok((SELECT bool_and(pg_get_constraintdef(c.oid) LIKE '%''' || x.code || '''%')
             FROM public.terrain_causes_immobilisation() x, pg_constraint c
            WHERE c.conrelid = 'public.immobilisations'::regclass AND c.contype = 'c' AND pg_get_constraintdef(c.oid) LIKE '%cause%'),
  'causes proposees = valeurs admises par immobilisations.cause');

-- 2. Jeton et association -----------------------------------------------------------------------
-- Les saisies sont appelees ici comme par la porte (role proprietaire), le jeton etant
-- lu dans les en-tetes ; le role anon ne peut pas les appeler directement.
SELECT pg_temp.tablette(NULL);
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T1', 't', 30)$$, '28000', NULL, 'ticket sans jeton : refus 28000');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_listes_terrain()$$, '28000', NULL, 'listes sans jeton : refus 28000');
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T1', 't', 30)$$, '42501', NULL,
  'appel RPC direct par anon refuse, meme avec jeton (garde de version et archive de la porte)');
SELECT pg_temp.tablette('jeton-tablette-d221-0002');
SELECT throws_ok($$SELECT public.appareil_listes_terrain()$$, 'P0001', NULL, 'listes : tablette sans camion refusee');
RESET ROLE;
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'km', 1000, 'prise_de_poste')$$, 'P0001', NULL,
  'tablette sans camion : refus appareil_non_associe');

-- 3. Ticket de pesee ------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SELECT set_config('t.client', gen_random_uuid()::text, true);
SELECT set_config('t.ticket', public.appareil_declarer_ticket_pesee(current_setting('t.client')::uuid, now() - interval '10 minutes', ' CBG-0042 ', 't',
  38.5, 52.5, 14, 'Pont bascule 2', 7.6, -8.4, 5, now() - interval '10 minutes', '00000000-0000-4000-d221-0000000000f1')::text, true);
SELECT is(public.appareil_declarer_ticket_pesee(current_setting('t.client')::uuid, now(), 'AUTRE', 't', 1),
  current_setting('t.ticket')::uuid, 'idempotence : meme client_id, meme evenement, valeurs du renvoi ignorees');
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(current_setting('t.client')::uuid, now(), 'km', 10, 'autre')$$, '23505', NULL,
  'client_id deja employe pour un autre type : conflit, jamais l''evenement d''un autre type');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T3', 't', 'NaN'::numeric)$$, '22023', NULL,
  'poids NaN refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T3', 't', NULL, 'Infinity'::numeric, 14)$$, '22023', NULL,
  'brut infini refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), '', 't', 30)$$, '22023', NULL, 'numero de ticket requis');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 'lb', 30)$$, '22023', NULL, 'unite de poids inconnue refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't')$$, '22023', NULL, 'aucun poids : refus');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't', -1)$$, '22023', NULL, 'poids negatif refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't', NULL, 50)$$, '22023', NULL, 'brut sans tare refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't', NULL, 14, 52.5)$$, '22023', NULL, 'tare superieure au brut refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't', 40, 52.5, 14)$$, '22023', NULL,
  'net different de brut moins tare : refus, jamais corrige');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now() + interval '1 hour', 'T2', 't', 30)$$, '22023', NULL,
  'heure de capture future refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_ticket_pesee(gen_random_uuid(), now(), 'T2', 't', 30, NULL, NULL, NULL, 7.6, -8.4)$$, '22023', NULL,
  'position sans son heure refusee (jamais estimee)');
SELECT set_config('t.doublon', public.appareil_declarer_ticket_pesee(gen_random_uuid(), now() - interval '5 minutes', 'cbg-0042', 't', 38.5,
  NULL, NULL, NULL, NULL, NULL, NULL, NULL, '00000000-0000-4000-d221-0000000000f2', '00000000-0000-4000-d221-0000000000ff')::text, true);
RESET ROLE;
SELECT ok((SELECT type = 'ticket_pesee' AND module = 'trips' AND statut = 'a_qualifier' AND source = 'chauffeur'
             AND vehicle_id = '00000000-0000-4000-d221-0000000000b1' AND driver_id = '00000000-0000-4000-d221-0000000000d1'
             AND service_id = '00000000-0000-4000-d221-0000000000c1' AND site_id = '00000000-0000-4000-d221-0000000000a1'
             AND trip_id = '00000000-0000-4000-d221-0000000000f1' AND auteur IS NULL AND capture_le = now() - interval '10 minutes'
             AND donnees = '{"numero_ticket": "CBG-0042", "unite_poids": "t", "poids_net": 38.5, "poids_brut": 52.5, "tare": 14}'::jsonb
             FROM pg_temp.ev(current_setting('t.ticket'))),
  'ticket : camion et chauffeur fixes par le serveur, valeurs saisies telles quelles, a qualifier');
SELECT ok((SELECT trip_id IS NULL AND donnees -> 'incoherences' ? 'numero_ticket_deja_declare'
             AND donnees -> 'incoherences' ? 'voyage_hors_camion' AND donnees -> 'incoherences' ? 'chauffeur_different_du_service'
             AND donnees ->> 'voyage_declare' = '00000000-0000-4000-d221-0000000000f2'
             FROM pg_temp.ev(current_setting('t.doublon'))),
  'ticket au numero deja declare, voyage d''un autre camion, chauffeur different : consignes, jamais substitues');
SELECT is((SELECT count(*)::int FROM public.evenements_operationnels_journal WHERE evenement_id = current_setting('t.ticket')::uuid AND action = 'creation'), 1,
  'creation journalisee une fois');

-- 4. Releve de compteur ---------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SELECT set_config('t.km1', public.appareil_declarer_releve_compteur(gen_random_uuid(), now() - interval '90 minutes', 'km', 120500, 'prise_de_poste')::text, true);
SELECT set_config('t.km2', public.appareil_declarer_releve_compteur(gen_random_uuid(), now() - interval '30 minutes', 'KM', 120450, 'fin_de_poste')::text, true);
SELECT set_config('t.h1', public.appareil_declarer_releve_compteur(gen_random_uuid(), now() - interval '20 minutes', 'heure', 3000, 'autre')::text, true);
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'mile', 10, 'autre')$$, '22023', NULL, 'unite inconnue refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'km', -5, 'autre')$$, '22023', NULL, 'compteur negatif refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'km', 5, 'pause')$$, '22023', NULL, 'moment inconnu refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'km', 'Infinity'::numeric, 'autre')$$, '22023', NULL,
  'compteur infini refuse');
-- Releve arrive apres coup (file hors ligne), capture entre km1 et km2, valeur superieure a km2.
SELECT set_config('t.km3', public.appareil_declarer_releve_compteur(gen_random_uuid(), now() - interval '60 minutes', 'km', 120600, 'autre')::text, true);
RESET ROLE;
SELECT ok((SELECT donnees = '{"unite": "km", "valeur": 120500, "moment": "prise_de_poste"}'::jsonb FROM pg_temp.ev(current_setting('t.km1'))),
  'releve : unite, valeur et moment saisis');
SELECT ok((SELECT (donnees ->> 'valeur')::numeric = 120450 AND (donnees ->> 'valeur_precedente')::numeric = 120500
             AND donnees -> 'incoherences' ? 'compteur_inferieur_au_releve_precedent' FROM pg_temp.ev(current_setting('t.km2'))),
  'baisse du compteur consignee avec la valeur precedente, valeur saisie conservee');
SELECT ok((SELECT NOT (donnees ? 'incoherences') FROM pg_temp.ev(current_setting('t.h1'))), 'heures : comparees aux seules heures');
SELECT ok((SELECT donnees -> 'incoherences' = '["compteur_superieur_au_releve_suivant"]'::jsonb AND (donnees ->> 'valeur_suivante')::numeric = 120450
             FROM pg_temp.ev(current_setting('t.km3'))),
  'releve arrive dans le desordre : compare aussi au releve suivant, ecart consigne');

-- 5. Carburant recu ---------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SELECT set_config('t.fuel', public.appareil_declarer_reception_carburant(gen_random_uuid(), now() - interval '15 minutes', 250.5, 'BON-77', 120480, 'km')::text, true);
SELECT throws_ok($$SELECT public.appareil_declarer_reception_carburant(gen_random_uuid(), now(), 0)$$, '22023', NULL, 'zero litre refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_reception_carburant(gen_random_uuid(), now(), 'NaN'::numeric)$$, '22023', NULL, 'litres NaN refuses');
SELECT throws_ok($$SELECT public.appareil_declarer_reception_carburant(gen_random_uuid(), now(), 10, NULL, '-Infinity'::numeric, 'km')$$, '22023', NULL,
  'compteur moins l''infini refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_reception_carburant(gen_random_uuid(), now(), 100, NULL, 120000)$$, '22023', NULL,
  'compteur sans unite refuse');
RESET ROLE;
SELECT ok((SELECT type = 'reception_carburant' AND module = 'fuel'
             AND donnees = '{"litres": 250.5, "numero_bon": "BON-77", "compteur": 120480, "unite_compteur": "km"}'::jsonb
             FROM pg_temp.ev(current_setting('t.fuel'))),
  'carburant : litres, bon et compteur saisis, module carburant');

-- 6. Immobilisation ---------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SELECT throws_ok($$SELECT public.appareil_declarer_immobilisation(gen_random_uuid(), 'debut', now())$$, '22023', NULL, 'debut sans cause refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_immobilisation(gen_random_uuid(), 'debut', now(), 'meteo')$$, '22023', NULL, 'cause inconnue refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_immobilisation(gen_random_uuid(), 'pause', now(), 'panne')$$, '22023', NULL, 'phase inconnue refusee');
SELECT set_config('t.fin0', public.appareil_declarer_immobilisation(gen_random_uuid(), 'fin', now() - interval '80 minutes')::text, true);
SELECT set_config('t.deb', public.appareil_declarer_immobilisation(gen_random_uuid(), 'debut', now() - interval '60 minutes', 'Pneumatique',
  'Crevaison arriere droite')::text, true);
SELECT set_config('t.fin', public.appareil_declarer_immobilisation(gen_random_uuid(), 'fin', now() - interval '25 minutes')::text, true);
RESET ROLE;
SELECT ok((SELECT donnees -> 'incoherences' ? 'aucun_debut_declare' FROM pg_temp.ev(current_setting('t.fin0'))),
  'fin sans debut declare : consignee');
SELECT ok((SELECT type = 'immobilisation_debut' AND module = 'maintenance' AND gravite = 'elevee' AND donnees ->> 'cause' = 'pneumatique'
             AND (donnees ->> 'immobilisation_ouverte_au_serveur')::boolean = false AND NOT (donnees ? 'incoherences')
             FROM pg_temp.ev(current_setting('t.deb'))),
  'debut : cause normalisee, etat serveur informatif');
SELECT ok((SELECT type = 'immobilisation_fin' AND NOT (donnees ? 'incoherences') FROM pg_temp.ev(current_setting('t.fin'))),
  'fin apres un debut : sans ecart');
SELECT is((SELECT count(*)::int FROM public.immobilisations WHERE vehicle_id = '00000000-0000-4000-d221-0000000000b1')
          + (SELECT count(*)::int FROM public.pointages_engins WHERE vehicle_id = '00000000-0000-4000-d221-0000000000b1'), 0,
  'aucune immobilisation ni pointage cree automatiquement');

-- 7. Listes de choix ----------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.listes', public.appareil_listes_terrain()::text, true);
RESET ROLE;
SELECT ok((current_setting('t.listes')::jsonb -> 'vehicule' ->> 'immatriculation') = 'TEST-D221-C1'
          AND (current_setting('t.listes')::jsonb ->> 'serveur_le') IS NOT NULL
          AND jsonb_array_length(current_setting('t.listes')::jsonb -> 'causes_immobilisation') = 6,
  'listes : camion associe, heure du serveur, causes');
SELECT is((SELECT array_agg(v ->> 'reference') FROM jsonb_array_elements(current_setting('t.listes')::jsonb -> 'voyages') v),
  ARRAY['TEST-D221-V1'], 'listes : voyages du seul camion associe');

-- 8. Porte de l'appareil : refus puis correction liee (D-210) -------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d221-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd221-sync-1', 'fonction', 'appareil_declarer_ticket_pesee', 'capture_le', now() - interval '3 minutes',
    'params', jsonb_build_object('client_id', gen_random_uuid(), 'capture_le', now() - interval '3 minutes',
                                 'numero_ticket', 'CBG-0100', 'unite_poids', 'kg', 'poids_net', 39000)),
  jsonb_build_object('client_id', 'd221-sync-2', 'fonction', 'appareil_declarer_ticket_pesee', 'capture_le', now() - interval '2 minutes',
    'params', jsonb_build_object('client_id', gen_random_uuid(), 'capture_le', now() - interval '2 minutes',
                                 'numero_ticket', 'CBG-0101', 'unite_poids', 'kg', 'poids_brut', 14000, 'tare', 52000)),
  jsonb_build_object('client_id', 'd221-sync-4', 'fonction', 'appareil_declarer_ticket_pesee', 'capture_le', now() - interval '2 minutes',
    'params', jsonb_build_object('client_id', gen_random_uuid(), 'capture_le', now() - interval '2 minutes',
                                 'numero_ticket', 'CBG-0102', 'unite_poids', 'kg', 'poids_net', 'NaN'))))::text, true);
SELECT ok((current_setting('t.sync')::jsonb -> 2 ->> 'accuse') = 'refuse' AND (current_setting('t.sync')::jsonb -> 2 ->> 'code') = '22023',
  'synchronisation : poids NaN (texte) refuse par la porte');
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id') IS NOT NULL,
  'synchronisation : ticket accepte, resultat.id cible de la photo');
SELECT ok((current_setting('t.sync')::jsonb -> 1 ->> 'accuse') = 'refuse' AND (current_setting('t.sync')::jsonb -> 1 ->> 'code') = '22023'
          AND NOT (current_setting('t.sync')::jsonb -> 1 ->> 'reessayable')::boolean,
  'synchronisation : poids impossible refuse (non renvoyable), motif rendu');
SELECT set_config('t.corr', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd221-sync-3', 'fonction', 'appareil_declarer_ticket_pesee', 'corrige_client_id', 'd221-sync-2',
    'capture_le', now() - interval '2 minutes',
    'params', jsonb_build_object('client_id', gen_random_uuid(), 'capture_le', now() - interval '2 minutes',
                                 'numero_ticket', 'CBG-0101', 'unite_poids', 'kg', 'poids_brut', 52000, 'tare', 14000))))::text, true);
SELECT ok((current_setting('t.corr')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.corr')::jsonb -> 0 ->> 'corrige_client_id') = 'd221-sync-2',
  'correction : nouvelle saisie liee a l''originale refusee, acceptee');
SELECT set_config('t.photo', public.appareil_enregistrer_piece((current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id')::uuid,
  'ticket.jpg', 'image/jpeg', 2048, repeat('b', 64))::text, true);
RESET ROLE;
SELECT ok((SELECT statut = 'refuse' AND corrige_client_id IS NULL FROM public.sync_mobile_operations
            WHERE emetteur = 'appareil:00000000-0000-4000-d221-0000000000e1' AND client_id = 'd221-sync-2'),
  'originale refusee conservee, jamais reecrite');
SELECT ok((current_setting('t.photo')::jsonb ->> 'chemin') LIKE 'evenement_operationnel/%/%.jpg',
  'photo du ticket enregistree sous l''evenement (D-083)');

-- 9. Comptes : fonctions reservees a l'appareil ------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d221-000000000001');
SET LOCAL ROLE authenticated;
SELECT is(public.synchroniser_saisies_mobile(jsonb_build_array(jsonb_build_object('client_id', 'd221-compte-1',
  'fonction', 'appareil_declarer_releve_compteur', 'params', jsonb_build_object('client_id', gen_random_uuid(), 'capture_le', now(),
  'unite', 'km', 'valeur', 1, 'moment', 'autre')))) -> 0 ->> 'code', 'operation_interdite',
  'porte des comptes : saisie de la tablette refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_releve_compteur(gen_random_uuid(), now(), 'km', 1, 'autre')$$, '42501', NULL,
  'compte : appel direct refuse (aucun droit d''execution)');
SELECT ok((SELECT count(*) >= 4 FROM public.v_evenements_operationnels
            WHERE vehicle_id = '00000000-0000-4000-d221-0000000000b1' AND type IN ('ticket_pesee', 'releve_compteur')),
  'exploitation du site : saisies lisibles dans la vue des evenements a qualifier');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
