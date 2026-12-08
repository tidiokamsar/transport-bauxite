-- Tests (D-234) : charge cible par engin et charge par rotation (retenu seul,
-- provisoire separe, aucune valeur par defaut), messages courts du chauffeur
-- (catalogue administrateur, porte appareil_synchroniser, idempotence, voyage
-- derive), position du pneu dans la declaration pneumatique (plan d'essieux),
-- listes de la tablette (migration 20261231130000_charge_messages). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(52);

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
  ('00000000-0000-4000-d234-000000000001', 'admin.d234@exemple.invalid'),
  ('00000000-0000-4000-d234-000000000002', 'flotte.d234@exemple.invalid'),
  ('00000000-0000-4000-d234-000000000003', 'chauffeur.d234@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d234-0000000000a1', 'Mine D234', 'mine'),
  ('00000000-0000-4000-d234-0000000000a2', 'Port D234', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d234-000000000001', 'admin', 'Admin D234', 'active', NULL),
  ('00000000-0000-4000-d234-000000000002', 'fleet_manager', 'Flotte D234', 'active', NULL),
  ('00000000-0000-4000-d234-000000000003', 'driver', 'Chauffeur D234', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d234-0000000000b1', 'TEST-D234-C1', 'Modele D234', 40, 'tipper', 'active', '00000000-0000-4000-d234-0000000000a1'),
  ('00000000-0000-4000-d234-0000000000b2', 'TEST-D234-C2', 'Sans plan D234', 40, 'tipper', 'active', '00000000-0000-4000-d234-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d234-0000000000d1', 'Chauffeur D234', 'TEST-D234-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d234-0000000000e1', 'TEST-D234-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d234-0001', 'active', '00000000-0000-4000-d234-0000000000a1'),
  ('00000000-0000-4000-d234-0000000000e2', 'TEST-D234-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d234-0002', 'active', '00000000-0000-4000-d234-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d234-0000000000e1', '00000000-0000-4000-d234-0000000000b1', 'tablette', now() - interval '1 day', 'Test D234'),
  ('00000000-0000-4000-d234-0000000000e2', '00000000-0000-4000-d234-0000000000b2', 'tablette', now() - interval '1 day', 'Test D234');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d234-0000000000c1', '00000000-0000-4000-d234-0000000000e1', '00000000-0000-4000-d234-0000000000b1',
   '00000000-0000-4000-d234-0000000000d1', now() - interval '3 hours');
-- Plan d'essieux du modele de C1 ; C2 n'en a pas.
INSERT INTO public.pneus_configurations (id, code, libelle, modele_engin) VALUES
  ('00000000-0000-4000-d234-0000000000f9', 'CFG-D234', 'Plan D234', 'Modele D234');
INSERT INTO public.pneus_configuration_positions (configuration_id, code, libelle, essieu, cote, rang, secours, ordre) VALUES
  ('00000000-0000-4000-d234-0000000000f9', 'E1-G', 'Essieu 1 gauche', 1, 'gauche', 'simple', false, 1),
  ('00000000-0000-4000-d234-0000000000f9', 'E2-GE', 'Essieu 2 gauche exterieur', 2, 'gauche', 'exterieure', false, 2),
  ('00000000-0000-4000-d234-0000000000f9', 'SECOURS', 'Roue de secours', NULL, NULL, NULL, true, 9);
-- Rotations de 2001 : V1 retenue 38 t (ligne facturable), V2 provisoire 41 t (accepte, sans ligne),
-- V3 sans poids, V4 retenue mais avant la date d'application de la cible ; V9 engage de C1 (tablette).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat, accepted_tonnage) VALUES
  ('00000000-0000-4000-d234-000000000101', 'T234-V1', '2001-06-10', '00000000-0000-4000-d234-0000000000b1', NULL,
   '00000000-0000-4000-d234-0000000000a1', '00000000-0000-4000-d234-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-d234-000000000102', 'T234-V2', '2001-06-11', '00000000-0000-4000-d234-0000000000b1', NULL,
   '00000000-0000-4000-d234-0000000000a1', '00000000-0000-4000-d234-0000000000a2', 'DELIVERED', 41),
  ('00000000-0000-4000-d234-000000000103', 'T234-V3', '2001-06-12', '00000000-0000-4000-d234-0000000000b1', NULL,
   '00000000-0000-4000-d234-0000000000a1', '00000000-0000-4000-d234-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-d234-000000000104', 'T234-V4', '2001-05-01', '00000000-0000-4000-d234-0000000000b1', NULL,
   '00000000-0000-4000-d234-0000000000a1', '00000000-0000-4000-d234-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-d234-000000000109', 'T234-V9', current_date, '00000000-0000-4000-d234-0000000000b1',
   '00000000-0000-4000-d234-0000000000d1', '00000000-0000-4000-d234-0000000000a1', '00000000-0000-4000-d234-0000000000a2', 'ASSIGNED', NULL);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-d234-0000000000c9', 'TEST-D234', 'Transport D234', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut) VALUES
  ('00000000-0000-4000-d234-0000000000c8', '00000000-0000-4000-d234-0000000000c9', '2001-05-01', '2001-06-30', 'recu', 2, 'ouverte');
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-d234-0000000000c8', '00000000-0000-4000-d234-000000000101', 'T234-V1', '2001-06-10', '00000000-0000-4000-d234-0000000000b1', 38),
  ('00000000-0000-4000-d234-0000000000c8', '00000000-0000-4000-d234-000000000104', 'T234-V4', '2001-05-01', '00000000-0000-4000-d234-0000000000b1', 39);

-- 1. Socle et droits ---------------------------------------------------------------------------
SELECT is((SELECT array_agg(fonction || ':' || array_to_string(emetteurs, ',') ORDER BY fonction) FROM public.sync_operations_autorisees
            WHERE decision = 'D-234' AND actif),
  ARRAY['appareil_declarer_probleme_pneu:appareil', 'appareil_envoyer_message_court:appareil'],
  'liste blanche : message court et probleme pneumatique pour l''appareil seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_envoyer_message_court(uuid, timestamptz, text, uuid, uuid)', 'EXECUTE'),
  'message court : ni anon ni authenticated en appel direct');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND has_function_privilege('service_role', 'public.appareil_declarer_probleme_pneu(uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE'),
  'probleme pneumatique : ni anon ni authenticated en appel direct');
SELECT ok(NOT has_function_privilege('authenticated', 'public.terrain_positions_pneus(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.terrain_positions_pneus(uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.definir_charge_cible(uuid, numeric, text, date)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.definir_message_court(text, text, integer, boolean, text)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.definir_charge_cible(uuid, numeric, text, date)', 'EXECUTE'),
  'fonctions internes fermees ; parametrage par les comptes seulement');
SELECT ok(NOT has_table_privilege('authenticated', 'public.charges_cibles_engins', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.charges_cibles_engins', 'UPDATE')
          AND NOT has_table_privilege('authenticated', 'public.messages_courts_chauffeur', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.messages_courts_chauffeur', 'UPDATE')
          AND NOT has_table_privilege('anon', 'public.v_charge_rotations', 'SELECT')
          AND has_table_privilege('authenticated', 'public.v_charge_rotations', 'SELECT'),
  'aucune ecriture directe ; vue de charge fermee a anon');
SELECT ok((SELECT bool_and(relrowsecurity) FROM pg_class
            WHERE oid IN ('public.charges_cibles_engins'::regclass, 'public.messages_courts_chauffeur'::regclass, 'public.messages_courts_journal'::regclass)),
  'RLS active sur les trois tables');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('definir_charge_cible', 'annuler_charge_cible', 'definir_message_court', 'appareil_envoyer_message_court',
                              'appareil_declarer_probleme_pneu', 'terrain_positions_pneus', 'appareil_listes_terrain')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 7,
  'SECURITY DEFINER avec search_path vide');

-- 2. Charge cible : aucune valeur par defaut ----------------------------------------------------
SELECT ok((SELECT charge_cible_tonnes IS NULL AND ecart_tonnes IS NULL AND taux_pct IS NULL
                  AND motif_sans_donnees = 'Charge cible non saisie pour cet engin a cette date'
             FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000101'),
  'sans charge cible saisie : ecart et taux absents, motif explicite');
SELECT is((SELECT tonnes_retenues FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000101'), 38.00::numeric,
  'tonnage retenu lu dans v_tonnage_voyages');

SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_charge_cible('00000000-0000-4000-d234-0000000000b1', 40, 'Fiche constructeur')$$, '42501', NULL,
  'chauffeur sans droit d''ecriture engins : refus');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_charge_cible('00000000-0000-4000-d234-0000000000b1', 0, 'Fiche constructeur')$$, '22023', NULL,
  'charge nulle refusee');
SELECT throws_ok($$SELECT public.definir_charge_cible('00000000-0000-4000-d234-0000000000b1', 40, 'abc')$$, '22023', NULL,
  'motif trop court refuse');
SELECT throws_ok($$SELECT public.definir_charge_cible('00000000-0000-4000-d234-0000000000ff', 40, 'Fiche constructeur')$$, 'P0002', NULL,
  'engin inconnu refuse');
SELECT lives_ok($$SELECT set_config('t.cc1', public.definir_charge_cible('00000000-0000-4000-d234-0000000000b1', 40, 'Fiche constructeur', '2001-06-01')::text, true)$$,
  'gestionnaire de flotte : charge cible definie');
SELECT is((SELECT count(*)::int FROM public.charges_cibles_engins WHERE vehicle_id = '00000000-0000-4000-d234-0000000000b1'), 1,
  'charge cible lisible par la flotte');
RESET ROLE;
SELECT ok((SELECT charge_tonnes = 40 AND applicable_depuis = '2001-06-01' AND definie_par = '00000000-0000-4000-d234-000000000002'
             FROM public.charges_cibles_engins WHERE id = current_setting('t.cc1')::uuid),
  'version journalisee : valeur, date d''application, auteur');

SELECT ok((SELECT charge_cible_tonnes = 40 AND ecart_tonnes = -2 AND taux_pct = 95.0 AND motif_sans_donnees IS NULL
                  AND ecart_provisoire_tonnes IS NULL
             FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000101'),
  'rotation retenue : ecart -2 t, taux 95 %');
SELECT ok((SELECT tonnes_retenues IS NULL AND tonnes_provisoires = 41 AND ecart_tonnes IS NULL AND taux_pct IS NULL
                  AND ecart_provisoire_tonnes = 1 AND taux_provisoire_pct = 102.5
                  AND motif_sans_donnees LIKE 'Tonnage provisoire seulement%'
             FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000102'),
  'rotation provisoire : jamais dans l''ecart retenu, ecart provisoire separe');
SELECT ok((SELECT ecart_tonnes IS NULL AND ecart_provisoire_tonnes IS NULL AND motif_sans_donnees LIKE 'Aucun poids%'
             FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000103'),
  'rotation sans poids : sans donnees');
SELECT ok((SELECT charge_cible_tonnes IS NULL AND ecart_tonnes IS NULL
             FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000104'),
  'rotation anterieure a la date d''application : aucune cible appliquee');
SELECT is((SELECT count(*)::int FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000109'), 0,
  'rotation non livree absente de la vue');

SELECT throws_ok($$UPDATE public.charges_cibles_engins SET charge_tonnes = 50 WHERE id = current_setting('t.cc1')::uuid$$, '42501', NULL,
  'charge cible immuable');
SELECT throws_ok($$DELETE FROM public.charges_cibles_engins WHERE id = current_setting('t.cc1')::uuid$$, '42501', NULL,
  'charge cible jamais supprimee');

SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000002');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.definir_charge_cible('00000000-0000-4000-d234-0000000000b1', 42, 'Nouvelle benne', '2001-06-11')$$,
  'nouvelle version datee');
RESET ROLE;
SELECT ok((SELECT (SELECT charge_cible_tonnes FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000101') = 40
              AND (SELECT charge_cible_tonnes FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000102') = 42),
  'version en vigueur a la date de chaque voyage');
SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.annuler_charge_cible(current_setting('t.cc1')::uuid, 'x')$$, '22023', NULL, 'annulation sans motif refusee');
SELECT lives_ok($$SELECT public.annuler_charge_cible(current_setting('t.cc1')::uuid, 'Saisie erronee')$$, 'annulation motivee');
SELECT throws_ok($$SELECT public.annuler_charge_cible(current_setting('t.cc1')::uuid, 'Saisie erronee')$$, '22023', NULL, 'deja annulee');
RESET ROLE;
SELECT ok((SELECT charge_cible_tonnes IS NULL FROM public.v_charge_rotations WHERE trip_id = '00000000-0000-4000-d234-000000000101'),
  'apres annulation : plus de cible pour la rotation du 10 juin');

-- 3. Messages courts : catalogue -----------------------------------------------------------------
SELECT ok((SELECT count(*) >= 3 FROM public.messages_courts_chauffeur WHERE code IN ('j_arrive', 'attente_chargement', 'file_pesee') AND actif),
  'referentiel de travail charge');
SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_message_court('panne_radio', 'Radio en panne', 70, true, 'Demande exploitation')$$, '42501', NULL,
  'catalogue reserve a l''administrateur');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d234-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_message_court('Mauvais Code', 'Libelle', 70, true, 'Demande exploitation')$$, '22023', NULL,
  'code invalide refuse');
SELECT is(public.definir_message_court('radio_hs', 'Radio en panne', 70, true, 'Demande exploitation'), 'radio_hs', 'administrateur : message cree');
SELECT is(public.definir_message_court('retard_route', 'Retard sur la route', 60, false, 'Doublon avec la demande d''aide'), 'retard_route',
  'administrateur : message desactive');
RESET ROLE;
SELECT is((SELECT array_agg(action ORDER BY id) FROM public.messages_courts_journal WHERE code IN ('radio_hs', 'retard_route')),
  ARRAY['creation', 'modification'], 'creation et modification journalisees');
SELECT throws_ok($$DELETE FROM public.messages_courts_chauffeur WHERE code = 'radio_hs'$$, '42501', NULL, 'un message court ne se supprime pas');

-- 4. Messages courts : tablette ------------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d234-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd234-msg-1', 'fonction', 'appareil_envoyer_message_court', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d234-000000000c01', 'capture_le', now() - interval '1 minute',
                                 'code', 'file_pesee', 'trip_id', '00000000-0000-4000-d234-000000000101'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte', 'synchronisation : message court accepte');
SELECT set_config('t.m1', current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id', true);
SELECT ok((SELECT type = 'message_chauffeur' AND statut = 'non_requise' AND gravite = 'information'
                  AND vehicle_id = '00000000-0000-4000-d234-0000000000b1' AND driver_id = '00000000-0000-4000-d234-0000000000d1'
                  AND trip_id = '00000000-0000-4000-d234-000000000109' AND site_id = '00000000-0000-4000-d234-0000000000a1'
                  AND donnees ->> 'code' = 'file_pesee' AND donnees ->> 'libelle' = 'File à la pesée'
                  AND donnees -> 'incoherences' ? 'voyage_different_du_voyage_engage'
             FROM public.evenements_operationnels WHERE id = current_setting('t.m1')::uuid),
  'evenement d''information : camion, chauffeur, voyage engage derives ; voyage envoye conserve comme incoherence');
SELECT is((SELECT count(*)::int FROM public.dossiers_controle WHERE evenement_id = current_setting('t.m1')::uuid), 0,
  'aucun dossier au centre de controle');
SET LOCAL ROLE anon;
SELECT is(public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd234-msg-1', 'fonction', 'appareil_envoyer_message_court', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d234-000000000c01', 'capture_le', now(), 'code', 'file_pesee')))) -> 0 ->> 'accuse',
  'deja_recu', 'porte : message deja recu, jamais rejoue');
RESET ROLE;
SELECT is(public.appareil_envoyer_message_court('00000000-0000-4000-d234-000000000c01', now(), 'j_arrive')::text, current_setting('t.m1'),
  'idempotence : meme client_id, meme evenement');
SELECT throws_ok($$SELECT public.appareil_envoyer_message_court(gen_random_uuid(), now(), 'inconnu')$$, '22023', NULL, 'code inconnu refuse');
SELECT throws_ok($$SELECT public.appareil_envoyer_message_court(gen_random_uuid(), now(), 'retard_route')$$, '22023', NULL, 'code desactive refuse');
SELECT throws_ok($$SELECT public.appareil_envoyer_message_court(gen_random_uuid(), now() + interval '1 hour', 'j_arrive')$$, '22023', NULL,
  'heure future refusee');

-- 5. Listes de la tablette ------------------------------------------------------------------------
SET LOCAL ROLE anon;
SELECT set_config('t.listes', public.appareil_listes_terrain()::text, true);
RESET ROLE;
SELECT ok(current_setting('t.listes')::jsonb ?& ARRAY['vehicule', 'causes_immobilisation', 'voyages', 'points_controle_depart', 'controle_depart_exige',
                                                       'unites_compteur', 'moments_releve', 'unites_poids', 'serveur_le',
                                                       'defauts_ouverts', 'derniere_releve', 'niveaux_carburant'],
  'listes : champs existants conserves');
SELECT ok((SELECT bool_or(x ->> 'code' = 'radio_hs') AND NOT bool_or(x ->> 'code' = 'retard_route')
             FROM jsonb_array_elements(current_setting('t.listes')::jsonb -> 'messages_courts') x),
  'listes : messages courts actifs seulement');
SELECT is((SELECT array_agg(x ->> 'code' ORDER BY o) FROM jsonb_array_elements(current_setting('t.listes')::jsonb -> 'positions_pneus' -> 'positions') WITH ORDINALITY AS t(x, o)),
  ARRAY['E1-G', 'E2-GE', 'SECOURS'], 'listes : positions du plan d''essieux du camion, secours en dernier');

-- 6. Probleme pneumatique avec position ------------------------------------------------------------
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd234-pneu-1', 'fonction', 'appareil_declarer_probleme_pneu', 'capture_le', now(),
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d234-000000000c02', 'capture_le', now() - interval '1 minute',
                                 'position', ' e2-ge ', 'description', 'Coupure flanc'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte', 'synchronisation : probleme pneumatique accepte');
SELECT ok((SELECT type = 'probleme_pneumatique' AND statut = 'a_qualifier' AND description = 'Coupure flanc'
                  AND donnees -> 'position_pneu' ->> 'code' = 'E2-GE' AND (donnees -> 'position_pneu' ->> 'essieu')::int = 2
                  AND donnees -> 'position_pneu' ->> 'cote' = 'gauche' AND donnees -> 'position_pneu' ->> 'rang' = 'exterieure'
                  AND (donnees -> 'position_pneu' ->> 'verifiee')::boolean
             FROM public.evenements_operationnels WHERE id = (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id')::uuid),
  'position verifiee et stockee dans les donnees (essieu, cote, rang)');
SELECT throws_ok($$SELECT public.appareil_declarer_probleme_pneu(gen_random_uuid(), now(), 'E9-X')$$, '22023', NULL,
  'position absente du plan d''essieux refusee');
SELECT set_config('t.p3', public.appareil_declarer_probleme_pneu('00000000-0000-4000-d234-000000000c03', now())::text, true);
SELECT ok((SELECT NOT (donnees ? 'position_pneu') FROM public.evenements_operationnels WHERE id = current_setting('t.p3')::uuid),
  'position facultative');
SELECT pg_temp.tablette('jeton-tablette-d234-0002');
SELECT set_config('t.p4', public.appareil_declarer_probleme_pneu('00000000-0000-4000-d234-000000000c04', now(), 'ar gauche')::text, true);
SELECT ok((SELECT donnees -> 'position_pneu' = '{"code": "AR GAUCHE", "verifiee": false}'::jsonb FROM public.evenements_operationnels
            WHERE id = current_setting('t.p4')::uuid),
  'camion sans plan d''essieux : position conservee, marquee non verifiee');

SELECT * FROM finish();
ROLLBACK;
