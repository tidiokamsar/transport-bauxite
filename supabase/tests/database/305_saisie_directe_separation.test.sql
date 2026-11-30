-- Test D-263 (migration 20270116090000) : separation des taches PAR LIGNE.
-- Une fiche du jour portant des pleins de deux auteurs : la validation est
-- refusee a chacun d'eux (pas seulement au dernier qui a clos la saisie,
-- saisie_par), acceptee pour une troisieme personne ; la garde par ligne
-- refuse aussi un auteur de ligne absent du journal. Pointage : l'auteur ne
-- valide pas. Mon travail ne propose la fiche qu'aux autres. Jeu isole, annule.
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


-- 1. Deux auteurs sur la meme fiche ------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.a', public.saisir_plein_terrain('d263-sep-plein-a', '00000000-0000-4000-d263-0000000000b1', 100, 3000,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 08:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000002');
SET LOCAL ROLE authenticated;
SELECT set_config('t.b', public.saisir_plein_terrain('d263-sep-plein-b', '00000000-0000-4000-d263-0000000000b1', 60, 3100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 12:00+00', '00000000-0000-4000-d263-0000000000e1', 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT is(current_setting('t.b')::jsonb ->> 'fiche_id', current_setting('t.a')::jsonb ->> 'fiche_id', 'deux auteurs, une seule fiche du jour');
SELECT is((SELECT saisie_par FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  '00000000-0000-4000-d263-000000000002'::uuid, 'la saisie a ete close en dernier par le second auteur (saisie_par)');

SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_like(format($$SELECT public.valider_fiche(%L, 'vu')$$, current_setting('t.a')::jsonb ->> 'fiche_id'),
  'separation_violee%', 'premier auteur (qui n''est pas saisie_par) : validation refusee');
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v WHERE v.objet_id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  0, 'premier auteur : la fiche ne lui est pas proposee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_like(format($$SELECT public.valider_fiche(%L, 'vu')$$, current_setting('t.a')::jsonb ->> 'fiche_id'),
  'separation_violee%', 'second auteur : validation refusee');
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v WHERE v.objet_id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  0, 'second auteur : la fiche ne lui est pas proposee');
RESET ROLE;
SELECT is((SELECT etat FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid), 'a_controler',
  'fiche toujours a valider apres les deux refus');

-- 2. Garde par ligne : auteur d'une ligne absent du journal ---------------------------------------------
-- Ligne posee hors session au nom du valideur pressenti (aucune entree de journal a son nom).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_carburant_lignes (fiche_id, rang, vehicle_id, stockage_id, distribue_le, litres, compteur_km,
  destinataire_confirme, origine, gabarit_version, saisi_par)
VALUES ((current_setting('t.a')::jsonb ->> 'fiche_id')::uuid, 3, '00000000-0000-4000-d263-0000000000b1', '00000000-0000-4000-d263-0000000000c1',
  '2001-06-10 13:00+00', 10, 3200, true, 'cycle', 3, '00000000-0000-4000-d263-000000000003');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.fiches_journal WHERE fiche_id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid
                        AND auteur = '00000000-0000-4000-d263-000000000003'),
  'le valideur pressenti n''apparait pas au journal de la fiche');
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_like(format($$SELECT public.valider_fiche(%L, 'vu')$$, current_setting('t.a')::jsonb ->> 'fiche_id'),
  'separation_violee : la ligne 3 %', 'auteur d''une ligne : validation refusee par la garde par ligne, meme absent du journal');
RESET ROLE;

-- 3. Une troisieme personne valide une fiche dont elle n'a saisi aucune ligne --------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.c', public.saisir_plein_terrain('d263-sep-plein-c', '00000000-0000-4000-d263-0000000000b1', 70, 3300,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 20:00+00', NULL, 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000002');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.saisir_plein_terrain('d263-sep-plein-d', '00000000-0000-4000-d263-0000000000b1', 30, 3400,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 22:00+00', NULL, 'Chauffeur', true)$$, 'second auteur sur la fiche de nuit');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.mes_validations() v WHERE v.objet_id = (current_setting('t.c')::jsonb ->> 'fiche_id')::uuid),
  1, 'troisieme personne : la fiche lui est proposee dans Mon travail');
SELECT is(public.valider_fiche((current_setting('t.c')::jsonb ->> 'fiche_id')::uuid, 'Pleins de nuit verifies'), 'validee',
  'troisieme personne : validation acceptee');
RESET ROLE;

-- 4. Pointage : l'auteur ne valide pas ------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000002');
SET LOCAL ROLE authenticated;
SELECT set_config('t.q', public.saisir_pointage_terrain('d263-sep-point-1', '00000000-0000-4000-d263-0000000000b2', 100, 108, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
SELECT throws_like(format($$SELECT public.valider_fiche(%L, 'vu')$$, current_setting('t.q')::jsonb ->> 'fiche_id'),
  'separation_violee%', 'pointeur : validation de son propre pointage refusee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.q')::jsonb ->> 'fiche_id')::uuid, 'Pointage verifie'), 'validee',
  'pointage valide par une autre personne');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
