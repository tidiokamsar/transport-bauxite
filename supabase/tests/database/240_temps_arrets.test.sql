-- Tests (D-231) : catalogue des codes de temps (lecture, ecriture administrateur
-- journalisee, aucune suppression), arrets declares par la tablette (porte
-- appareil_synchroniser) et par un compte (porte synchroniser_saisies_mobile),
-- arret ouvert unique par camion, lecture du bureau, aucun dossier ouvert,
-- rapport de poste par categorie de temps (arrets prioritaires sur les phases,
-- temps sans source non renseigne, couverture). Migration 20261231120000_temps_arrets.
-- Le rapport porte sur une periode vide en production (2001). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(51);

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

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d231-000000000001', 'admin.d231@exemple.invalid'),
  ('00000000-0000-4000-d231-000000000002', 'bureau.d231@exemple.invalid'),
  ('00000000-0000-4000-d231-000000000003', 'autre-site.d231@exemple.invalid'),
  ('00000000-0000-4000-d231-000000000004', 'sans-droit.d231@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d231-0000000000a1', 'Mine D231', 'mine'),
  ('00000000-0000-4000-d231-0000000000a2', 'Port D231', 'depot'),
  ('00000000-0000-4000-d231-0000000000a3', 'Autre D231', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d231-000000000001', 'admin', 'Admin D231', 'active', NULL),
  ('00000000-0000-4000-d231-000000000002', 'operations_manager', 'Bureau D231', 'active', '00000000-0000-4000-d231-0000000000a1'),
  ('00000000-0000-4000-d231-000000000003', 'operations_manager', 'Autre site D231', 'active', '00000000-0000-4000-d231-0000000000a3'),
  ('00000000-0000-4000-d231-000000000004', 'fleet_manager', 'Sans droit D231', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d231-000000000002', 'trips', 'lecture'),
  ('00000000-0000-4000-d231-000000000003', 'trips', 'lecture'),
  ('00000000-0000-4000-d231-000000000004', 'trips', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d231-0000000000b1', 'TEST-D231-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d231-0000000000a1'),
  ('00000000-0000-4000-d231-0000000000b2', 'TEST-D231-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d231-0000000000a1'),
  ('00000000-0000-4000-d231-0000000000b3', 'TEST-D231-C3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d231-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d231-0000000000d1', 'Chauffeur D231', 'TEST-D231-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d231-0000000000e1', 'TEST-D231-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d231-0001', 'active', '00000000-0000-4000-d231-0000000000a1'),
  ('00000000-0000-4000-d231-0000000000e2', 'TEST-D231-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d231-0002', 'active', '00000000-0000-4000-d231-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d231-0000000000e1', '00000000-0000-4000-d231-0000000000b3', 'tablette', now() - interval '1 day', 'Test D231'),
  ('00000000-0000-4000-d231-0000000000e2', '00000000-0000-4000-d231-0000000000b2', 'tablette', now() - interval '1 day', 'Test D231');
-- Service ouvert sur la premiere tablette seulement.
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d231-0000000000c1', '00000000-0000-4000-d231-0000000000e1', '00000000-0000-4000-d231-0000000000b3',
   '00000000-0000-4000-d231-0000000000d1', now() - interval '3 hours');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-d231-0000000000f3', 'TEST-D231-V3', current_date, '00000000-0000-4000-d231-0000000000b3',
   '00000000-0000-4000-d231-0000000000d1', '00000000-0000-4000-d231-0000000000a1', '00000000-0000-4000-d231-0000000000a2', 'ASSIGNED');

-- 1. Catalogue des codes de temps ------------------------------------------------------------
SELECT ok((SELECT count(*) FROM public.codes_temps WHERE decision = 'D-231') >= 27, 'catalogue initialise (27 codes du benchmark)');
SELECT ok((SELECT classe = 'attente_productive' AND saisie = 'chauffeur' FROM public.codes_temps WHERE code = 'AT-PES'),
  'attente pesee CBG (rang 4) : attente dans le cycle, declarable par le chauffeur');
SELECT is((SELECT count(*)::int FROM public.codes_temps_journal
            WHERE action = 'creation' AND auteur IS NULL AND apres ->> 'imputation' IS NOT NULL), 0,
  'initialisation : aucune imputation imposee (a saisir par l''administrateur)');
SELECT ok((SELECT bool_and(saisie = 'calcule') FROM public.codes_temps WHERE code IN ('PR-CHG', 'PR-TRC', 'PR-DEC', 'PR-RET', 'AT-CHG', 'AT-DEC')),
  'phases du cycle : codes calcules, jamais declares');
SELECT ok(NOT has_table_privilege('anon', 'public.codes_temps', 'SELECT') AND has_table_privilege('authenticated', 'public.codes_temps', 'SELECT')
          AND NOT has_table_privilege('authenticated', 'public.codes_temps', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.codes_temps', 'UPDATE'),
  'catalogue : lecture par les comptes, ecriture par fonction seulement');

SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_code_temps('XX-TST', 'Essai', 'non_productif', NULL, 'bureau', true, NULL, 'Essai')$$,
  '42501', NULL, 'ecriture du catalogue refusee hors administrateur');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000001');
SET LOCAL ROLE authenticated;
SELECT is(public.definir_code_temps('xx-tst', 'Essai D231', 'non_productif', NULL, 'bureau', true, 200, 'Creation pour essai'), 'XX-TST',
  'administrateur : code cree (code mis en majuscules)');
SELECT is(public.definir_code_temps('AT-PES', 'Attente pesee CBG', 'attente_productive', 'cbg', 'chauffeur', true, NULL, 'Imputation decidee'), 'AT-PES',
  'administrateur : imputation de l''attente pesee fixee a CBG');
SELECT ok((SELECT action = 'modification' AND avant ->> 'imputation' IS NULL AND apres ->> 'imputation' = 'cbg' AND motif = 'Imputation decidee'
                  AND auteur = '00000000-0000-4000-d231-000000000001'
             FROM public.codes_temps_journal WHERE code = 'AT-PES' ORDER BY le DESC, action DESC LIMIT 1),
  'journal : modification avec avant, apres, motif et auteur');
SELECT throws_ok($$SELECT public.definir_code_temps('AT-PES', 'Attente pesee CBG', 'attente_productive', 'cbg', 'chauffeur', true, NULL, 'Sans changement')$$,
  '22023', NULL, 'aucune modification : refus');
SELECT throws_ok($$SELECT public.definir_code_temps('XX-CAL', 'Calcule', 'productif', NULL, 'calcule', true, NULL, 'Essai')$$,
  '22023', NULL, 'nouveau code calcule refuse');
SELECT throws_ok($$SELECT public.definir_code_temps('PR-CHG', 'Chargement', 'productif', NULL, 'chauffeur', true, NULL, 'Essai')$$,
  '22023', NULL, 'saisie d''un code calcule inchangeable');
SELECT throws_ok($$SELECT public.definir_code_temps('XX-T2', 'Essai', 'inconnue', NULL, 'bureau', true, NULL, 'Essai')$$,
  '22023', NULL, 'classe inconnue refusee');
SELECT throws_ok($$SELECT public.definir_code_temps('XX-T3', 'Essai', 'non_productif', 'loueur', 'bureau', true, NULL, 'Essai')$$,
  '22023', NULL, 'imputation inconnue refusee');
SELECT throws_ok($$SELECT public.definir_code_temps('XX-T4', 'Essai', 'non_productif', NULL, 'bureau', true, NULL, '')$$,
  '22023', NULL, 'motif obligatoire');
RESET ROLE;
SELECT throws_ok($$DELETE FROM public.codes_temps WHERE code = 'XX-TST'$$, '42501', NULL, 'un code ne se supprime pas');
SELECT throws_ok($$UPDATE public.codes_temps_journal SET motif = 'modifie' WHERE code = 'XX-TST'$$, '42501', NULL, 'journal immuable');

-- 2. Droits et liste blanche ------------------------------------------------------------------
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_declarer_arret(uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE'),
  'arret tablette : ni anon ni authenticated en appel direct (porte appareil_synchroniser)');
SELECT ok(NOT has_function_privilege('anon', 'public.declarer_arret_compte(uuid, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.declarer_arret_compte(uuid, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.arret_enregistrer(text, text, uuid, timestamptz, text, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid, uuid, uuid, uuid, uuid, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.arret_ouvert_camion(uuid)', 'EXECUTE'),
  'arret compte : comptes seulement ; coeur interne ferme');
SELECT ok((SELECT emetteurs = ARRAY['appareil'] FROM public.sync_operations_autorisees WHERE fonction = 'appareil_declarer_arret' AND actif)
          AND (SELECT emetteurs = ARRAY['compte'] FROM public.sync_operations_autorisees WHERE fonction = 'declarer_arret_compte' AND actif),
  'liste blanche : arret tablette pour l''appareil, arret compte pour les comptes');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_declarer_arret', 'declarer_arret_compte', 'arret_enregistrer', 'arret_ouvert_camion',
                              'appareil_codes_arret', 'definir_code_temps', 'rapport_temps_poste')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 7,
  'SECURITY DEFINER avec search_path vide');

-- 3. Tablette -------------------------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d231-0002');
SELECT throws_ok($$SELECT public.appareil_declarer_arret(gen_random_uuid(), now(), 'debut', 'AT-PES')$$, 'P0001',
  'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture', 'refus sans service ouvert');
SELECT pg_temp.tablette('jeton-tablette-d231-0001');
SELECT throws_ok($$SELECT public.appareil_declarer_arret(gen_random_uuid(), now(), 'debut', 'RO-CHF')$$, '22023', NULL,
  'code reserve au bureau refuse a la tablette');
SELECT throws_ok($$SELECT public.appareil_declarer_arret(gen_random_uuid(), now(), 'debut', 'PR-CHG')$$, '22023', NULL,
  'code calcule refuse a la tablette');
SELECT throws_ok($$SELECT public.appareil_declarer_arret(gen_random_uuid(), now(), 'fin')$$, 'P0001', NULL,
  'fin sans arret en cours refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_arret(gen_random_uuid(), now(), 'debut', 'AT-PES', NULL, 7.6, -8.4, 'NaN'::numeric, now())$$,
  '22023', NULL, 'precision NaN refusee');
SELECT ok((public.appareil_codes_arret() -> 'arret_ouvert') = 'null'::jsonb
          AND (SELECT bool_or(x ->> 'code' = 'AT-PES') AND NOT bool_or(x ->> 'code' IN ('RO-CHF', 'PR-CHG'))
                 FROM jsonb_array_elements(public.appareil_codes_arret() -> 'codes') x),
  'codes de la tablette : codes du chauffeur seulement, aucun arret en cours');

SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd231-sync-1', 'fonction', 'appareil_declarer_arret', 'capture_le', now() - interval '30 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d231-000000000c01', 'capture_le', now() - interval '30 minutes',
                                 'phase', 'debut', 'code', 'AT-PES', 'driver_id', '00000000-0000-4000-d231-0000000000d1')),
  jsonb_build_object('client_id', 'd231-sync-2', 'fonction', 'appareil_declarer_arret', 'capture_le', now() - interval '20 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d231-000000000c02', 'capture_le', now() - interval '20 minutes',
                                 'phase', 'debut', 'code', 'NP-CAR')),
  jsonb_build_object('client_id', 'd231-sync-3', 'fonction', 'appareil_declarer_arret', 'capture_le', now() - interval '10 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d231-000000000c03', 'capture_le', now() - interval '10 minutes',
                                 'phase', 'fin'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte', 'synchronisation : debut d''arret accepte');
SELECT set_config('t.e1', current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id', true);
SELECT ok((current_setting('t.sync')::jsonb -> 1 ->> 'accuse') = 'refuse'
          AND (current_setting('t.sync')::jsonb -> 1 ->> 'motif') LIKE '%arret_deja_ouvert%',
  'un seul arret ouvert par camion : second debut refuse');
SELECT ok((current_setting('t.sync')::jsonb -> 2 ->> 'accuse') = 'accepte', 'synchronisation : fin d''arret acceptee');
SELECT set_config('t.e3', current_setting('t.sync')::jsonb -> 2 -> 'resultat' ->> 'id', true);
SELECT ok((SELECT type = 'arret_debut' AND statut = 'a_qualifier' AND source = 'chauffeur' AND module = 'trips'
                  AND vehicle_id = '00000000-0000-4000-d231-0000000000b3' AND driver_id = '00000000-0000-4000-d231-0000000000d1'
                  AND trip_id = '00000000-0000-4000-d231-0000000000f3' AND site_id = '00000000-0000-4000-d231-0000000000a1'
                  AND appareil_id = '00000000-0000-4000-d231-0000000000e1' AND donnees ->> 'code' = 'AT-PES'
                  AND donnees ->> 'classe' = 'attente_productive'
             FROM public.evenements_operationnels WHERE id = current_setting('t.e1')::uuid),
  'debut : evenement a qualifier, camion, chauffeur et voyage engage derives par le serveur');
SELECT ok((SELECT type = 'arret_fin' AND statut = 'non_requise' AND donnees ->> 'arret_id' = current_setting('t.e1')
                  AND (donnees ->> 'duree_s')::int = 1200
             FROM public.evenements_operationnels WHERE id = current_setting('t.e3')::uuid),
  'fin : rattachee a l''arret ouvert du camion, duree 20 min');
SELECT is(public.appareil_declarer_arret('00000000-0000-4000-d231-000000000c01', now() - interval '30 minutes', 'debut', 'AT-PES')::text,
  current_setting('t.e1'), 'idempotence : meme client_id, meme evenement');
SELECT throws_ok($$SELECT public.appareil_declarer_arret('00000000-0000-4000-d231-000000000c01', now(), 'fin')$$, '23505', NULL,
  'client_id deja employe pour un autre type : conflit');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle
            WHERE evenement_id IN (current_setting('t.e1')::uuid, current_setting('t.e3')::uuid)), 0,
  'aucun dossier au centre de controle : file propre des arrets');

-- 4. Compte ---------------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT etat = 'ferme' AND duree_s = 1200 AND code = 'AT-PES' AND imputation = 'cbg' AND statut = 'a_qualifier'
             FROM public.v_arrets_terrain WHERE id = current_setting('t.e1')::uuid),
  'bureau : arret ferme visible, duree, imputation du catalogue, a qualifier');
SELECT set_config('t.sync2', public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 'd231-cpt-1', 'fonction', 'declarer_arret_compte', 'capture_le', now() - interval '5 minutes',
    'args', jsonb_build_object('p_client_id', '00000000-0000-4000-d231-000000000c11', 'p_vehicle_id', '00000000-0000-4000-d231-0000000000b3',
      'p_capture_le', now() - interval '5 minutes', 'p_phase', 'debut', 'p_code', 'RO-CHF')),
  jsonb_build_object('client_id', 'd231-cpt-2', 'fonction', 'appareil_declarer_arret', 'capture_le', now() - interval '5 minutes',
    'args', jsonb_build_object('p_client_id', gen_random_uuid(), 'p_capture_le', now() - interval '5 minutes', 'p_phase', 'debut', 'p_code', 'AT-PES'))))::text, true);
SELECT ok((current_setting('t.sync2')::jsonb -> 0 ->> 'accuse') = 'accepte', 'compte : debut d''arret (code du bureau) accepte');
SELECT is(current_setting('t.sync2')::jsonb -> 1 ->> 'code', 'operation_interdite', 'compte : fonction de la tablette refusee par la porte des comptes');
SELECT ok((SELECT etat = 'ouvert' AND code = 'RO-CHF' AND emetteur_type = 'compte' AND fin_le IS NULL
             FROM public.v_arrets_terrain WHERE id = (current_setting('t.sync2')::jsonb -> 0 -> 'resultat' ->> 'id')::uuid),
  'bureau : arret ouvert visible');
SELECT throws_ok($$SELECT public.declarer_arret_compte(gen_random_uuid(), '00000000-0000-4000-d231-0000000000b3', now(), 'debut', 'NP-CAR')$$,
  '22023', NULL, 'compte : un seul arret ouvert par camion');
RESET ROLE;
SELECT pg_temp.tablette('jeton-tablette-d231-0001');
SELECT is(public.appareil_codes_arret() -> 'arret_ouvert' ->> 'code', 'RO-CHF', 'tablette : arret en cours du camion affiche');

-- 5. Rapport de poste par categorie de temps ------------------------------------------------------
-- Poste de 12 h le 12 mars 2001 (06:00 a 18:00 UTC), camions C1 (rotation et arrets) et C2 (rien).
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d231-0000000000e9', 'test_jour_d231', 'Jour D231', '06:00', '18:00', 231);
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-d231-0000000000c9', '2001-03-12', '00000000-0000-4000-d231-0000000000e9', '00000000-0000-4000-d231-0000000000a1', 'ouvert');
INSERT INTO public.postes_equipe (poste_id, vehicle_id) VALUES
  ('00000000-0000-4000-d231-0000000000c9', '00000000-0000-4000-d231-0000000000b1'),
  ('00000000-0000-4000-d231-0000000000c9', '00000000-0000-4000-d231-0000000000b2');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-d231-0000000000f1', 'TEST-D231-V1', '2001-03-12', '00000000-0000-4000-d231-0000000000b1',
   '00000000-0000-4000-d231-0000000000a1', '00000000-0000-4000-d231-0000000000a2', 'DELIVERED');
INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine) VALUES
  ('00000000-0000-4000-d231-0000000000f1', 'PLANNED', 'ASSIGNED', '2001-03-12 06:00+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'ASSIGNED', 'AT_LOADING', '2001-03-12 07:00+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'AT_LOADING', 'LOADING', '2001-03-12 07:30+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'LOADING', 'LOADED', '2001-03-12 08:00+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'LOADED', 'AT_DESTINATION', '2001-03-12 09:00+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'AT_DESTINATION', 'UNLOADING', '2001-03-12 09:30+00', 'declare'),
  ('00000000-0000-4000-d231-0000000000f1', 'UNLOADING', 'DELIVERED', '2001-03-12 10:00+00', 'declare');
-- Arrets de C1 : attente pesee 09:00-09:20 (a qualifier, recouvre l'attente a destination),
-- priere 12:00-12:30 (qualifiee), ravitaillement ouvert depuis 16:00 (sans fin).
INSERT INTO public.evenements_operationnels (id, type, source, gravite, module, vehicle_id, site_id, capture_le, emetteur, client_id, statut, donnees) VALUES
  ('00000000-0000-4000-d231-000000000a01', 'arret_debut', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d231-0000000000b1',
   '00000000-0000-4000-d231-0000000000a1', '2001-03-12 09:00+00', 'test:d231', 'd231-r1', 'a_qualifier', '{"code": "AT-PES"}'),
  ('00000000-0000-4000-d231-000000000a02', 'arret_debut', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d231-0000000000b1',
   '00000000-0000-4000-d231-0000000000a1', '2001-03-12 12:00+00', 'test:d231', 'd231-r2', 'qualifie', '{"code": "RO-PRI"}'),
  ('00000000-0000-4000-d231-000000000a03', 'arret_debut', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d231-0000000000b1',
   '00000000-0000-4000-d231-0000000000a1', '2001-03-12 16:00+00', 'test:d231', 'd231-r3', 'a_qualifier', '{"code": "NP-CAR"}');
INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, site_id, capture_le, emetteur, client_id, statut, donnees) VALUES
  ('arret_fin', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d231-0000000000b1', '00000000-0000-4000-d231-0000000000a1',
   '2001-03-12 09:20+00', 'test:d231', 'd231-r1f', 'non_requise', '{"arret_id": "00000000-0000-4000-d231-000000000a01"}'),
  ('arret_fin', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d231-0000000000b1', '00000000-0000-4000-d231-0000000000a1',
   '2001-03-12 12:30+00', 'test:d231', 'd231-r2f', 'non_requise', '{"arret_id": "00000000-0000-4000-d231-000000000a02"}');

SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE rp ON COMMIT DROP AS SELECT * FROM public.rapport_temps_poste('00000000-0000-4000-d231-0000000000c9');
SELECT ok((SELECT heures = 1.00 AND classe = 'productif' AND nature = 'etapes_enregistrees' AND source LIKE 'trip_events%'
             FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'PR-RET'),
  'route a vide : affectation -> AT_LOADING, 1 h, etapes enregistrees');
SELECT ok((SELECT heures = 0.50 FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'AT-CHG')
          AND (SELECT heures = 0.50 FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'PR-CHG')
          AND (SELECT heures = 1.00 FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'PR-TRC')
          AND (SELECT heures = 0.50 FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'PR-DEC'),
  'attente au chargement AT_LOADING -> LOADING, chargement, transport, dechargement');
SELECT ok((SELECT heures = 0.33 AND classe = 'attente_productive' AND imputation = 'cbg' AND nature = 'arret_declare'
             FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'AT-PES')
          AND (SELECT heures = 0.17 FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'AT-DEC'),
  'arret declare prioritaire : attente pesee CBG 20 min imputee CBG, reste de l''attente a destination 10 min');
SELECT ok((SELECT heures = 0.50 AND classe = 'retard_operationnel' AND imputation = 'a_definir' AND nature = 'arret_declare_qualifie'
             FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code = 'RO-PRI'),
  'priere qualifiee : retard operationnel, imputation a definir');
SELECT ok((SELECT heures = 7.50 AND classe = 'non_renseigne' AND imputation IS NULL FROM rp WHERE immatriculation = 'TEST-D231-C1' AND code IS NULL)
          AND (SELECT count(*) = 0 FROM rp WHERE code = 'NP-CAR'),
  'temps sans source non renseigne (7,5 h) ; arret ouvert sans duree, jamais estime');
SELECT ok((SELECT bool_and(heures_poste = 12.00 AND couverture_pct = 37.5 AND arrets_ouverts = 1 AND arrets_a_qualifier = 2
                           AND fiabilite LIKE 'partielle%') AND sum(heures) = 12.00
             FROM rp WHERE immatriculation = 'TEST-D231-C1'),
  'couverture 37,5 %, un arret ouvert, deux a qualifier, total egal a la duree du poste');
SELECT ok((SELECT count(*) = 1 AND bool_and(code IS NULL AND heures = 12.00 AND couverture_pct = 0) FROM rp WHERE immatriculation = 'TEST-D231-C2'),
  'camion de l''equipe sans activite : 12 h non renseignees');
SELECT ok((SELECT bool_and(periode LIKE '2001-03-12 06:00%' AND calcule_le IS NOT NULL AND poste_fin = compte_jusqu_a) FROM rp),
  'periode, heure de calcul ; poste passe compte en entier');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT * FROM public.rapport_temps_poste('00000000-0000-4000-d231-0000000000c9')$$, 'P0002', NULL,
  'poste d''un autre site : introuvable');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d231-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT * FROM public.rapport_temps_poste('00000000-0000-4000-d231-0000000000c9')$$, '42501', NULL,
  'sans droit de lecture des voyages : refus');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
