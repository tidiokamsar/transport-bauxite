-- Tests de la contre-revue de securite R2 du 2026-12-07 (migration
-- 20270118110000_r2_contre_revues) : une correction de prise de poste
-- ne peut pas antidater la ligne qu'elle remplace (constat 1, majeur).
-- Scenario : inapte a T-2h ; correction « apte » antidatee avant T-2h
-- refusee ; correction posterieure acceptee ; depart antidate dans la
-- fenetre ou l'inaptitude tenait encore refuse. Jeu isole, fuseau UTC,
-- tout est annule.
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
CREATE FUNCTION pg_temp.fiche(p_driver text, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000326e01',
    'effectue_le', now() - interval '2 hours',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

SELECT plan(16);

SELECT pg_temp.se_connecter(NULL);
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000326a01', 'Site R2 contre-revues (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000326e01', 'test_cr_r2', 'Jour CR R2', '06:00', '18:00', 326);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000326b01', 'TEST-CR-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000326a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000326c01', 'hse.a.cr@exemple.invalid'),
  ('00000000-0000-4000-9000-000000326c02', 'hse.b.cr@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000326c01', 'operations_manager', 'Agent HSE A CR (test)', 'active', '00000000-0000-4000-9000-000000326a01'),
  ('00000000-0000-4000-9000-000000326c02', 'operations_manager', 'Agent HSE B CR (test)', 'active', '00000000-0000-4000-9000-000000326a01');
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000326c01', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000326c02', 'hse', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000326d01', 'Chauffeur CR R2', 'TEST-CR-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000326a01'),
  ('00000000-0000-4000-9000-000000326d02', 'Chauffeur CR second', 'TEST-CR-P2', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000326a01');
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-9000-000000326601', 'TEST-CR-T01', current_date, '00000000-0000-4000-9000-000000326e01',
   '00000000-0000-4000-9000-000000326b01', '00000000-0000-4000-9000-000000326d01', '00000000-0000-4000-9000-000000326a01', 'ASSIGNED');

-- 1. A constate une inaptitude a T-2h.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c01');
SELECT isnt(public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d01',
  '{"decision": "inapte", "motif_inaptitude": "Alcootest positif constate au poste"}')),
  NULL, 'inaptitude constatee a T-2h');

-- 2. Constat majeur : la correction « apte » de B ne peut pas etre antidatee
--    avant la ligne remplacee (sinon l'inaptitude disparaissait a une heure
--    ou elle tenait encore).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c02');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d01',
  jsonb_build_object('decision', 'apte', 'motif_correction', 'Second alcootest negatif a l''arrivee', 'effectue_le', now() - interval '3 hours')))$$,
  '22023', 'Correction de prise de poste : heure reelle strictement posterieure a la ligne remplacee requise',
  'correction antidatee avant la ligne remplacee : refusee');

-- L'egalite doit aussi etre refusee : sinon la correction remplace l'inaptitude au meme instant.
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d01',
  jsonb_build_object('decision', 'apte', 'motif_correction', 'Second alcootest negatif a l''arrivee', 'effectue_le', now() - interval '2 hours')))$$,
  '22023', 'Correction de prise de poste : heure reelle strictement posterieure a la ligne remplacee requise',
  'correction a la meme heure que l''inaptitude : refusee');

-- 3. La meme correction a une heure posterieure a la constatation passe.
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d01',
  jsonb_build_object('decision', 'apte', 'motif_correction', 'Second alcootest negatif a l''arrivee', 'effectue_le', now() - interval '1 hour')))$$,
  'correction posterieure : acceptee');

-- 4. L'aptitude a T-2h reste « inapte » (l'inaptitude tenait a cette heure).
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d01', current_date,
         '00000000-0000-4000-9000-000000326e01', now() - interval '2 hours'), 'inapte',
  'aptitude a T-2h : inapte (la levee ne remonte pas avant la constatation)');
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d01', current_date,
         '00000000-0000-4000-9000-000000326e01', now() - interval '30 minutes'), 'inapte',
  'correction saisie tardivement : l''heure d''effet ne precede pas son enregistrement serveur');
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d01', current_date,
         '00000000-0000-4000-9000-000000326e01',
         (SELECT saisi_le + interval '1 millisecond' FROM public.hse_prises_poste
           WHERE driver_id = '00000000-0000-4000-9000-000000326d01' AND remplace_id IS NOT NULL)), 'apte',
  'correction valide : effet a partir de son enregistrement serveur');

-- Une saisie initiale tardive « apte » ne peut pas non plus autoriser le passe.
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(
  pg_temp.fiche('00000000-0000-4000-9000-000000326d02',
    jsonb_build_object('date_poste', current_date, 'effectue_le', now() - interval '1 hour')))$$,
  'prise de poste apte saisie en retard : enregistrement accepte pour le suivi');
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d02', current_date,
         '00000000-0000-4000-9000-000000326e01', now()), 'en_attente',
  'prise de poste apte initiale tardive : aucune autorisation avant saisie serveur');
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d02', current_date,
         '00000000-0000-4000-9000-000000326e01',
         (SELECT saisi_le + interval '1 millisecond' FROM public.hse_prises_poste
           WHERE driver_id = '00000000-0000-4000-9000-000000326d02' AND date_poste = current_date)), 'apte',
  'prise de poste apte initiale tardive : autorisation apres saisie serveur');

-- 5-6. Depart antidate dans la fenetre ou l'inaptitude tenait encore : refuse,
--      sans exposer le motif (message « inapte » seulement).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c02');
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
  VALUES ('00000000-0000-4000-9000-000000326601', 'ASSIGNED', 'AT_LOADING', now() - interval '90 minutes', 'declare')$$,
  '22023', NULL, 'depart antidate pendant l''inaptitude : refuse');
SELECT is((SELECT count(*)::int FROM public.trip_events
   WHERE trip_id = '00000000-0000-4000-9000-000000326601'), 0, 'aucun evenement de depart enregistre');

-- 7. Un depart antidate avant l'enregistrement de la levee reste refuse.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c02');
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
  VALUES ('00000000-0000-4000-9000-000000326601', 'ASSIGNED', 'AT_LOADING', now() - interval '30 minutes', 'declare')$$,
  '22023', NULL, 'depart antidate avant enregistrement de la levee : refuse');
SELECT is((SELECT count(*)::int FROM public.trip_events
   WHERE trip_id = '00000000-0000-4000-9000-000000326601'), 0, 'aucun evenement de depart antidate enregistre');
-- 8. Un depart posterieur a la saisie de la levee est accepte.
SELECT lives_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
  VALUES ('00000000-0000-4000-9000-000000326601', 'ASSIGNED', 'AT_LOADING', now() + interval '1 minute', 'declare')$$,
  'depart posterieur a la levee : accepte');

-- Une inaptitude tardive conserve son effet historique apres une nouvelle levee.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c01');
SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d02',
  jsonb_build_object('decision','inapte','motif_inaptitude','Observation tardive','motif_correction','Nouveau controle','effectue_le',now() - interval '45 minutes')));
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000326c02');
SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000326d02',
  jsonb_build_object('motif_correction','Controle ulterieur','effectue_le',now() - interval '15 minutes')));
SELECT is(public.hse_aptitude_calculee('00000000-0000-4000-9000-000000326d02',current_date,
  '00000000-0000-4000-9000-000000326e01',now() - interval '30 minutes'),'inapte',
  'inaptitude corrective tardive maintenue dans l historique apres la levee');

SELECT * FROM finish();
ROLLBACK;
