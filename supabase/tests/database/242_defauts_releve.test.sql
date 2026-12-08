-- Tests (D-232) : defauts ouverts nes du controle avant depart, levee motivee,
-- rattachement manuel, fiche de releve camion declaree par la tablette
-- (migration 20261231100000_defauts_releve). Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(46);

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
  ('00000000-0000-4000-d232-000000000001', 'exploitation.d232@exemple.invalid'),
  ('00000000-0000-4000-d232-000000000002', 'mecanicien.d232@exemple.invalid'),
  ('00000000-0000-4000-d232-000000000003', 'comptable.d232@exemple.invalid'),
  ('00000000-0000-4000-d232-000000000004', 'mecanicien.port.d232@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d232-0000000000a1', 'Mine D232', 'mine'),
  ('00000000-0000-4000-d232-0000000000a2', 'Port D232', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d232-000000000001', 'operations_manager', 'Exploitation D232', 'active', NULL),
  ('00000000-0000-4000-d232-000000000002', 'maintenance_chief', 'Mecanicien D232', 'active', NULL),
  ('00000000-0000-4000-d232-000000000003', 'accountant', 'Comptable D232', 'active', NULL),
  ('00000000-0000-4000-d232-000000000004', 'maintenance_chief', 'Mecanicien port D232', 'active', '00000000-0000-4000-d232-0000000000a2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d232-0000000000b1', 'TEST-D232-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d232-0000000000a1'),
  ('00000000-0000-4000-d232-0000000000b2', 'TEST-D232-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d232-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date) VALUES
  ('00000000-0000-4000-d232-0000000000d1', 'Chauffeur sortant D232', 'TEST-D232-P1', 'C', '2030-01-01', '2020-01-01');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d232-0000000000e1', 'TEST-D232-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d232-0001', 'active', '00000000-0000-4000-d232-0000000000a1'),
  ('00000000-0000-4000-d232-0000000000e2', 'TEST-D232-TAB2', 'telematic_unit', 'tablette', 'jeton-tablette-d232-0002', 'active', '00000000-0000-4000-d232-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d232-0000000000e1', '00000000-0000-4000-d232-0000000000b1', 'tablette', now() - interval '1 day', 'Test D232'),
  ('00000000-0000-4000-d232-0000000000e2', '00000000-0000-4000-d232-0000000000b2', 'tablette', now() - interval '1 day', 'Test D232');
INSERT INTO public.services_appareil (id, appareil_id, vehicle_id, driver_id, ouvert_le) VALUES
  ('00000000-0000-4000-d232-0000000000c1', '00000000-0000-4000-d232-0000000000e1', '00000000-0000-4000-d232-0000000000b1',
   '00000000-0000-4000-d232-0000000000d1', now() - interval '8 hours');
INSERT INTO public.points_controle_depart (id, libelle, categorie, bloquant, ordre, actif) VALUES
  ('00000000-0000-4000-d232-0000000000f1', 'Freins D232', 'freinage', true, 1, true),
  ('00000000-0000-4000-d232-0000000000f2', 'Feux D232', 'eclairage', false, 2, true);
INSERT INTO public.immobilisations (id, vehicle_id, debut, cause, imputation, description) VALUES
  ('00000000-0000-4000-d232-000000000101', '00000000-0000-4000-d232-0000000000b1', now() - interval '1 hour', 'panne', 'a_determiner', 'Freins D232'),
  ('00000000-0000-4000-d232-000000000102', '00000000-0000-4000-d232-0000000000b2', now() - interval '1 hour', 'panne', 'a_determiner', 'Autre camion');

-- 1. Socle et droits -------------------------------------------------------------------------------
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'appareil_declarer_releve' AND actif AND decision = 'D-232'),
  ARRAY['appareil'], 'liste blanche : releve par l''appareil seulement');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_declarer_releve(uuid, timestamptz, numeric, text, text, uuid[], text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.appareil_declarer_releve(uuid, timestamptz, numeric, text, text, uuid[], text)', 'EXECUTE'),
  'releve : ni anon ni authenticated en appel direct');
SELECT ok(has_function_privilege('anon', 'public.appareil_derniere_releve()', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.lever_defaut_vehicule(uuid, text, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.terrain_defauts_ouverts(uuid)', 'EXECUTE'),
  'lecture par jeton ouverte, levee fermee a anon, lecture interne fermee aux comptes');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('appareil_declarer_releve', 'appareil_derniere_releve', 'lever_defaut_vehicule', 'rattacher_defaut_vehicule',
                              'defauts_depuis_controle', 'appareil_points_controle_depart', 'appareil_listes_terrain')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 7, 'SECURITY DEFINER avec search_path vide');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.defauts_vehicule'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.releves_camion'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.defauts_vehicule_journal'::regclass)
          AND NOT has_table_privilege('authenticated', 'public.defauts_vehicule', 'INSERT,UPDATE,DELETE')
          AND NOT has_table_privilege('authenticated', 'public.releves_camion', 'INSERT,UPDATE,DELETE'),
  'RLS active, aucune ecriture directe');

-- 2. Controle non conforme : ouverture d'un defaut ---------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.c1', public.enregistrer_controle_depart('00000000-0000-4000-d232-0000000000b1',
  '[{"point":"00000000-0000-4000-d232-0000000000f1","resultat":"non_conforme","observation":"Pedale molle"},
    {"point":"00000000-0000-4000-d232-0000000000f2","resultat":"conforme"}]'::jsonb, p_date => now() - interval '6 hours')::text, true);
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1'), 1,
  'un point non conforme ouvre un defaut, un conforme rien');
SELECT ok((SELECT statut = 'ouvert' AND bloquant AND libelle = 'Freins D232' AND observation = 'Pedale molle' AND source = 'bureau'
             AND controle_id = current_setting('t.c1')::uuid AND site_id = '00000000-0000-4000-d232-0000000000a1' AND nb_constats = 1
             FROM public.defauts_vehicule WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1'),
  'defaut : point, observation, source, controle d''origine et site');
SELECT set_config('t.d1', (SELECT id::text FROM public.defauts_vehicule WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1'), true);
SELECT is((SELECT action FROM public.defauts_vehicule_journal WHERE defaut_id = current_setting('t.d1')::uuid), 'ouverture', 'journal : ouverture');

-- 3. Visible aux controles suivants (tablette) -----------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d232-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.points', public.appareil_points_controle_depart()::text, true);
SELECT set_config('t.listes', public.appareil_listes_terrain()::text, true);
RESET ROLE;
SELECT is(current_setting('t.points')::jsonb -> 'defauts_ouverts' -> 0 ->> 'id', current_setting('t.d1'),
  'points du controle : defaut ouvert rappele a la tablette');
SELECT ok((current_setting('t.listes')::jsonb ?& ARRAY['serveur_le', 'vehicule', 'causes_immobilisation', 'unites_compteur', 'moments_releve',
                                                      'unites_poids', 'voyages', 'points_controle_depart', 'controle_depart_exige',
                                                      'defauts_ouverts', 'derniere_releve', 'niveaux_carburant'])
          AND jsonb_array_length(current_setting('t.listes')::jsonb -> 'defauts_ouverts') = 1
          AND jsonb_array_length(current_setting('t.listes')::jsonb -> 'niveaux_carburant') = 5
          AND current_setting('t.listes')::jsonb -> 'derniere_releve' = 'null'::jsonb,
  'listes terrain : champs anterieurs conserves, defauts, derniere releve (aucune) et niveaux ajoutes');
SELECT ok((current_setting('t.points')::jsonb ?& ARRAY['serveur_le', 'vehicule', 'controle_depart_exige', 'points', 'dernier_controle_du_jour']),
  'points du controle : champs D-217 conserves');

-- Reconstat par la tablette : pas de doublon ; point conforme sur defaut ouvert : consigne seulement.
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-ctrl-1', 'fonction', 'appareil_enregistrer_controle_depart',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000c01', 'capture_le', now() - interval '2 hours',
      'points', '[{"point":"00000000-0000-4000-d232-0000000000f1","resultat":"non_conforme","observation":"Toujours molle"},
                  {"point":"00000000-0000-4000-d232-0000000000f2","resultat":"conforme"}]'::jsonb))))::text, true);
RESET ROLE;
SELECT is(current_setting('t.sync')::jsonb -> 0 ->> 'accuse', 'accepte', 'controle tablette accepte');
SELECT ok((SELECT count(*) = 1 FROM public.defauts_vehicule WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1' AND statut = 'ouvert')
          AND (SELECT nb_constats = 2 AND derniere_observation = 'Toujours molle' AND observation = 'Pedale molle'
                 FROM public.defauts_vehicule WHERE id = current_setting('t.d1')::uuid),
  'reconstat : meme defaut, compteur et derniere observation, constat d''origine intact');
SET LOCAL ROLE anon;
SELECT set_config('t.sync', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-ctrl-2', 'fonction', 'appareil_enregistrer_controle_depart',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000c02', 'capture_le', now() - interval '90 minutes',
      'points', '[{"point":"00000000-0000-4000-d232-0000000000f1","resultat":"conforme"},
                  {"point":"00000000-0000-4000-d232-0000000000f2","resultat":"conforme"}]'::jsonb))))::text, true);
RESET ROLE;
SELECT ok((SELECT statut = 'ouvert' FROM public.defauts_vehicule WHERE id = current_setting('t.d1')::uuid)
          AND EXISTS (SELECT 1 FROM public.defauts_vehicule_journal WHERE defaut_id = current_setting('t.d1')::uuid AND action = 'controle_conforme'),
  'point de nouveau conforme : defaut toujours ouvert, constat consigne au journal');

-- 4. Releve camion par la tablette -----------------------------------------------------------------
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 100, 'km')$$, '42501', NULL,
  'releve : appel RPC direct refuse, meme avec jeton');
RESET ROLE;
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 'NaN'::numeric, 'km')$$, '22023', NULL, 'compteur NaN refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 100, 'litre')$$, '22023', NULL, 'unite inconnue refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 100, 'km', 'presque_vide')$$, '22023', NULL,
  'niveau de carburant inconnu refuse');
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now() + interval '1 hour', 100, 'km')$$, '22023', NULL,
  'heure de capture future refusee');
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 100, 'km', NULL, ARRAY[gen_random_uuid()])$$, '22023', NULL,
  'defaut inconnu ou d''un autre camion refuse');
SELECT pg_temp.tablette('jeton-tablette-d232-0002');
SELECT throws_ok($$SELECT public.appareil_declarer_releve(gen_random_uuid(), now(), 100, 'km')$$, 'P0001',
  'service_non_ouvert : aucun service chauffeur ouvert sur la tablette a l''heure de capture', 'releve refusee sans service ouvert');
SELECT pg_temp.tablette(NULL);
SELECT throws_ok($$SELECT public.appareil_derniere_releve()$$, '28000', NULL, 'lecture sans jeton : refus 28000');

SELECT pg_temp.tablette('jeton-tablette-d232-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.r', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-releve-1', 'fonction', 'appareil_declarer_releve', 'capture_le', now() - interval '30 minutes',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000a01', 'capture_le', now() - interval '30 minutes',
      'compteur', 120400, 'unite_compteur', 'km', 'niveau_carburant', 'moitie',
      'defauts_constates', jsonb_build_array(current_setting('t.d1'), current_setting('t.d1')), 'remarque', 'Freins a surveiller'))))::text, true);
RESET ROLE;
SELECT is(current_setting('t.r')::jsonb -> 0 ->> 'accuse', 'accepte', 'releve : acceptee par la porte appareil_synchroniser');
SELECT set_config('t.r1', current_setting('t.r')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'releve_id', true);
SELECT ok((SELECT vehicle_id = '00000000-0000-4000-d232-0000000000b1' AND driver_id = '00000000-0000-4000-d232-0000000000d1'
             AND service_id = '00000000-0000-4000-d232-0000000000c1' AND appareil_id = '00000000-0000-4000-d232-0000000000e1'
             AND compteur_valeur = 120400 AND compteur_unite = 'km' AND niveau_carburant = 'moitie'
             AND defauts_constates = ARRAY[current_setting('t.d1')::uuid] AND remarque = 'Freins a surveiller'
             AND incoherences = '[]'::jsonb
             FROM public.releves_camion WHERE id = current_setting('t.r1')::uuid),
  'releve : camion, chauffeur, service derives par le serveur ; defauts dedoublonnes');
SELECT ok((SELECT type = 'releve_camion' AND statut = 'non_requise' AND source_table = 'releves_camion' AND source_id = current_setting('t.r1')
             AND (donnees ->> 'declaratif')::boolean
             FROM public.evenements_operationnels WHERE emetteur = 'appareil:00000000-0000-4000-d232-0000000000e1'
              AND client_id = '00000000-0000-4000-d232-000000000a01'),
  'trace terrain : evenement non_requise rattache a la releve, declaratif');
SELECT ok(EXISTS (SELECT 1 FROM public.defauts_vehicule_journal WHERE defaut_id = current_setting('t.d1')::uuid AND action = 'releve_constate'),
  'defaut constate a la releve : consigne au journal du defaut');
SELECT is((SELECT count(*)::int FROM public.releves_compteur WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1'), 0,
  'releve declarative : aucun releve kilometrique de facturation cree');

-- Idempotence
SET LOCAL ROLE anon;
SELECT set_config('t.r2', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-releve-2', 'fonction', 'appareil_declarer_releve',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000a01', 'capture_le', now(), 'compteur', 1, 'unite_compteur', 'km'))))::text, true);
RESET ROLE;
SELECT ok((current_setting('t.r2')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'releve_id') = current_setting('t.r1')
          AND (current_setting('t.r2')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'deja_recu')::boolean
          AND (SELECT count(*) = 1 FROM public.releves_camion WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1'),
  'idempotence : meme client_id, meme releve, rien de recree');

-- Chauffeur entrant : derniere releve lue par la tablette.
SET LOCAL ROLE anon;
SELECT set_config('t.der', public.appareil_derniere_releve()::text, true);
RESET ROLE;
SELECT ok((current_setting('t.der')::jsonb -> 'derniere_releve' ->> 'id') = current_setting('t.r1')
          AND (current_setting('t.der')::jsonb -> 'derniere_releve' -> 'compteur' ->> 'valeur')::numeric = 120400
          AND (current_setting('t.der')::jsonb -> 'derniere_releve' ->> 'declaratif')::boolean
          AND (current_setting('t.der')::jsonb -> 'derniere_releve' -> 'chauffeur' ->> 'nom') = 'Chauffeur sortant D232'
          AND jsonb_array_length(current_setting('t.der')::jsonb -> 'defauts_ouverts') = 1,
  'chauffeur entrant : derniere releve declarative et defauts ouverts');

-- Compteur en baisse : consigne, jamais refuse.
SET LOCAL ROLE anon;
SELECT set_config('t.r3', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-releve-3', 'fonction', 'appareil_declarer_releve',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000a03', 'capture_le', now() - interval '10 minutes',
      'compteur', 120300, 'unite_compteur', 'km'))))::text, true);
RESET ROLE;
SELECT is((SELECT incoherences -> 0 ->> 'code' FROM public.releves_camion
            WHERE id = (current_setting('t.r3')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'releve_id')::uuid),
  'compteur_inferieur_a_la_releve_precedente', 'compteur en baisse : incoherence consignee, releve conservee');

-- 5. Levee et rattachement --------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'Repare ce jour')$$, current_setting('t.d1')), '42501', NULL,
  'levee : refusee sans ecriture maintenance ou flotte');
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule WHERE id = current_setting('t.d1')::uuid), 1,
  'lecture : comptable (vue flotte) voit le defaut');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'Repare ce jour')$$, current_setting('t.d1')), '42501', NULL,
  'levee : refusee hors du perimetre du camion');
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule WHERE id = current_setting('t.d1')::uuid), 0,
  'lecture : defaut invisible hors perimetre');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'ok')$$, current_setting('t.d1')), '22023', NULL, 'motif trop court refuse');
SELECT throws_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'Repare ce jour', gen_random_uuid())$$, current_setting('t.d1')), '22023', NULL,
  'preuve etrangere au defaut refusee');
SELECT throws_ok(format($$SELECT public.rattacher_defaut_vehicule(%L, '00000000-0000-4000-d232-000000000102', NULL, 'Panne')$$, current_setting('t.d1')),
  '22023', NULL, 'rattachement a l''immobilisation d''un autre camion refuse');
SELECT lives_ok(format($$SELECT public.rattacher_defaut_vehicule(%L, '00000000-0000-4000-d232-000000000101', NULL, 'Panne de freins')$$, current_setting('t.d1')),
  'rattachement manuel a l''immobilisation du camion');
RESET ROLE;
-- Preuve deposee sur le defaut (D-083), inseree ici sans le service de stockage.
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, sha256, depose_par, statut, confirme_le)
VALUES ('00000000-0000-4000-d232-000000000f01', 'defaut_vehicule', current_setting('t.d1')::uuid, 'maintenance', '00000000-0000-4000-d232-0000000000a1',
  'defaut_vehicule/' || current_setting('t.d1') || '/00000000-0000-4000-d232-000000000f01.jpg', 'freins.jpg', 'image/jpeg', 1000,
  repeat('a', 64), '00000000-0000-4000-d232-000000000002', 'deposee', now());
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000002');
SET LOCAL ROLE authenticated;
SELECT lives_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'Plaquettes changees', '00000000-0000-4000-d232-000000000f01')$$, current_setting('t.d1')),
  'levee motivee avec preuve par le mecanicien');
SELECT throws_ok(format($$SELECT public.lever_defaut_vehicule(%L, 'Deuxieme levee')$$, current_setting('t.d1')), '22023', NULL,
  'defaut deja leve : refus');
RESET ROLE;
SELECT ok((SELECT statut = 'leve' AND leve_par = '00000000-0000-4000-d232-000000000002' AND motif_levee = 'Plaquettes changees'
             AND piece_levee_id = '00000000-0000-4000-d232-000000000f01' AND immobilisation_id = '00000000-0000-4000-d232-000000000101'
             FROM public.defauts_vehicule WHERE id = current_setting('t.d1')::uuid),
  'defaut leve : auteur, motif, preuve, rattachement');
SELECT throws_ok(format($$DELETE FROM public.defauts_vehicule WHERE id = %L$$, current_setting('t.d1')), '42501', NULL,
  'suppression d''un defaut refusee, meme hors API');
SELECT throws_ok(format($$UPDATE public.releves_camion SET remarque = 'x' WHERE id = %L$$, current_setting('t.r1')), '42501', NULL,
  'releve immuable');

-- Defaut leve entre la copie et la reception : releve acceptee, levee signalee.
SELECT pg_temp.tablette('jeton-tablette-d232-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.r4', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd232-releve-4', 'fonction', 'appareil_declarer_releve',
    'params', jsonb_build_object('client_id', '00000000-0000-4000-d232-000000000a04', 'capture_le', now() - interval '1 minute',
      'compteur', 120500, 'unite_compteur', 'km', 'defauts_constates', jsonb_build_array(current_setting('t.d1'))))))::text, true);
SELECT set_config('t.pts', public.appareil_points_controle_depart()::text, true);
RESET ROLE;
SELECT is(current_setting('t.r4')::jsonb -> 0 -> 'resultat' -> 'valeur' -> 'defauts_deja_leves' ->> 0, current_setting('t.d1'),
  'defaut deja leve a la reception : signale, releve acceptee');
SELECT is(jsonb_array_length(current_setting('t.pts')::jsonb -> 'defauts_ouverts'), 0, 'defaut leve : plus rappele a la tablette');

-- Un nouveau constat apres levee ouvre un nouveau defaut.
SELECT pg_temp.se_connecter('00000000-0000-4000-d232-000000000001');
SET LOCAL ROLE authenticated;
SELECT public.enregistrer_controle_depart('00000000-0000-4000-d232-0000000000b1',
  '[{"point":"00000000-0000-4000-d232-0000000000f1","resultat":"non_conforme","observation":"Bruit au freinage"},
    {"point":"00000000-0000-4000-d232-0000000000f2","resultat":"conforme"}]'::jsonb, p_date => now());
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.defauts_vehicule WHERE vehicle_id = '00000000-0000-4000-d232-0000000000b1' AND statut = 'ouvert'
            AND id <> current_setting('t.d1')::uuid), 1, 'nouveau constat apres levee : nouveau defaut ouvert');

SELECT * FROM finish();
ROLLBACK;
