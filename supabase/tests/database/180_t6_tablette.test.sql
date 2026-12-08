-- Tests (D-210, lot T6 tablette) : correction d'une saisie refusee par une
-- nouvelle operation liee a l'originale, et version minimale d'application
-- controlee par les portes de synchronisation. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.version(p text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', CASE WHEN p IS NULL THEN '{}' ELSE json_build_object('x-sigtb-app-version', p)::text END, true);
$$;
CREATE FUNCTION pg_temp.accuse(p_sorties jsonb, p_client text) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT e FROM jsonb_array_elements(p_sorties) e WHERE e ->> 'client_id' = p_client LIMIT 1;
$$;
CREATE FUNCTION pg_temp.tablette(p_jeton text, p_version text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', jsonb_strip_nulls(jsonb_build_object('x-sigtb-jeton', p_jeton, 'x-sigtb-app-version', p_version))::text, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.accuse(jsonb, text) TO authenticated, anon;

SELECT plan(46);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8180-000000000001', 'agent.t6t@exemple.invalid'),
  ('00000000-0000-4000-8180-000000000002', 'autre.t6t@exemple.invalid'),
  ('00000000-0000-4000-8180-000000000003', 'admin.t6t@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8180-000000000001', 'contract_manager', 'Agent T6', 'active'),
  ('00000000-0000-4000-8180-000000000002', 'accountant', 'Autre T6', 'active'),
  ('00000000-0000-4000-8180-000000000003', 'admin', 'Admin T6', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
-- Tablette (jeton d'appareil, D-152) associee a un camion.
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-8180-0000000000a1', 'Mine T6 tablette', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-8180-0000000000b1', 'TEST-T6T-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-8180-0000000000a1');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-8180-0000000000e1', 'TEST-T6T-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-t6t-0001', 'active', '00000000-0000-4000-8180-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-8180-0000000000e1', '00000000-0000-4000-8180-0000000000b1', 'tablette', now() - interval '1 day', 'Test T6');

-- Etat initial : aucune version minimale inventee.
SELECT is((SELECT count(*)::int FROM public.versions_application_minimales WHERE version_minimale IS NOT NULL), 0,
  'aucune version minimale fixee par la migration');

-- ---------------------------------------------------------------- 1. Correction
SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000001');
SELECT pg_temp.version(NULL);
SET LOCAL ROLE authenticated;

-- Saisie d'origine refusee par le serveur (parametre inconnu : refus metier).
CREATE TEMP TABLE l1 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-o1', 'fonction', 'declarer_pause', 'args', jsonb_build_object('p_inconnu', 1)))) AS s;
SELECT is(pg_temp.accuse((SELECT s FROM l1), 't6t-o1') ->> 'statut', 'refuse', 'origine refusee par le serveur');
CREATE TEMP TABLE orig_avant AS SELECT statut, motif, resultat, corrige_client_id FROM public.sync_mobile_operations WHERE client_id = 't6t-o1';

-- Correction : nouvel identifiant, lien vers l'origine.
CREATE TEMP TABLE l2 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c1', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-o1',
    'args', jsonb_build_object('p_inconnu', 2)))) AS s;
SELECT is(pg_temp.accuse((SELECT s FROM l2), 't6t-c1') ->> 'corrige_client_id', 't6t-o1', 'accuse de la correction : lien vers l origine');
SELECT is((SELECT corrige_client_id FROM public.sync_mobile_operations WHERE client_id = 't6t-c1'), 't6t-o1',
  'correction archivee avec son lien');
SELECT is((SELECT corrige_client_id FROM public.sync_mobile_operations WHERE client_id = 't6t-c1'), 't6t-o1',
  'lien lisible par l auteur (RLS lecture_auteur)');
SELECT ok((SELECT o.statut = a.statut AND o.motif IS NOT DISTINCT FROM a.motif AND o.resultat = a.resultat AND o.corrige_client_id IS NULL
             FROM public.sync_mobile_operations o, orig_avant a WHERE o.client_id = 't6t-o1'),
  'origine jamais reecrite : statut, motif, resultat inchanges');
SELECT is((SELECT count(*)::int FROM public.sync_mobile_operations WHERE client_id IN ('t6t-o1', 't6t-c1')), 2,
  'origine conservee a cote de la correction (jamais effacee)');

-- Rejeu de la correction : deja recue, lien rendu.
CREATE TEMP TABLE l3 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c1', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-o1',
    'args', jsonb_build_object('p_inconnu', 2)))) AS s;
SELECT is(pg_temp.accuse((SELECT s FROM l3), 't6t-c1') ->> 'statut', 'deja_recu', 'rejeu de la correction : deja_recu');
SELECT is(pg_temp.accuse((SELECT s FROM l3), 't6t-c1') ->> 'corrige_client_id', 't6t-o1', 'rejeu : lien rendu');

-- Seconde correction de la meme origine : refusee.
CREATE TEMP TABLE l4 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c2', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-o1', 'args', '{}'::jsonb),
  jsonb_build_object('client_id', 't6t-c3', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-inconnu', 'args', '{}'::jsonb),
  jsonb_build_object('client_id', 't6t-c4', 'fonction', 'declarer_arrivee', 'corrige_client_id', 't6t-c1', 'args', '{}'::jsonb),
  jsonb_build_object('client_id', 't6t-c5', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-c5', 'args', '{}'::jsonb))) AS s;
SELECT is(pg_temp.accuse((SELECT s FROM l4), 't6t-c2') ->> 'code', 'correction_invalide', 'origine deja corrigee : correction refusee');
SELECT is(pg_temp.accuse((SELECT s FROM l4), 't6t-c3') ->> 'code', 'correction_invalide', 'origine inconnue : correction refusee');
SELECT is(pg_temp.accuse((SELECT s FROM l4), 't6t-c4') ->> 'code', 'correction_invalide', 'autre fonction que l origine : refusee');
SELECT is(pg_temp.accuse((SELECT s FROM l4), 't6t-c5') ->> 'code', 'correction_invalide', 'une saisie ne se corrige pas elle-meme');
SELECT is((SELECT count(*)::int FROM public.sync_mobile_operations
            WHERE client_id IN ('t6t-c2', 't6t-c3', 't6t-c4', 't6t-c5') AND corrige_client_id IS NULL AND statut = 'refuse'), 4,
  'corrections refusees archivees sans lien (rejeu idempotent)');

-- Correction d'une correction refusee : chaine permise.
CREATE TEMP TABLE l5 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c6', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-c1', 'args', jsonb_build_object('p_inconnu', 3)))) AS s;
SELECT is(pg_temp.accuse((SELECT s FROM l5), 't6t-c6') ->> 'corrige_client_id', 't6t-c1', 'correction d une correction refusee : chaine');
RESET ROLE;

-- Origine acceptee : elle ne se corrige pas par la synchronisation.
INSERT INTO public.sync_mobile_operations (client_id, fonction, auteur, statut, resultat)
VALUES ('t6t-acc', 'declarer_pause', '00000000-0000-4000-8180-000000000001', 'accepte', '{}'::jsonb);
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.accuse(public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c7', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-acc', 'args', '{}'::jsonb))), 't6t-c7') ->> 'code',
  'correction_invalide', 'origine acceptee : correction refusee');
RESET ROLE;

-- Origine a arbitrer : la correction est permise.
INSERT INTO public.sync_mobile_operations (client_id, fonction, auteur, statut, resultat, motif)
VALUES ('t6t-arb', 'declarer_pause', '00000000-0000-4000-8180-000000000001', 'a_arbitrer', '{}'::jsonb, 'Conflit a arbitrer par une personne : test');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.accuse(public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c8', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-arb', 'args', jsonb_build_object('p_inconnu', 4)))), 't6t-c8') ->> 'corrige_client_id',
  't6t-arb', 'origine a arbitrer : correction liee');
RESET ROLE;

-- Lien de correction cote appareil (emetteur appareil:).
SELECT pg_temp.tablette('jeton-tablette-t6t-0001', NULL);
SET LOCAL ROLE anon;
SELECT is(pg_temp.accuse(public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-a1', 'fonction', 'declarer_pause', 'args', jsonb_build_object('p_inconnu', 1)))), 't6t-a1') ->> 'statut',
  'refuse', 'appareil : origine refusee');
SELECT is(pg_temp.accuse(public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-a2', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-a1', 'args', jsonb_build_object('p_inconnu', 2)))), 't6t-a2') ->> 'corrige_client_id',
  't6t-a1', 'appareil : correction liee a son origine');
RESET ROLE;
SELECT ok((SELECT emetteur LIKE 'appareil:%' AND corrige_client_id = 't6t-a1' FROM public.sync_mobile_operations WHERE client_id = 't6t-a2'),
  'appareil : lien archive sous l emetteur appareil');
SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000001');
SELECT pg_temp.version(NULL);
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.accuse(public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-c9', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-a1', 'args', '{}'::jsonb))), 't6t-c9') ->> 'code',
  'correction_invalide', 'un compte ne corrige pas une saisie de l appareil');
RESET ROLE;

-- Un autre compte ne corrige pas la saisie d'un autre emetteur.
SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.accuse(public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-b1', 'fonction', 'declarer_pause', 'corrige_client_id', 't6t-c6', 'args', '{}'::jsonb))), 't6t-b1') ->> 'code',
  'correction_invalide', 'saisie d un autre emetteur : inconnue, correction refusee');
RESET ROLE;

-- ---------------------------------------------------------------- 2. Version minimale
SELECT ok(public.version_application_rang('1.10') > public.version_application_rang('1.9'), 'rang : 1.10 superieur a 1.9 (numerique)');
SELECT is(public.version_application_rang('0.1.0-debug'), ARRAY[0, 1, 0, 0], 'rang : suffixe ignore, complete par des zeros');
SELECT ok(public.version_application_rang('v1') IS NULL, 'rang : version illisible = NULL');

SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((public.verifier_version_application('pwa', NULL) ->> 'accepte')::boolean, 'sans minimum : application sans numero acceptee');
SELECT throws_ok($$SELECT public.definir_version_minimale('pwa', '1.2.0', 'essai agent')$$, '42501', NULL,
  'un compte non administrateur ne fixe pas la version minimale');
SELECT throws_ok($$INSERT INTO public.versions_application_minimales (plateforme, version_minimale, motif) VALUES ('pwa', '9.9', 'direct')$$,
  '42501', NULL, 'aucune ecriture directe dans la table des versions');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000003');
SELECT pg_temp.version('1.1.0');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_version_minimale('pwa', '1.x', 'format faux')$$, '22023', NULL, 'version mal formee refusee');
SELECT throws_like($$SELECT public.definir_version_minimale('pwa', '1.2.0', 'Protocole modifie')$$, '%superieure a la version de votre application (1.1.0)%',
  'minimum pwa superieur a la version de l administrateur : refuse (il se bloquerait)');
RESET ROLE;
SELECT pg_temp.version('1.2.0');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.definir_version_minimale('pwa', '1.2.0', 'Protocole de synchronisation modifie')$$,
  'l administrateur fixe la version minimale pwa');
SELECT lives_ok($$SELECT public.definir_version_minimale('android', '0.2.0', 'APK 0.2.0 diffusee')$$,
  'l administrateur fixe la version minimale android');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000001');
SELECT pg_temp.version(NULL);
SET LOCAL ROLE authenticated;
SELECT throws_like($$SELECT public.synchroniser_saisies_mobile('[]'::jsonb)$$, 'version_application_refusee%',
  'minimum fixe : application sans numero refusee par la porte');
SELECT throws_ok($$SELECT public.synchroniser_saisies_mobile('[]'::jsonb)$$, 'PT426', NULL,
  'refus de version : SQLSTATE PT426 (HTTP 426 par PostgREST)');
RESET ROLE;
SELECT pg_temp.version('1.1.9');
SET LOCAL ROLE authenticated;
SELECT throws_like($$SELECT public.synchroniser_saisies_mobile('[]'::jsonb)$$, 'version_application_refusee%1.1.9%1.2.0%',
  'version inferieure refusee avec un message clair (version et minimum)');
RESET ROLE;
SELECT pg_temp.version('1.10.0');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE l6 AS SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 't6t-v1', 'fonction', 'declarer_pause', 'args', '{}'::jsonb))) AS s;
SELECT is(jsonb_array_length((SELECT s FROM l6)), 1, 'version superieure acceptee : lot traite');
SELECT is((SELECT version_application FROM public.sync_mobile_operations WHERE client_id = 't6t-v1'), '1.10.0',
  'version declaree conservee sur l operation');
SELECT ok(NOT (public.verifier_version_application('pwa', '1.1') ->> 'accepte')::boolean
          AND (public.verifier_version_application('pwa', '1.2') ->> 'accepte')::boolean,
  'controle pour l ecran bloquant : 1.1 refusee, 1.2 acceptee (1.2 = 1.2.0)');
RESET ROLE;

-- Porte de l'appareil, chemin complet : jeton et version de l'APK en en-tete.
SELECT pg_temp.tablette('jeton-tablette-t6t-0001', '0.1.0');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, 'PT426', NULL,
  'appareil_synchroniser : APK 0.1.0 refusee (HTTP 426) quand le minimum android est 0.2.0');
RESET ROLE;
SELECT pg_temp.tablette('jeton-tablette-t6t-0001', '0.2.0');
SET LOCAL ROLE anon;
SELECT lives_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, 'appareil_synchroniser : APK 0.2.0 acceptee');
RESET ROLE;

-- Retrait du minimum : plus aucun blocage.
SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000003');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.definir_version_minimale('pwa', NULL, 'Retrait apres recette')$$, 'retrait du minimum pwa');
SELECT is((SELECT count(*)::int FROM public.versions_application_minimales_journal), 3, 'journal : trois modifications avec motif');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-8180-000000000001');
SELECT pg_temp.version(NULL);
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.synchroniser_saisies_mobile('[]'::jsonb)$$, 'minimum retire : application sans numero acceptee');
SELECT is((SELECT count(*)::int FROM public.versions_application_minimales_journal), 0, 'journal illisible par un non-administrateur');
RESET ROLE;

SELECT throws_ok($$UPDATE public.versions_application_minimales_journal SET motif = 'reecrit'$$, '42501', NULL, 'journal immuable');
SELECT ok(NOT has_function_privilege('anon', 'public.definir_version_minimale(text, text, text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.sync_controler_version(text)', 'EXECUTE'),
  'droits : definir_version_minimale fermee a anon, controle interne ferme aux comptes');

SELECT finish();
ROLLBACK;
