-- Test D-263 (migration 20270116090000) : idempotence des saisies directes
-- par cle client (meme mecanisme que D-241, cles_client_terrain). Une saisie
-- rejouee avec la meme cle rend le meme resultat sans seconde ligne ni seconde
-- fiche, en appel direct comme par la porte hors ligne sous un NOUVEAU
-- client_id (reponse perdue puis remise en file) ; cle absente refusee ; cle
-- reutilisee pour une autre operation refusee (23505). Jeu isole, annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(15);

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


-- 1. Appel direct rejoue ------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.r1', public.saisir_plein_terrain('d263-idem-plein-1', '00000000-0000-4000-d263-0000000000b1', 80, 1200,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')::text, true);
SELECT set_config('t.r2', public.saisir_plein_terrain('d263-idem-plein-1', '00000000-0000-4000-d263-0000000000b1', 80, 1200,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')::text, true);
SELECT is(current_setting('t.r2')::jsonb ->> 'ligne_id', current_setting('t.r1')::jsonb ->> 'ligne_id',
  'plein rejoue avec la meme cle : meme ligne rendue');
SELECT ok((current_setting('t.r2')::jsonb ->> 'rejouee')::boolean AND NOT (current_setting('t.r1')::jsonb ->> 'rejouee')::boolean,
  'la reponse dit que la saisie etait deja enregistree');
-- Meme cle, autres valeurs : la cle l'emporte, rien n'est reecrit.
SELECT is(public.saisir_plein_terrain('d263-idem-plein-1', '00000000-0000-4000-d263-0000000000b1', 999, 1300,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:30+00', '00000000-0000-4000-d263-0000000000e1') ->> 'ligne_id',
  current_setting('t.r1')::jsonb ->> 'ligne_id', 'meme cle renvoyee avec d''autres valeurs : resultat archive, aucune reecriture');
SELECT throws_ok($$SELECT public.saisir_plein_terrain(NULL, '00000000-0000-4000-d263-0000000000b1', 80, 1200,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL,
  'plein sans cle client refuse');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('court', '00000000-0000-4000-d263-0000000000b1', 80, 1200,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL,
  'cle client trop courte refusee');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-idem-plein-1', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')$$, '23505', NULL,
  'cle d''un plein reutilisee pour un pointage : refusee');

SELECT set_config('t.q1', public.saisir_pointage_terrain('d263-idem-point-1', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
SELECT is(public.saisir_pointage_terrain('d263-idem-point-1', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10') ->> 'ligne_id',
  current_setting('t.q1')::jsonb ->> 'ligne_id', 'pointage rejoue : meme ligne, et non un refus « engin deja pointe »');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.fiches_carburant_lignes l JOIN public.fiches_terrain f ON f.id = l.fiche_id
            WHERE f.stockage_id = '00000000-0000-4000-d263-0000000000c1' AND f.date_fiche = '2001-06-10'), 1,
  'une seule ligne de plein malgre trois envois');
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE type = 'pointage_engins' AND vehicle_id = '00000000-0000-4000-d263-0000000000b2'),
  1, 'une seule fiche de pointage malgre deux envois');
SELECT is((SELECT count(*)::integer FROM public.cles_client_terrain WHERE auteur = '00000000-0000-4000-d263-000000000001'
             AND fonction IN ('saisir_plein_terrain', 'saisir_pointage_terrain')), 2, 'deux cles archivees, une par saisie');

-- 2. Par la porte hors ligne : renvoi sous un nouveau client_id ----------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.lot', jsonb_build_array(
  jsonb_build_object('client_id', 'd263-porte-plein-a', 'fonction', 'saisir_plein_terrain', 'capture_le', '2001-06-10 10:00+00',
    'args', jsonb_build_object('p_cle_client', 'd263-cle-porte-01', 'p_vehicle_id', '00000000-0000-4000-d263-0000000000b1',
      'p_litres', 60, 'p_compteur', 1250, 'p_stockage_id', '00000000-0000-4000-d263-0000000000c1',
      'p_heure', '2001-06-10 10:00+00', 'p_shift_id', '00000000-0000-4000-d263-0000000000e1')))::text, true);
SELECT set_config('t.s1', public.synchroniser_saisies_mobile(current_setting('t.lot')::jsonb)::text, true);
SELECT is(current_setting('t.s1')::jsonb -> 0 ->> 'accuse', 'accepte', 'plein accepte par la porte des comptes');
SELECT set_config('t.s2', public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 'd263-porte-plein-b', 'fonction', 'saisir_plein_terrain', 'capture_le', '2001-06-10 10:00+00',
    'args', current_setting('t.lot')::jsonb -> 0 -> 'args')))::text, true);
SELECT is(current_setting('t.s2')::jsonb -> 0 ->> 'accuse', 'accepte', 'meme plein renvoye sous un autre client_id : accepte sans rejouer');
SELECT is(current_setting('t.s2')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'ligne_id',
          current_setting('t.s1')::jsonb -> 0 -> 'resultat' -> 'valeur' ->> 'ligne_id', 'meme ligne rendue par la porte');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.fiches_carburant_lignes l JOIN public.fiches_terrain f ON f.id = l.fiche_id
            WHERE f.stockage_id = '00000000-0000-4000-d263-0000000000c1' AND f.date_fiche = '2001-06-10'), 2,
  'deux pleins distincts sur la fiche du jour, aucun doublon');
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE type = 'carburant' AND stockage_id = '00000000-0000-4000-d263-0000000000c1'),
  1, 'une seule fiche du jour pour la cuve et le poste');

SELECT * FROM finish();
ROLLBACK;
