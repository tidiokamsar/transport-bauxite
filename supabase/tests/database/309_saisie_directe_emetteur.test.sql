-- Test D-263 (migration 20270116090000) : liste blanche hors ligne des
-- saisies directes, emetteur `compte` seulement. La porte de l'appareil
-- (jeton de tablette, D-221) refuse un plein et un pointage (operation
-- interdite pour cet emetteur) sans rien ecrire ; un appel direct sans
-- compte est refuse ; la porte des comptes les accepte. Jeu isole, annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(9);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Jeu de donnees commun aux tests 300 a 309 ---------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000001', 'pompiste1.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000002', 'pompiste2.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000003', 'valideur.d263@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d263-0000000000a1', 'Mine D263', 'mine'),
  ('00000000-0000-4000-d263-0000000000a2', 'Port D263', 'port');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000001', 'operations_manager', 'Pompiste Un D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000002', 'operations_manager', 'Pompiste Deux D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000003', 'operations_manager', 'Valideur D263', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d263-000000000001', '00000000-0000-4000-d263-000000000002',
                                          '00000000-0000-4000-d263-000000000003']::uuid[]) u,
                             unnest(ARRAY['fuel', 'maintenance', 'vehicles']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Postes de test seuls actifs (la deduction du poste par l'heure en depend).
UPDATE public.work_shifts SET is_active = false;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, is_active) VALUES
  ('00000000-0000-4000-d263-0000000000e1', 'd263_jour', 'Jour D263', '06:00', '18:00', 92631, true),
  ('00000000-0000-4000-d263-0000000000e2', 'd263_nuit', 'Nuit D263', '18:00', '06:00', 92632, true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'TEST-D263-C1', 'Cuve D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 30000),
  ('00000000-0000-4000-d263-0000000000c2', 'TEST-D263-C2', 'Cuve port D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a2', 30000);
-- Le camion est rattache au port : le site du plein vient de la cuve.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b1', 'TEST-D263-CAM1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b2', 'TEST-D263-CHG1', 'Test', 0, 'loader', 'active', NULL);


CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', CASE WHEN p_jeton IS NULL THEN '{}' ELSE json_build_object('x-sigtb-jeton', p_jeton)::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000d9', 'TEST-D263-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d263-0001', 'active',
   '00000000-0000-4000-d263-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d263-0000000000d9', '00000000-0000-4000-d263-0000000000b1', 'tablette', now() - interval '1 day', 'Test D263');

-- 1. Liste blanche ---------------------------------------------------------------------------------------
SELECT is((SELECT array_agg(fonction ORDER BY fonction) FROM public.sync_operations_autorisees
            WHERE decision = 'D-263' AND actif AND emetteurs = ARRAY['compte'] AND regle_conflit = 'arbitrage'),
  ARRAY['saisir_plein_terrain', 'saisir_pointage_terrain'], 'deux saisies directes inscrites, actives, comptes seulement, en arbitrage');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.sync_operations_autorisees
                       WHERE fonction IN ('saisir_plein_terrain', 'saisir_pointage_terrain') AND 'appareil' = ANY (emetteurs)),
  'jamais inscrites pour le jeton d''appareil');

-- 2. Porte de l'appareil : refus, rien d'ecrit ---------------------------------------------------------------
SELECT pg_temp.tablette('jeton-tablette-d263-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.app', public.appareil_synchroniser(jsonb_build_array(
  jsonb_build_object('client_id', 'd263-app-plein-1', 'fonction', 'saisir_plein_terrain', 'capture_le', '2001-06-10 10:00+00',
    'args', jsonb_build_object('p_cle_client', 'd263-app-cle-0001', 'p_vehicle_id', '00000000-0000-4000-d263-0000000000b1',
      'p_litres', 60, 'p_compteur', 1250, 'p_stockage_id', '00000000-0000-4000-d263-0000000000c1',
      'p_heure', '2001-06-10 10:00+00', 'p_shift_id', '00000000-0000-4000-d263-0000000000e1')),
  jsonb_build_object('client_id', 'd263-app-point-1', 'fonction', 'saisir_pointage_terrain', 'capture_le', '2001-06-10 10:00+00',
    'args', jsonb_build_object('p_cle_client', 'd263-app-cle-0002', 'p_vehicle_id', '00000000-0000-4000-d263-0000000000b2',
      'p_index_debut', 10, 'p_index_fin', 18, 'p_site_id', '00000000-0000-4000-d263-0000000000a1',
      'p_shift_id', '00000000-0000-4000-d263-0000000000e1', 'p_date_poste', '2001-06-10'))))::text, true);
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-app-direct', '00000000-0000-4000-d263-0000000000b1', 60, 1250,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 10:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '42501', NULL,
  'appel direct par le jeton (role anon) refuse');
RESET ROLE;
SELECT ok((current_setting('t.app')::jsonb -> 0 ->> 'accuse') = 'refuse'
          AND (current_setting('t.app')::jsonb -> 0 ->> 'code') = 'operation_interdite',
  'porte de l''appareil : plein refuse (operation interdite pour cet emetteur)');
SELECT ok((current_setting('t.app')::jsonb -> 1 ->> 'accuse') = 'refuse'
          AND (current_setting('t.app')::jsonb -> 1 ->> 'code') = 'operation_interdite',
  'porte de l''appareil : pointage refuse');
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE saisie_directe AND date_fiche = '2001-06-10'), 0,
  'aucune fiche creee par l''appareil');
SELECT is((SELECT count(*)::integer FROM public.cles_client_terrain WHERE cle LIKE 'd263-app-%'), 0, 'aucune cle archivee');

-- 3. Porte des comptes : acceptee -----------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.cpt', public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 'd263-cpt-point-1', 'fonction', 'saisir_pointage_terrain', 'capture_le', '2001-06-10 10:00+00',
    'args', jsonb_build_object('p_cle_client', 'd263-cpt-cle-0002', 'p_vehicle_id', '00000000-0000-4000-d263-0000000000b2',
      'p_index_debut', 10, 'p_index_fin', 18, 'p_site_id', '00000000-0000-4000-d263-0000000000a1',
      'p_shift_id', '00000000-0000-4000-d263-0000000000e1', 'p_date_poste', '2001-06-10',
      'p_arrets', '[{"debut": "09:00", "fin": "09:30", "cause": "Graissage"}]'::jsonb))))::text, true);
RESET ROLE;
SELECT is(current_setting('t.cpt')::jsonb -> 0 ->> 'accuse', 'accepte', 'porte des comptes : pointage accepte');
SELECT is(current_setting('t.cpt')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'etat', 'a_valider',
  'porte des comptes : pointage en attente de validation par la fiche');

SELECT * FROM finish();
ROLLBACK;
