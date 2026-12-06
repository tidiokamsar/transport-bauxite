-- Tests (D-233) : carburant par QR camion, compteur exige a chaque
-- distribution (migration 20261231110000_carburant_compteur) : garde
-- serveur sur les deux voies actuelles (saisir_ligne_carburant, file hors
-- ligne ; saisir_fiche_carburant, fiche FC au gabarit unique), unite selon
-- l'engin, compteur jamais efface, recul signale comme ecart sans
-- correction, lecture du dernier compteur connu. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(25);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-8244-000000000001', 'pompiste.d233@exemple.invalid'),
  ('00000000-0000-4000-8244-000000000002', 'sans.carburant.d233@exemple.invalid');
-- D-275 (matrice confirmee le 2026-12-06) : le charge de contrats n'ecrit plus
-- le carburant ; le pompiste est un logisticien (magasin et carburant).
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-8244-000000000001', 'logistician', 'Pompiste D-233', 'active'),

  ('00000000-0000-4000-8244-000000000002', 'driver', 'Sans carburant D-233', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-8244-000000000002', 'fuel', 'aucun');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-8244-0000000000a1', 'Mine D-233', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status) VALUES
  ('00000000-0000-4000-8244-0000000000b1', 'TEST-D233-1', 'Test', 40, 'tipper', 'active'),
  ('00000000-0000-4000-8244-0000000000e1', 'TEST-D233-CHG', 'Test', 10, 'loader', 'active');
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-8244-0000000000d1', 'TEST-CUVE-D233-1', 'Cuve D-233 1', 'cuve_fixe', '00000000-0000-4000-8244-0000000000a1', 20000),
  ('00000000-0000-4000-8244-0000000000d2', 'TEST-CUVE-D233-2', 'Cuve D-233 2', 'cuve_fixe', '00000000-0000-4000-8244-0000000000a1', 20000);

-- 1. Structure ------------------------------------------------------------------
SELECT has_trigger('public', 'fiches_carburant_lignes', 'fiches_carburant_lignes_garde_compteur', 'garde du compteur posee');
SELECT has_function('public', 'dernier_compteur_engin', ARRAY['uuid', 'timestamp with time zone'], 'lecture du dernier compteur');
SELECT ok(NOT has_function_privilege('anon', 'public.dernier_compteur_engin(uuid, timestamptz)', 'EXECUTE'), 'anon sans acces');

-- 2. Voie hors ligne : saisir_ligne_carburant -----------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8244-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fc AS SELECT public.creer_fiche('carburant', current_date, '00000000-0000-4000-8244-0000000000a1', NULL, NULL, NULL,
  '00000000-0000-4000-8244-0000000000d1', NULL, NULL, 'Pompiste D-233') AS id;
SELECT lives_ok($$SELECT public.enregistrer_impression_fiches(ARRAY[(SELECT id FROM fc)]),
  public.remettre_fiches(ARRAY[(SELECT id FROM fc)], 'Pompiste D-233', NULL, now() - interval '1 hour'),
  public.enregistrer_retour_fiches('Pompiste D-233', jsonb_build_array(jsonb_build_object('fiche_id', (SELECT id FROM fc))))$$,
  'FC imprimee, remise, retournee');
SELECT throws_like($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 300, 'distribue_le', now() - interval '30 minutes'))$$,
  '%compteur kilometrique de l''engin TEST-D233-1 requis%', 'camion sans compteur refuse (message clair)');
SELECT throws_like($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 300, 'distribue_le', now() - interval '30 minutes', 'horametre', 12))$$,
  '%compteur kilometrique%', 'camion avec horametre seul refuse : unite du camion = km');
SELECT throws_like($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 300, 'distribue_le', now() - interval '30 minutes', 'compteur_km', -5))$$,
  '%negatif%', 'compteur negatif refuse');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 2, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000e1', 'litres', 120, 'distribue_le', now() - interval '25 minutes', 'compteur_km', 1012))$$,
  '22023', NULL, 'chargeuse sans horametre refusee (code 22023, arbitrage de la file)');
CREATE TEMP TABLE l1 AS SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 300, 'distribue_le', now() - interval '30 minutes', 'compteur_km', 84000)) AS id;
SELECT is((SELECT compteur_km FROM public.fiches_carburant_lignes WHERE id = (SELECT id FROM l1)), 84000::numeric, 'camion avec compteur km accepte');
SELECT lives_ok($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 2, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000e1', 'litres', 120, 'distribue_le', now() - interval '25 minutes', 'horametre', 1012))$$,
  'chargeuse avec horametre acceptee');
SELECT throws_like($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 310, 'distribue_le', now() - interval '30 minutes'), 'Litres mal lus')$$,
  '%compteur kilometrique%', 'un compteur releve ne s''efface pas a la correction');
SELECT lives_ok($$SELECT public.saisir_ligne_carburant((SELECT id FROM fc), 1, jsonb_build_object(
  'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', 310, 'distribue_le', now() - interval '30 minutes', 'compteur_km', 84000), 'Litres mal lus')$$,
  'correction motivee avec compteur acceptee');

-- 3. Dernier compteur connu ----------------------------------------------------
SELECT is((public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000b1') ->> 'valeur')::numeric, 84000::numeric, 'dernier compteur du camion');
SELECT is(public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000b1') ->> 'unite', 'km', 'unite km du camion');
SELECT is(public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000e1') ->> 'unite', 'heures', 'unite heures de la chargeuse');
SELECT is((public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000e1') ->> 'valeur')::numeric, 1012::numeric, 'dernier horametre de la chargeuse');
SELECT ok(public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000b1', now() - interval '2 hours') -> 'valeur' = 'null'::jsonb,
  'aucun releve avant : valeur nulle, jamais zero');
RESET ROLE;

-- 4. Voie web : saisir_fiche_carburant (gabarit unique) -------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8244-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE fc2 AS SELECT public.creer_fiche('carburant', current_date, '00000000-0000-4000-8244-0000000000a1', NULL, NULL, NULL,
  '00000000-0000-4000-8244-0000000000d2', NULL, NULL, 'Pompiste D-233') AS id;
SELECT lives_ok($$SELECT public.enregistrer_impression_fiches(ARRAY[(SELECT id FROM fc2)])$$, 'seconde FC imprimee');
SELECT throws_like($$SELECT public.saisir_fiche_carburant((SELECT id FROM fc2), '{}'::jsonb, jsonb_build_array(jsonb_build_object(
  'rang', 1, 'heure', now() - interval '10 minutes', 'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', '200')))$$,
  '%Ligne 1 : compteur kilometrique de l''engin TEST-D233-1 requis%', 'fiche FC : camion scanne sans compteur refuse');
SELECT throws_like($$SELECT public.saisir_fiche_carburant((SELECT id FROM fc2), '{}'::jsonb, jsonb_build_array(jsonb_build_object(
  'rang', 1, 'heure', now() - interval '10 minutes', 'engin', 'INCONNU-D233', 'litres', '200')))$$,
  '%compteur kilometrique de l''engin INCONNU-D233 requis%', 'fiche FC : engin inconnu sans compteur refuse');
SELECT is((SELECT etat FROM public.fiches_terrain WHERE id = (SELECT id FROM fc2)), 'imprimee', 'refus sans effet : fiche inchangee');
SELECT lives_ok($$SELECT public.saisir_fiche_carburant((SELECT id FROM fc2), '{}'::jsonb, jsonb_build_array(jsonb_build_object(
  'rang', 1, 'heure', now() - interval '10 minutes', 'vehicle_id', '00000000-0000-4000-8244-0000000000b1', 'litres', '200', 'compteur', '83000')))$$,
  'fiche FC : compteur inferieur au precedent accepte (jamais refuse)');
SELECT is((SELECT compteur_km FROM public.fiches_carburant_lignes WHERE fiche_id = (SELECT id FROM fc2) AND rang = 1), 83000::numeric,
  'compteur garde tel que lu, jamais corrige');
SELECT ok(EXISTS (SELECT 1 FROM public.v_fiches_ecarts_courants WHERE fiche_id = (SELECT id FROM fc2) AND code = 'compteur_recul'),
  'recul signale comme ecart au controle');
RESET ROLE;

-- 5. Perimetre -----------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-8244-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.dernier_compteur_engin('00000000-0000-4000-8244-0000000000b1')$$, '42501', NULL,
  'sans lecture du module carburant : refus');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
