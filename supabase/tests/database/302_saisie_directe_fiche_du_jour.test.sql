-- Test D-263 (migration 20270116090000) : rattachement automatique a la fiche
-- du jour. Plein : fiche FC de la cuve, du jour d'operation et du poste ; un
-- second plein reprend la meme fiche (retour en saisie journalise, nouvelle
-- soumission, version changee : un valideur sur l'ancienne version recoit
-- 40001) ; poste deduit de l'heure ; poste de nuit apres minuit rattache a la
-- veille ; fiche papier, fiche validee ou renvoyee a corriger jamais melangees.
-- Pointage : une fiche FP par engin et par poste, un seul pointage ; poste
-- ouvert repris (site, date, poste). Jeu isole (annee 2001), annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(20);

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


INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-d263-0000000000f1', '2001-06-10', '00000000-0000-4000-d263-0000000000e1', '00000000-0000-4000-d263-0000000000a1', 'ouvert');

-- 1. Deux pleins du meme poste sur la meme cuve : une fiche -------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.a', public.saisir_plein_terrain('d263-jour-plein-1', '00000000-0000-4000-d263-0000000000b1', 100, 2000,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 08:00+00', NULL, 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT is((SELECT shift_id FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  '00000000-0000-4000-d263-0000000000e1'::uuid, 'poste deduit de l''heure du plein (08:00 : poste de jour)');
SELECT is((SELECT poste_id FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  '00000000-0000-4000-d263-0000000000f1'::uuid, 'poste ouvert du site et du jour rattache a la fiche');
SELECT set_config('t.version', (SELECT version::text FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid), true);

SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000002');
SET LOCAL ROLE authenticated;
SELECT set_config('t.b', public.saisir_plein_terrain('d263-jour-plein-2', '00000000-0000-4000-d263-0000000000b1', 50, 2100,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 11:00+00', NULL, 'Chauffeur', true)::text, true);
RESET ROLE;
SELECT is(current_setting('t.b')::jsonb ->> 'fiche_id', current_setting('t.a')::jsonb ->> 'fiche_id',
  'second plein du poste : meme fiche du jour');
SELECT is((current_setting('t.b')::jsonb ->> 'rang')::integer, 2, 'second plein : ligne 2');
SELECT ok((SELECT etat = 'a_controler' AND version > current_setting('t.version')::integer
             FROM public.fiches_terrain WHERE id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid),
  'fiche de nouveau soumise au controle, version changee');
SELECT is((SELECT count(*)::integer FROM public.fiches_journal WHERE fiche_id = (current_setting('t.a')::jsonb ->> 'fiche_id')::uuid
             AND action = 'reprise_saisie_directe'), 2,
  'retour en saisie journalise (a controler, a corriger, saisie en cours)');
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok(format($$SELECT public.valider_fiche(%L, 'vu', %s)$$, current_setting('t.a')::jsonb ->> 'fiche_id', current_setting('t.version')),
  '40001', NULL, 'valideur sur l''ancienne version (avant le second plein) : 40001, recharger');
RESET ROLE;

-- 2. Poste de nuit : apres minuit, fiche de la veille ------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.n1', public.saisir_plein_terrain('d263-nuit-plein-1', '00000000-0000-4000-d263-0000000000b1', 40, 2200,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 20:00+00')::text, true);
SELECT set_config('t.n2', public.saisir_plein_terrain('d263-nuit-plein-2', '00000000-0000-4000-d263-0000000000b1', 30, 2300,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-11 02:00+00')::text, true);
RESET ROLE;
SELECT ok((SELECT shift_id = '00000000-0000-4000-d263-0000000000e2' AND date_fiche = '2001-06-10'
             FROM public.fiches_terrain WHERE id = (current_setting('t.n1')::jsonb ->> 'fiche_id')::uuid)
          AND current_setting('t.n1')::jsonb ->> 'fiche_id' <> current_setting('t.a')::jsonb ->> 'fiche_id',
  'plein de 20:00 : fiche du poste de nuit, distincte de celle du jour');
SELECT is(current_setting('t.n2')::jsonb ->> 'fiche_id', current_setting('t.n1')::jsonb ->> 'fiche_id',
  'plein de 02:00 le lendemain : meme poste de nuit, date d''operation de la veille');
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.saisir_plein_terrain('d263-hors-poste-1', '00000000-0000-4000-d263-0000000000b1', 30, 2400,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 10:00+00', '00000000-0000-4000-d263-0000000000e2')$$, '22023', NULL,
  'heure hors du poste choisi : refus');

-- 3. Fiche papier, fiche validee, fiche renvoyee a corriger -----------------------------------------
SELECT public.creer_fiche('carburant', '2001-06-12', '00000000-0000-4000-d263-0000000000a1', '00000000-0000-4000-d263-0000000000e1',
  NULL, NULL, '00000000-0000-4000-d263-0000000000c1');
SELECT throws_like($$SELECT public.saisir_plein_terrain('d263-papier-01', '00000000-0000-4000-d263-0000000000b1', 30, 2500,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-12 09:00+00', '00000000-0000-4000-d263-0000000000e1')$$,
  'Fiche papier % ouverte pour la cuve %', 'fiche papier ouverte pour la cuve et le poste : jamais melangee, refus');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.a')::jsonb ->> 'fiche_id')::uuid, 'Pleins du poste verifies'), 'validee',
  'fiche du jour validee par une autre personne');
SELECT lives_ok(format($$SELECT public.renvoyer_fiche_correction(%L, 'Compteur a verifier')$$, current_setting('t.n1')::jsonb ->> 'fiche_id'),
  'fiche du poste de nuit renvoyee a corriger');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_like($$SELECT public.saisir_plein_terrain('d263-apres-valid', '00000000-0000-4000-d263-0000000000b1', 30, 2600,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-10 15:00+00')$$, 'Fiche % du poste deja validee%',
  'fiche du poste deja validee : refus explicite');
SELECT throws_like($$SELECT public.saisir_plein_terrain('d263-a-corriger', '00000000-0000-4000-d263-0000000000b1', 30, 2600,
  '00000000-0000-4000-d263-0000000000c1', '2001-06-11 03:00+00')$$, 'Fiche % renvoyee a corriger%',
  'fiche renvoyee a corriger : la correction passe avant un nouveau plein');

-- 4. Pointage : une fiche par engin et par poste ---------------------------------------------------
SELECT set_config('t.p1', public.saisir_pointage_terrain('d263-jour-point-1', '00000000-0000-4000-d263-0000000000b2', 500, 508, NULL,
  '[]'::jsonb, NULL, '00000000-0000-4000-d263-0000000000f1')::text, true);
SELECT ok((SELECT site_id = '00000000-0000-4000-d263-0000000000a1' AND shift_id = '00000000-0000-4000-d263-0000000000e1'
                  AND date_fiche = '2001-06-10' AND poste_id = '00000000-0000-4000-d263-0000000000f1'
             FROM public.fiches_terrain WHERE id = (current_setting('t.p1')::jsonb ->> 'fiche_id')::uuid),
  'pointage : site, date et poste repris du poste ouvert');
SELECT throws_like($$SELECT public.saisir_pointage_terrain('d263-jour-point-2', '00000000-0000-4000-d263-0000000000b2', 508, 510, NULL,
  '[]'::jsonb, NULL, '00000000-0000-4000-d263-0000000000f1')$$, 'Engin % deja pointe pour ce poste%',
  'second pointage du meme engin et du meme poste : refus (correction par la fiche)');
SELECT lives_ok($$SELECT public.saisir_pointage_terrain('d263-nuit-point-1', '00000000-0000-4000-d263-0000000000b2', 508, 515, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e2', '2001-06-10')$$,
  'meme engin, poste de nuit : autre fiche');
SELECT public.creer_fiche('pointage_engins', '2001-06-12', '00000000-0000-4000-d263-0000000000a1', '00000000-0000-4000-d263-0000000000e1',
  '00000000-0000-4000-d263-0000000000b2');
SELECT throws_like($$SELECT public.saisir_pointage_terrain('d263-papier-pt1', '00000000-0000-4000-d263-0000000000b2', 600, 608, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-12')$$,
  'Fiche de pointage papier % ouverte%', 'fiche FP papier ouverte pour l''engin et le poste : refus');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE type = 'pointage_engins' AND vehicle_id = '00000000-0000-4000-d263-0000000000b2'
             AND saisie_directe), 2, 'deux fiches FP directes : une par poste');

SELECT * FROM finish();
ROLLBACK;
