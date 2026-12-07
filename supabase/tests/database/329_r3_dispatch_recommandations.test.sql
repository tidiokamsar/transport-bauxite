-- Tests R3 du recentrage (D-280, migration 20270119100000_r3_fenetre_poste_recommandations),
-- etape 4 : le Dispatch ecarte ce que le serveur refuse deja. ressources_dispatch affiche
-- l'etat bloque_hse du camion (motif compris) et l'inapte chez les chauffeurs ;
-- recommander_affectations ecarte le camion bloque HSE (raison affichee) et ne propose
-- jamais un chauffeur inapte ; la charge moyenne des rotations lit le tonnage retenu.
-- Pattern de la fixture defaut bloquant : test 322. Jeu isole ; fuseau UTC ; tout est annule.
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
CREATE FUNCTION pg_temp.fiche_pp(p_driver text, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000329e01',
    'effectue_le', now() - interval '2 hours',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

SELECT plan(11);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000329a01', 'Site R3 dispatch (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000329e01', 'test_r3_dp', 'Shift DP R3', '06:00', '18:00', 329);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000329b01', 'TEST-DP-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000329a01'),
  ('00000000-0000-4000-9000-000000329b02', 'TEST-DP-B02', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000329a01'),
  ('00000000-0000-4000-9000-000000329b03', 'TEST-DP-L01', 'Test', 0, 'loader', 'active', '00000000-0000-4000-9000-000000329a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000329c01', 'dispatch.dp.r3@exemple.invalid'),
  ('00000000-0000-4000-9000-000000329c02', 'hse.dp.r3@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000329c01', 'operations_manager', 'Dispatch R3 DP (test)', 'active', '00000000-0000-4000-9000-000000329a01'),
  ('00000000-0000-4000-9000-000000329c02', 'operations_manager', 'Agent HSE R3 DP (test)', 'active', '00000000-0000-4000-9000-000000329a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000329c01', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000329c01', 'planning', 'ecriture'),
  ('00000000-0000-4000-9000-000000329c02', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000329c02', 'trips', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000329d01', 'Chauffeur R3 DP un', 'TEST-DP-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000329a01'),
  ('00000000-0000-4000-9000-000000329d02', 'Chauffeur R3 DP deux', 'TEST-DP-P2', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000329a01');

-- Camion B02 bloque HSE : point bloquant non conforme au controle avant depart (pattern 322).
INSERT INTO public.points_controle_depart (id, libelle, categorie, bloquant, ordre, actif) VALUES
  ('00000000-0000-4000-9000-000000329f01', 'Freins DP', 'freinage', true, 1, false);
INSERT INTO public.controles_depart (id, vehicle_id, effectue_le, resultat) VALUES
  ('00000000-0000-4000-9000-000000329901', '00000000-0000-4000-9000-000000329b02', now() - interval '1 hour', 'non_conforme');
INSERT INTO public.controles_depart_points (controle_id, point_id, libelle, bloquant, resultat, observation) VALUES
  ('00000000-0000-4000-9000-000000329901', '00000000-0000-4000-9000-000000329f01', 'Freins DP', true, 'non_conforme', 'Freins inefficaces');

-- Chauffeur D2 inapte au jour et quart du test.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000329c02');
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000329d02',
  jsonb_build_object('decision', 'inapte', 'motif_inaptitude', 'Alcootest positif constate au poste')))$$,
  'inaptitude du chauffeur DP deux enregistree');

-- 1-4. ressources_dispatch : etats affiches au Dispatch.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000329c01');
SELECT is((SELECT c->>'etat' FROM jsonb_array_elements((public.ressources_dispatch(current_date,
           '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01')->>'camions')::jsonb) c
           WHERE c->>'id' = '00000000-0000-4000-9000-000000329b02'), 'bloque_hse',
  'ressources_dispatch : camion bloque HSE affiche bloque_hse');
SELECT is((SELECT c->>'detail' FROM jsonb_array_elements((public.ressources_dispatch(current_date,
           '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01')->>'camions')::jsonb) c
           WHERE c->>'id' = '00000000-0000-4000-9000-000000329b02'), 'Bloque HSE : defaut_bloquant',
  'ressources_dispatch : motif du blocage affiche');
SELECT is((SELECT c->>'etat' FROM jsonb_array_elements((public.ressources_dispatch(current_date,
           '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01')->>'chauffeurs')::jsonb) c
           WHERE c->>'id' = '00000000-0000-4000-9000-000000329d02'), 'inapte',
  'ressources_dispatch : chauffeur inapte affiche inapte');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements((public.ressources_dispatch(current_date,
           '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01')->>'camions')::jsonb) c
           WHERE c->>'id' = '00000000-0000-4000-9000-000000329b02' AND c->>'etat' = 'disponible'), 0,
  'ressources_dispatch : le camion bloque n''est plus annonce disponible');

-- 5-7. recommander_affectations : camion bloque ecarte avec sa raison, inapte jamais propose.
--      Un voyage PLANNED du shift cree le besoin (le site d'arrivee peut etre le site lui-meme).
SELECT lives_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, departure_site_id, arrival_site_id, etat)
  VALUES ('TEST-DP-T00', current_date, '00000000-0000-4000-9000-000000329e01',
          '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329a01', 'PLANNED')$$,
  'voyage PLANNED du shift : besoin du Dispatch');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements((public.recommander_affectations(
             '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01', current_date, false)
             ->>'camions_ecartes')::jsonb) e
           WHERE e->>'camion_id' = '00000000-0000-4000-9000-000000329b02'
             AND (e->>'raison') LIKE 'Bloque HSE : %'), 1,
  'recommandations : camion bloque HSE ecarte avec sa raison');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements((public.recommander_affectations(
             '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01', current_date, false)
             ->>'recommandations')::jsonb) r
           WHERE r->>'chauffeur_id' = '00000000-0000-4000-9000-000000329d02'), 0,
  'recommandations : le chauffeur inapte n''est jamais propose');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements((public.recommander_affectations(
             '00000000-0000-4000-9000-000000329a01', '00000000-0000-4000-9000-000000329e01', current_date, false)
             ->>'recommandations')::jsonb) r
           WHERE r->>'chauffeur_id' = '00000000-0000-4000-9000-000000329d01'), 1,
  'recommandations : le chauffeur apte reste proposable');

-- 8. La charge moyenne des rotations lit le tonnage du voyage (repli accepted_tonnage
--    Le voyage livre se cree sous le compte systeme (garde du cycle).
SELECT pg_temp.se_connecter(NULL);
--    sans rapprochement ni ticket : la vue v_tonnage_voyages est consultee d'abord).
SELECT lives_ok($$INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id,
                             departure_site_id, arrival_site_id, etat, accepted_tonnage)
  VALUES ('00000000-0000-4000-9000-000000329601', 'TEST-DP-T01', current_date - 2,
          '00000000-0000-4000-9000-000000329e01', '00000000-0000-4000-9000-000000329b01',
          '00000000-0000-4000-9000-000000329d01', '00000000-0000-4000-9000-000000329a01',
          '00000000-0000-4000-9000-000000329a01', 'DELIVERED', 35)$$,
  'voyage livre avec accepted_tonnage de 35 t');
SELECT is((SELECT charge_moyenne FROM public.statistiques_rotation('00000000-0000-4000-9000-000000329a01',
           '00000000-0000-4000-9000-000000329e01', current_date, 7)), 35.00,
  'statistiques_rotation : tonnage retenu ou provisoire pris avant accepted_tonnage');

SELECT * FROM finish();
ROLLBACK;
