-- Tests (D-230) : saisies terrain des espaces « Mon travail » ajoutees a la
-- liste blanche hors ligne (migration 20261230120000_espaces_hors_ligne).
-- Inscription pour les comptes seulement, signature unique (appel par la
-- porte), rejeu d'un meme client_id sans double ecriture, refus metier d'une
-- seconde saisie du meme releve (arbitrage). Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(14);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- 1. Inscription ---------------------------------------------------------------------------------
SELECT is((SELECT count(*)::integer FROM public.sync_operations_autorisees
            WHERE fonction IN ('saisir_fiche_rotation', 'saisir_fiche_generique', 'saisir_fiche_pesee_agent',
                               'saisir_releve_compteur', 'inspecter_pneu_detail') AND actif),
          5, 'les cinq saisies terrain sont inscrites et actives');
SELECT is((SELECT count(*)::integer FROM public.sync_operations_autorisees
            WHERE decision = 'D-230' AND emetteurs = ARRAY['compte']),
          5, 'emetteur compte seul (la porte de l''appareil Android ne les accepte pas)');
SELECT is((SELECT regle_conflit FROM public.sync_operations_autorisees WHERE fonction = 'saisir_fiche_rotation'),
          'arbitrage', 'FR : un refus metier passe en arbitrage, jamais ecrase');
SELECT ok((SELECT '22023' = ANY (codes_conflit) FROM public.sync_operations_autorisees WHERE fonction = 'saisir_releve_compteur'),
          'releve deja saisi (22023) : code d''arbitrage');

-- 2. Signature unique (sync_executer_operation exige une seule fonction de ce nom) ---------------
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'saisir_fiche_rotation'), 1, 'saisir_fiche_rotation : une signature');
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'saisir_fiche_generique'), 1, 'saisir_fiche_generique : une signature');
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'saisir_fiche_pesee_agent'), 1, 'saisir_fiche_pesee_agent : une signature');
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'saisir_releve_compteur'), 1, 'saisir_releve_compteur : une signature');
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'inspecter_pneu_detail'), 1, 'inspecter_pneu_detail : une signature');

-- 3. Rejeu par la porte des comptes ---------------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-d230-000000000001', 'exploitation.d230@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d230-0000000000a1', 'Mine D230', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d230-000000000001', 'operations_manager', 'Exploitation D230', 'active', '00000000-0000-4000-d230-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d230-000000000001', 'trips', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d230-0000000000b1', 'TEST-D230-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d230-0000000000a1');

SELECT pg_temp.se_connecter('00000000-0000-4000-d230-000000000001');
SET LOCAL ROLE authenticated;

SELECT set_config('t.lot', jsonb_build_array(jsonb_build_object('client_id', 'd230-releve-1', 'fonction', 'saisir_releve_compteur',
  'capture_le', now() - interval '3 minutes',
  'args', jsonb_build_object('p_vehicle_id', '00000000-0000-4000-d230-0000000000b1', 'p_trip_id', NULL,
    'p_moment', 'autre', 'p_valeur', 120000, 'p_quand', now() - interval '3 minutes', 'p_source', 'saisie')))::text, true);

SELECT set_config('t.s1', public.synchroniser_saisies_mobile(current_setting('t.lot')::jsonb)::text, true);
SELECT is(current_setting('t.s1')::jsonb -> 0 ->> 'accuse', 'accepte', 'releve kilometrique hors ligne accepte par la porte');
SELECT set_config('t.s2', public.synchroniser_saisies_mobile(current_setting('t.lot')::jsonb)::text, true);
SELECT is(current_setting('t.s2')::jsonb -> 0 ->> 'accuse', 'deja_recu', 'meme client_id renvoye : deja recu');

RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.releves_compteur WHERE vehicle_id = '00000000-0000-4000-d230-0000000000b1'),
          1, 'un seul releve ecrit malgre le renvoi');

-- Fonction hors liste blanche : refusee par la porte, rien n'est appele.
SELECT pg_temp.se_connecter('00000000-0000-4000-d230-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.s3', public.synchroniser_saisies_mobile(jsonb_build_array(jsonb_build_object(
  'client_id', 'd230-hors-liste', 'fonction', 'corriger_releve_compteur', 'capture_le', now(),
  'args', jsonb_build_object('p_id', gen_random_uuid(), 'p_valeur', 1, 'p_motif', 'x'))))::text, true);
SELECT is(current_setting('t.s3')::jsonb -> 0 ->> 'accuse', 'refuse', 'fonction hors liste blanche refusee');

-- Inspection de pneu : appel direct refuse sans pneu, la porte rend un refus et non une erreur du lot.
SELECT set_config('t.s4', public.synchroniser_saisies_mobile(jsonb_build_array(jsonb_build_object(
  'client_id', 'd230-pneu-1', 'fonction', 'inspecter_pneu_detail', 'capture_le', now(),
  'args', jsonb_build_object('p_tire', gen_random_uuid(), 'p_inspecte_le', now(), 'p_nature', 'observation',
    'p_constats', jsonb_build_array(jsonb_build_object('code', 'coupure', 'gravite', 'info')), 'p_cle_client', 'd230-pneu-1'))))::text, true);
SELECT ok(current_setting('t.s4')::jsonb -> 0 ->> 'accuse' IN ('refuse', 'a_arbitrer'),
          'inspection d''un pneu inconnu : accuse de refus ou d''arbitrage, lot traite');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
