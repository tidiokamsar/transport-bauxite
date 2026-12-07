-- Tests R3 du recentrage (D-280, migration 20270119100000_r3_fenetre_poste_recommandations),
-- etape 3 : fenetre du poste au lieu de la date calendaire. Un voyage planifie hier pour
-- un shift qui traverse minuit n'est pas un voyage passe tant que la fenetre du shift est
-- ouverte : les gardes (blocage HSE, chauffeur inapte) s'y appliquent encore. Les shifts
-- de test ont des heures fixes choisies pour rester deterministes a toute heure.
-- Jeu isole ; fuseau UTC (Conakry = UTC) ; tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.fiche_pp(p_driver text, p_jour date, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', p_jour, 'shift_id', '00000000-0000-4000-9000-000000328e01',
    'effectue_le', (p_jour::timestamp + time '01:00') AT TIME ZONE 'Africa/Conakry',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

SELECT plan(13);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000328a01', 'Site R3 fenetre (test)', 'mine');
-- Revue R3 : heures FIXES, deterministes a toute heure du rejeu.
-- Shift de 24 h traversant minuit (23:59:59 -> 23:59:59) : la fenetre du
-- voyage d'hier [hier 23:59:59, aujourd'hui 23:59:59] est toujours ouverte.
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000328e01', 'test_nuit_ouverte', 'Nuit ouverte R3', '23:59:59', '23:59:59', 328),
-- Shift traversant minuit qui finit a minuit (00:00:01 -> 00:00:00) : la
-- fenetre du voyage d'hier [hier 00:00:01, aujourd'hui 00:00] est toujours fermee.
  ('00000000-0000-4000-9000-000000328e02', 'test_nuit_fermee', 'Nuit fermee R3', '00:00:01', '00:00:00', 329);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000328b01', 'TEST-FN-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000328a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000328c01', 'dispatch.fn.r3@exemple.invalid'),
  ('00000000-0000-4000-9000-000000328c02', 'hse.fn.r3@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000328c01', 'operations_manager', 'Dispatch R3 fenetre (test)', 'active', '00000000-0000-4000-9000-000000328a01'),
  ('00000000-0000-4000-9000-000000328c02', 'operations_manager', 'Agent HSE R3 fenetre (test)', 'active', '00000000-0000-4000-9000-000000328a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000328c01', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000328c01', 'planning', 'ecriture'),
  ('00000000-0000-4000-9000-000000328c02', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000328c02', 'trips', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000328d01', 'Chauffeur R3 fenetre', 'TEST-FN-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000328a01');

-- 1-4. La fonction de fenetre : deterministe a toute heure.
SELECT is(public.voyage_actif_ou_avenir(current_date, '00000000-0000-4000-9000-000000328e01'), true,
  'voyage du jour : actif');
SELECT is(public.voyage_actif_ou_avenir(current_date + 1, '00000000-0000-4000-9000-000000328e01'), true,
  'voyage de demain : a venir');
SELECT is(public.voyage_actif_ou_avenir(current_date - 1, '00000000-0000-4000-9000-000000328e01'), true,
  'voyage d''hier, shift traversant dont la fenetre est encore ouverte : actif');
SELECT is(public.voyage_actif_ou_avenir(current_date - 1, '00000000-0000-4000-9000-000000328e02'), false,
  'voyage d''hier, shift dont la fenetre est fermee : passe');

-- 5. Inaptitude de hier (prise de poste au matin du shift de nuit d'hier).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000328c02');
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000328d01',
  current_date - 1, jsonb_build_object('decision', 'inapte', 'motif_inaptitude', 'Alcootest positif au poste de nuit')))$$,
  'inaptitude du shift de nuit d''hier enregistree');

-- 6-7. Affectation d'un voyage d'hier : la garde s'applique si la fenetre est ouverte.
-- 5-6bis. Les voyages d'hier se creent planifies (garde du cycle), sous le compte
--         systeme, puis l'affectation est jugee par les gardes au moment de l'UPDATE.
SELECT pg_temp.se_connecter(NULL);
SELECT lives_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, departure_site_id, etat)
  VALUES ('TEST-FN-T01', current_date - 1, '00000000-0000-4000-9000-000000328e01',
          '00000000-0000-4000-9000-000000328a01', 'PLANNED')$$, 'voyage T01 planifie (fenetre ouverte)');
SELECT lives_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, departure_site_id, etat)
  VALUES ('TEST-FN-T02', current_date - 1, '00000000-0000-4000-9000-000000328e02',
          '00000000-0000-4000-9000-000000328a01', 'PLANNED')$$, 'voyage T02 planifie (fenetre fermee)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000328c01');
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000328b01',
  driver_id = '00000000-0000-4000-9000-000000328d01' WHERE reference = 'TEST-FN-T01'$$,
  '22023', NULL, 'voyage d''hier en fenetre ouverte : chauffeur inapte refuse a l''affectation');

-- 8. Le meme voyage sur une fenetre fermee : un voyage passe saisi apres coup n'est pas
--    juge sur l'etat courant (le depart l'est a son heure).
SELECT lives_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000328b01',
  driver_id = '00000000-0000-4000-9000-000000328d01' WHERE reference = 'TEST-FN-T02'$$,
  'voyage d''hier en fenetre fermee : affectation acceptee (juge au depart)');

-- 9-10. controles_avant_affectation : bloquant selon la fenetre (l'aptitude d'un
--       voyage d'hier n'est lisible qu'avec le droit hse : agent HSE connecte).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000328c02');
SELECT is((SELECT c.bloquant FROM public.controles_avant_affectation(
             (SELECT id FROM public.trips WHERE reference = 'TEST-FN-T01'), '00000000-0000-4000-9000-000000328b01',
             '00000000-0000-4000-9000-000000328d01', NULL) c
           WHERE c.code = 'aptitude_hse'), true,
  'controles avant affectation : aptitude bloquante en fenetre ouverte');
SELECT is((SELECT c.bloquant FROM public.controles_avant_affectation(
             (SELECT id FROM public.trips WHERE reference = 'TEST-FN-T02'), '00000000-0000-4000-9000-000000328b01',
             '00000000-0000-4000-9000-000000328d01', NULL) c
           WHERE c.code = 'aptitude_hse'), false,
  'controles avant affectation : aptitude signalee sans bloquer en fenetre fermee');
SELECT pg_temp.se_connecter(NULL);

-- 11. statistiques_rotation lit le tonnage retenu : un releve terrain de 30 t devant un
--     accepted_tonnage de 40 t (provisoire prise avant le tonnage accepte).
SELECT lives_ok($$INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id,
                             departure_site_id, arrival_site_id, etat, accepted_tonnage)
  VALUES ('00000000-0000-4000-9000-000000328601', 'TEST-FN-T03', current_date - 3,
          '00000000-0000-4000-9000-000000328e01', '00000000-0000-4000-9000-000000328b01',
          '00000000-0000-4000-9000-000000328d01', '00000000-0000-4000-9000-000000328a01',
          '00000000-0000-4000-9000-000000328a01', 'DELIVERED', 40)$$,
  'voyage livre avec accepted_tonnage de 40 t');
SELECT is((SELECT charge_moyenne FROM public.statistiques_rotation('00000000-0000-4000-9000-000000328a01',
           '00000000-0000-4000-9000-000000328e01', current_date, 7)), 40.00,
  'statistiques_rotation : sans tonnage retenu ni provisoire, repli sur accepted_tonnage');

SELECT * FROM finish();
ROLLBACK;
