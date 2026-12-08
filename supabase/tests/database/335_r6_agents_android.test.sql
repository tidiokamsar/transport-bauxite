-- Tests R6 (D-283) : application Android des agents, cote serveur.
-- (1) Invariant d'auteur : deux agents sur une meme tablette, lots entremeles,
--     jeton de la tablette present : chaque saisie part sous son auteur,
--     jamais sous l'appareil ; idempotence par auteur.
-- (2) Liste blanche du mode compte (base vie, prise de poste HSE, controle
--     avant depart).
-- (3) Parcours de la tablette camion retire sans suppression (PT410), retour
--     arriere par reglage.
-- (4) Droits d'ecriture du compte connecte (mes_modules_ecriture), lus par
--     l'application pour n'afficher que les gestes autorises.
-- Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.agent(p_id uuid, p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true),
         set_config('request.headers', jsonb_strip_nulls(jsonb_build_object('x-sigtb-jeton', p_jeton,
           'x-sigtb-plateforme', 'android'))::text, true);
$$;
CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', jsonb_build_object('x-sigtb-jeton', p_jeton)::text, true);
$$;
-- Une declaration d'evenement de compte (D-216), identifiee par son client_id ; l'identifiant
-- de l'evenement est propre a la saisie (comme l'application le genere).
CREATE FUNCTION pg_temp.op(p_client text, p_description text) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object('client_id', p_client, 'fonction', 'declarer_evenement_compte', 'capture_le', now() - interval '2 minutes',
    'args', jsonb_build_object('p_client_id', md5(p_client || ':' || p_description)::uuid, 'p_type', 'immobilisation_signalee',
      'p_vehicle_id', '00000000-0000-4000-d283-0000000000b1', 'p_capture_le', now() - interval '2 minutes',
      'p_description', p_description));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.op(text, text) TO authenticated;

SELECT plan(29);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d283-000000000001', 'agent.a.d283@exemple.invalid'),
  ('00000000-0000-4000-d283-000000000002', 'agent.b.d283@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d283-0000000000a1', 'Mine D283', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d283-000000000001', 'operations_manager', 'Agent A D283', 'active', '00000000-0000-4000-d283-0000000000a1'),
  ('00000000-0000-4000-d283-000000000002', 'fleet_manager', 'Agent B D283', 'active', '00000000-0000-4000-d283-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d283-0000000000b1', 'TEST-D283-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d283-0000000000a1');
-- Tablette partagee du site, avec un jeton valide (D-152).
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d283-0000000000e1', 'TEST-D283-TAB', 'telematic_unit', 'tablette', 'jeton-tablette-d283-0001', 'active', '00000000-0000-4000-d283-0000000000a1');

-- 1. Invariant d'auteur ---------------------------------------------------------------
-- Lot 1 de A, lot 2 de B, lot 3 de A (rejoue son operation et en ajoute une), lot 4 de B
-- (meme client_id que A) : le jeton de la tablette accompagne chaque lot.
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000001', 'jeton-tablette-d283-0001');
SET LOCAL ROLE authenticated;
SELECT is(public.synchroniser_saisies_mobile(jsonb_build_array(pg_temp.op('d283-a-1', 'Saisie de A'))) -> 0 ->> 'accuse',
  'accepte', 'agent A : saisie acceptee malgre le jeton de tablette dans la requete');
RESET ROLE;
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000002', 'jeton-tablette-d283-0001');
SET LOCAL ROLE authenticated;
SELECT is(public.synchroniser_saisies_mobile(jsonb_build_array(pg_temp.op('d283-b-1', 'Saisie de B'))) -> 0 ->> 'accuse',
  'accepte', 'agent B, meme tablette : saisie acceptee');
RESET ROLE;
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000001', 'jeton-tablette-d283-0001');
SET LOCAL ROLE authenticated;
SELECT is(jsonb_path_query_array(public.synchroniser_saisies_mobile(jsonb_build_array(
            pg_temp.op('d283-a-1', 'Saisie de A'), pg_temp.op('d283-a-2', 'Deuxieme saisie de A'))), '$[*].accuse')::text,
  '["deja_recu", "accepte"]', 'agent A : nouvel essai reconnu (deja recu), nouvelle saisie acceptee');
RESET ROLE;
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000002', 'jeton-tablette-d283-0001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT r ->> 'accuse' || '|' || (r ->> 'code') FROM (SELECT public.synchroniser_saisies_mobile(jsonb_build_array(
             pg_temp.op('d283-a-2', 'Saisie de B au meme client_id'))) -> 0 AS r) x),
  'refuse|client_id_conflit', 'agent B, client_id deja utilise par A : refuse (client_id_conflit), jamais rattache a A');
RESET ROLE;

SELECT is((SELECT count(*)::integer FROM public.sync_mobile_operations WHERE client_id LIKE 'd283-%'), 4,
  'quatre operations : une par auteur et par client_id, aucun doublon');
SELECT is((SELECT count(*)::integer FROM public.sync_mobile_operations WHERE client_id LIKE 'd283-%' AND appareil_id IS NOT NULL), 0,
  'aucune operation attribuee a la tablette');
SELECT is((SELECT string_agg(client_id || '=' || right(auteur::text, 1), ',' ORDER BY client_id, auteur)
             FROM public.sync_mobile_operations WHERE client_id LIKE 'd283-%'),
  'd283-a-1=1,d283-a-2=1,d283-a-2=2,d283-b-1=2', 'chaque operation sous son auteur ; le refus de B reste sous B');
SELECT is((SELECT count(*)::integer FROM public.evenements_operationnels WHERE description = 'Saisie de A'), 1,
  'rejeu de A : un seul evenement cree');
SELECT ok((SELECT bool_and(emetteur = 'auteur:' || auteur::text) FROM public.sync_mobile_operations WHERE client_id LIKE 'd283-%'),
  'emetteur = auteur:<compte> pour chaque operation');

-- Lecture : chaque agent ne voit que ses operations.
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000002', NULL);
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.sync_mobile_operations WHERE client_id LIKE 'd283-%'), 2,
  'agent B : lit ses deux operations seulement');
RESET ROLE;

-- 2. Liste blanche du mode compte ------------------------------------------------------
SELECT is((SELECT string_agg(fonction || ':' || array_to_string(emetteurs, '+') || ':' || actif::text, ',' ORDER BY fonction)
             FROM public.sync_operations_autorisees
            WHERE fonction IN ('pointer_base_vie', 'enregistrer_prise_poste_hse', 'enregistrer_controle_depart')),
  'enregistrer_controle_depart:compte:true,enregistrer_prise_poste_hse:compte:true,pointer_base_vie:compte:true',
  'base vie, prise de poste HSE et controle avant depart : saisies d''agent hors connexion');
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000001', NULL);
SET LOCAL ROLE authenticated;
SELECT is((public.synchroniser_saisies_mobile(jsonb_build_array(jsonb_build_object('client_id', 'd283-bv-1',
            'fonction', 'pointer_base_vie', 'capture_le', now() - interval '1 minute',
            'args', jsonb_build_object('p_vehicle', '00000000-0000-4000-d283-0000000000b1', 'p_type', 'sortie',
              'p_survenu_le', now() - interval '1 minute')))) -> 0 ->> 'accuse'),
  'refuse', 'base vie par la porte des comptes : executee, refus metier renvoye a l''agent (aucun poste ouvert)');
RESET ROLE;
SELECT ok((SELECT statut = 'refuse' AND motif LIKE 'Sortie refusee : aucun poste ouvert%'
             FROM public.sync_mobile_operations WHERE client_id = 'd283-bv-1'),
  'base vie : refus motive par la regle metier, pas par la liste blanche');

-- 3. Tablette camion retiree ------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d283-0001');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, 'PT410', NULL,
  'tablette camion : porte de synchronisation refusee (HTTP 410)');
SELECT throws_ok($$SELECT public.appareil_etat_service()$$, 'PT410', NULL,
  'parcours chauffeur : etat du service refuse');
SELECT throws_ok($$SELECT public.appareil_envoyer_positions('[]'::jsonb)$$, 'PT410', NULL,
  'tablette camion : envoi de positions refuse (plus de collecte par la tablette, D-265)');
RESET ROLE;
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000001', NULL);
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_code_chauffeur(gen_random_uuid(), '284917')$$, 'PT410', NULL,
  'code personnel d''un chauffeur : definition refusee (parcours chauffeur retire)');
SELECT throws_ok($$SELECT public.reinitialiser_code_chauffeur(gen_random_uuid(), 'essai de retrait')$$, 'PT410', NULL,
  'code personnel d''un chauffeur : reinitialisation refusee (parcours chauffeur retire)');
RESET ROLE;
SELECT ok((SELECT obj_description('public.services_appareil'::regclass, 'pg_class') LIKE 'DEPRECIEE%')
          AND (SELECT obj_description('public.appareil_ouvrir_service'::regproc, 'pg_proc') LIKE 'DEPRECIEE%')
          AND to_regclass('public.chauffeurs_codes') IS NOT NULL AND to_regclass('public.services_gps_journal') IS NOT NULL,
  'fonctions et tables du parcours chauffeur conservees, marquees depreciees');
SELECT ok(NOT has_function_privilege('anon', 'public.tablette_mode_camion_actif()', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.tablette_mode_camion_actif()', 'EXECUTE')
          AND (SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.gps_appareil_requete()'::regprocedure),
  'reglage de retour arriere lu par le serveur seulement ; porte en SECURITY DEFINER, search_path vide');

-- Retour arriere : le reglage rouvre la tablette camion sans migration.
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SELECT pg_temp.tablette('jeton-tablette-d283-0001');
SET LOCAL ROLE anon;
SELECT lives_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, 'retour arriere : tablette camion rouverte par le reglage');
RESET ROLE;
DELETE FROM public.settings WHERE key = 'tablette_mode_camion_actif';
SELECT pg_temp.tablette('jeton-tablette-d283-0001');
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT public.appareil_synchroniser('[]'::jsonb)$$, 'PT410', NULL,
  'reglage absent : tablette camion fermee');
RESET ROLE;

-- 4. Droits d'ecriture du compte connecte -------------------------------------------
SELECT pg_temp.agent('00000000-0000-4000-d283-000000000001', NULL);
SET LOCAL ROLE authenticated;
SELECT ok('trips' = ANY (public.mes_modules_ecriture()),
  'agent A (operations_manager) : trips parmi ses modules en ecriture');
SELECT ok(cardinality(public.mes_modules_ecriture()) > 0
          AND NOT EXISTS (SELECT 1 FROM unnest(public.mes_modules_ecriture()) m WHERE NOT public.has_module_write(m)),
  'chaque module rendu est accorde par has_module_write');
RESET ROLE;
-- Retrait par droit utilisateur (D-036) : le module disparait de la liste.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
VALUES ('00000000-0000-4000-d283-000000000001', 'trips', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
SET LOCAL ROLE authenticated;
SELECT ok(NOT ('trips' = ANY (public.mes_modules_ecriture())),
  'droit utilisateur aucun : trips retire de la liste');
SELECT ok(NOT ('trips' = ANY (public.mes_modules_lecture()))
          AND NOT EXISTS (SELECT 1 FROM unnest(public.mes_modules_lecture()) m WHERE NOT public.has_module_view(m)),
  'mes_modules_lecture : chaque module rendu est accorde par has_module_view, trips retire');
RESET ROLE;
SELECT pg_temp.agent(NULL, NULL);
SET LOCAL ROLE authenticated;
SELECT is(public.mes_modules_ecriture(), '{}'::text[], 'sans compte connecte : liste vide');
RESET ROLE;
SELECT ok(NOT has_function_privilege('anon', 'public.mes_modules_ecriture()', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.mes_modules_ecriture()', 'EXECUTE')
          AND (SELECT NOT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.mes_modules_ecriture()'::regprocedure),
  'mes_modules_ecriture : SECURITY INVOKER, search_path vide, refusee a anon');
SELECT ok(NOT has_function_privilege('anon', 'public.mes_modules_lecture()', 'EXECUTE')
          AND (SELECT NOT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.mes_modules_lecture()'::regprocedure),
  'mes_modules_lecture : SECURITY INVOKER, search_path vide, refusee a anon');

SELECT * FROM finish();
ROLLBACK;
