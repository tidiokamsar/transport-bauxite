-- Test D-263 (migration 20270116090000) : refus metier et signalements des
-- saisies directes. Valeur impossible refusee en 22023 (NaN, Infinity,
-- negative, litres nuls, heure future, cuve ou engin absent, index absents ou
-- incoherents, arret sans motif) ; une saisie refusee ne cree aucune fiche et
-- ne consomme aucun numero (numerotation continue) ; compteur inferieur au
-- precedent et plein sur engin immobilise : signales, enregistres, jamais
-- bloques ni corriges. Jeu isole (annee 2001), annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(25);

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


UPDATE public.stockages_carburant SET actif = true WHERE id = '00000000-0000-4000-d263-0000000000c1';
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, actif) VALUES
  ('00000000-0000-4000-d263-0000000000c3', 'TEST-D263-C3', 'Cuve hors service D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 1000, false);

-- 1. Plein : valeurs impossibles -----------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-nan-1', '00000000-0000-4000-d263-0000000000b1', 'NaN'::numeric, 100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'litres NaN refuses');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-inf-1', '00000000-0000-4000-d263-0000000000b1', 50, 'Infinity'::numeric,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'compteur infini refuse');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-zero1', '00000000-0000-4000-d263-0000000000b1', 0, 100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'zero litre refuse');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-neg-1', '00000000-0000-4000-d263-0000000000b1', 50, -1,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'compteur negatif refuse');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-cpt-1', '00000000-0000-4000-d263-0000000000b1', 50, NULL,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL,
  'compteur absent refuse (jamais estime)');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-fut-1', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  '00000000-0000-4000-d263-0000000000c1', now() + interval '1 day')$$, '22023', NULL, 'heure du plein dans le futur refusee');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-cuv-1', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  NULL, '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'plein sans cuve refuse');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-cuv-2', '00000000-0000-4000-d263-0000000000b1', 50, 100,
  '00000000-0000-4000-d263-0000000000c3', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'cuve inactive refusee');
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-refus-eng-1', gen_random_uuid(), 50, 100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$, '22023', NULL, 'engin inconnu refuse');

-- 2. Pointage : valeurs impossibles --------------------------------------------------------------------
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-pnan', '00000000-0000-4000-d263-0000000000b2', 'NaN'::numeric, 10, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$, '22023', NULL, 'index NaN refuse');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-pidx', '00000000-0000-4000-d263-0000000000b2', NULL, NULL, 8,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$, '22023', NULL,
  'pointage sans index de l''horametre refuse (la fiche ne se validerait pas)');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-pinv', '00000000-0000-4000-d263-0000000000b2', 20, 10, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$, '22023', NULL,
  'index de fin inferieur au debut refuse');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-phpx', '00000000-0000-4000-d263-0000000000b2', 10, 18, 9,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$, '22023', NULL,
  'heures productives superieures aux heures moteur refusees');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-parr', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[{"debut": "09:00", "fin": "10:00"}]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$,
  '22023', NULL, 'arret sans motif refuse');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-psit', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, NULL, NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')$$, '22023', NULL,
  'pointage sans site ni poste refuse (le site de l''engin n''est jamais repris)');
SELECT throws_ok($$SELECT public.saisir_pointage_terrain('d263-refus-pfut', '00000000-0000-4000-d263-0000000000b2', 10, 18, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', current_date + 2)$$, '22023', NULL,
  'date du poste dans le futur refusee');
RESET ROLE;

-- 3. Une saisie refusee ne consomme aucun numero --------------------------------------------------------
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE date_fiche = '2001-06-13'), 0,
  'aucune fiche creee par les saisies refusees');
SELECT is((SELECT count(*)::integer FROM public.cles_client_terrain WHERE cle LIKE 'd263-refus-%'), 0, 'aucune cle archivee pour un refus');
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.ok1', public.saisir_plein_terrain('d263-accepte-001', '00000000-0000-4000-d263-0000000000b1', 50, 50000,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 09:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
SELECT set_config('t.ok2', public.saisir_pointage_terrain('d263-accepte-002', '00000000-0000-4000-d263-0000000000b2', 2000, 2008, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-13')::text, true);
RESET ROLE;
SELECT is(current_setting('t.ok1')::jsonb ->> 'numero', 'FC-010613-001', 'premier plein accepte : premier numero FC du jour, sans trou');
SELECT is(current_setting('t.ok2')::jsonb ->> 'numero', 'FP-010613-001', 'premier pointage accepte : premier numero FP du jour, sans trou');

-- 4. Signalements : enregistres, jamais bloques ------------------------------------------------------
-- Pointage valide anterieur de la chargeuse (index de fin 2100), pose hors session.
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, etat, vehicle_id) VALUES
  ('00000000-0000-4000-d263-0000000000f9', 'FP-T263-ANT', 'pointage_engins', '2001-06-12', '00000000-0000-4000-d263-0000000000a1', 'validee',
   '00000000-0000-4000-d263-0000000000b2');
INSERT INTO public.pointages_engins (fiche_id, vehicle_id, index_debut, index_fin) VALUES
  ('00000000-0000-4000-d263-0000000000f9', '00000000-0000-4000-d263-0000000000b2', 2050, 2100);
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.recul', public.saisir_plein_terrain('d263-recul-0001', '00000000-0000-4000-d263-0000000000b1', 40, 49000,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 11:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT ok(current_setting('t.recul')::jsonb -> 'signalements' @> '[{"code": "compteur_recul"}]'
          AND current_setting('t.recul')::jsonb ->> 'etat' = 'a_valider',
  'compteur inferieur au precedent : plein enregistre, signale');
SELECT is((SELECT compteur_km FROM public.fiches_carburant_lignes WHERE id = (current_setting('t.recul')::jsonb ->> 'ligne_id')::uuid),
  49000::numeric, 'compteur garde tel que saisi, jamais corrige');
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description)
VALUES ('00000000-0000-4000-d263-0000000000b1', '2001-06-13 11:30+00', 'panne', 'exploitant', 'Panne de test D263');
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.immo', public.saisir_plein_terrain('d263-immobil-01', '00000000-0000-4000-d263-0000000000b1', 20, 50100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-13 12:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
SELECT set_config('t.hreg', public.saisir_pointage_terrain('d263-horam-reg1', '00000000-0000-4000-d263-0000000000b2', 1990, 1995, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e2', '2001-06-13')::text, true);
RESET ROLE;
SELECT ok(current_setting('t.immo')::jsonb -> 'signalements' @> '[{"code": "engin_immobilise"}]'
          AND current_setting('t.immo')::jsonb ->> 'etat' = 'a_valider',
  'plein sur engin immobilise : enregistre, signale');
SELECT ok(current_setting('t.hreg')::jsonb -> 'signalements' @> '[{"code": "horametre_regression"}]',
  'pointage dont l''index de debut recule : signale (ecart du controle)');
SELECT ok(EXISTS (SELECT 1 FROM public.fiches_ecarts e JOIN public.fiches_terrain f ON f.id = e.fiche_id
                   WHERE f.id = (current_setting('t.immo')::jsonb ->> 'fiche_id')::uuid AND e.controle_no = f.controle_no
                     AND e.code = 'engin_immobilise'),
  'signalement conserve parmi les ecarts du controle de la fiche, pour le valideur');

SELECT * FROM finish();
ROLLBACK;
