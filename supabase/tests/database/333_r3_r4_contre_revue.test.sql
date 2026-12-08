-- Contre-revue independante du 2026-12-07 (lots R3 et R4, D-280, D-281) :
-- une assertion par constat serveur, rouge avant correction et verte apres.
--   1. un poste demarre (en_cours) autorise la sortie de base vie ; sortie et
--      retour portent le poste ;
--   2. sortie_base_vie_ouverte n'est plus appelable par un compte authentifie ;
--   3. HSEC 1 : voyage designe borne au poste et avec chauffeur ; candidats
--      implicites a un seul chauffeur (un voyage sans chauffeur compte) ;
--   5. D-095 : sans tare validee, le controle tare_validee est faux et
--      l'affectation exige une derogation motivee (qui reste possible) ;
--   7. v_voyages_sans_tare lisible par un role contrats sans le droit Flotte
--      (annuaire D-281), vue toujours en security_invoker ;
--   8. un camion sorti a un poste anterieur et jamais revenu reste « sorti »
--      dans l'equipe d'un autre poste ouvert ; sorti pour son propre poste,
--      il est « en poste ».
-- Secondes contre-revues du 2026-12-08 (constat 3 bis) : voyages candidats
-- de la veille, du jour et du lendemain quel que soit l'etat de leur poste
-- (ouvert, seulement planifie, absent) et avec ou sans quart ; un poste
-- choisi qui contredit le poste ouvert du voyage est refuse ; la sortie est
-- rattachee au poste ouvert du voyage et le retour au poste de sa sortie ;
-- seuls les voyages de la fenetre qui contient l'heure du pointage (sinon la
-- suivante) comptent : un chauffeur de nuit et un chauffeur de jour sur le
-- meme camion n'exigent pas de designation, et l'aptitude n'est jamais jugee
-- sur un voyage futur (quarts places autour de l'heure du test).
-- Constats 4, 6 et 9 : test 332. Jeu isole ; fuseau UTC ; tout est annule.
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
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000333e01',
    'effectue_le', now() - interval '2 hours',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;
CREATE FUNCTION pg_temp.poste(p_shift text) RETURNS uuid
LANGUAGE sql AS $$
  SELECT id FROM public.postes WHERE date_poste = current_date AND site_id = '00000000-0000-4000-9000-000000333a01'
     AND shift_id = ('00000000-0000-4000-9000-000000333e0' || p_shift)::uuid;
$$;

SELECT plan(37);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000333a01', 'Site contre-revue R3 (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000333e01', 'test_cr_a', 'Shift A contre-revue', '06:00', '18:00', 333),
  ('00000000-0000-4000-9000-000000333e02', 'test_cr_b', 'Shift B contre-revue', '18:00', '06:00', 334),
  ('00000000-0000-4000-9000-000000333e03', 'test_cr_c', 'Shift C contre-revue (poste jamais ouvert)', '02:00', '04:00', 335);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id)
SELECT ('00000000-0000-4000-9000-000000333b0' || g)::uuid, 'TEST-CR-B0' || g, 'Test', 40, 'tipper', 'active',
       '00000000-0000-4000-9000-000000333a01'
  FROM generate_series(1, 9) g;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000333b10', 'TEST-CR-B10', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000333a01'),
  ('00000000-0000-4000-9000-000000333b11', 'TEST-CR-B11', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000333a01'),
  ('00000000-0000-4000-9000-000000333b12', 'TEST-CR-B12', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000333a01');
-- Quarts places autour de l'heure du test (fuseau UTC = Africa/Conakry) :
-- e04 contient maintenant, e05 commence dans trois heures.
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000333e04', 'test_cr_d', 'Shift courant contre-revue',
   (now() - interval '1 hour')::time, (now() + interval '1 hour')::time, 336),
  ('00000000-0000-4000-9000-000000333e05', 'test_cr_e', 'Shift suivant contre-revue',
   (now() + interval '3 hours')::time, (now() + interval '5 hours')::time, 337),
  -- e06 et e07 : quarts fixes pour le voyage en retard (verifie a une heure fixe d'hier).
  ('00000000-0000-4000-9000-000000333e06', 'test_cr_f', 'Shift en retard contre-revue', '10:00', '11:00', 338),
  ('00000000-0000-4000-9000-000000333e07', 'test_cr_g', 'Shift a venir contre-revue', '14:00', '16:00', 339);
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000333c01', 'chef.cr@exemple.invalid'),
  ('00000000-0000-4000-9000-000000333c02', 'sans.droit.cr@exemple.invalid'),
  ('00000000-0000-4000-9000-000000333c03', 'contrats.cr@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000333c01', 'operations_manager', 'Chef de poste CR (test)', 'active', '00000000-0000-4000-9000-000000333a01'),
  ('00000000-0000-4000-9000-000000333c02', 'driver', 'Sans droit CR (test)', 'active', '00000000-0000-4000-9000-000000333a01'),
  ('00000000-0000-4000-9000-000000333c03', 'contract_manager', 'Contrats CR (test)', 'active', '00000000-0000-4000-9000-000000333a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000333c01', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000333c01', 'planning', 'ecriture'),
  ('00000000-0000-4000-9000-000000333c01', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000333c02', 'trips', 'aucun'),
  ('00000000-0000-4000-9000-000000333c02', 'planning', 'aucun'),
  ('00000000-0000-4000-9000-000000333c03', 'contracts', 'lecture'),
  ('00000000-0000-4000-9000-000000333c03', 'trips', 'lecture'),
  ('00000000-0000-4000-9000-000000333c03', 'vehicles', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id)
SELECT ('00000000-0000-4000-9000-000000333d0' || g)::uuid, 'Chauffeur CR ' || g, 'TEST-CR-P' || g, 'C',
       '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000333a01'
  FROM generate_series(1, 3) g;
-- b02 : un voyage sans chauffeur et un voyage au chauffeur d02 (inapte) sur le
-- poste A, plus un ancien voyage (d03) ; b03 : un seul voyage, sans chauffeur ;
-- b06 : un voyage planifie sans tare de reference.
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-9000-000000333601', 'TEST-CR-T1', current_date, '00000000-0000-4000-9000-000000333e01',
   '00000000-0000-4000-9000-000000333b02', NULL, '00000000-0000-4000-9000-000000333a01', 'PLANNED'),
  ('00000000-0000-4000-9000-000000333602', 'TEST-CR-T2', current_date, '00000000-0000-4000-9000-000000333e01',
   '00000000-0000-4000-9000-000000333b02', '00000000-0000-4000-9000-000000333d02', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333603', 'TEST-CR-T3', current_date - 3, '00000000-0000-4000-9000-000000333e01',
   '00000000-0000-4000-9000-000000333b02', '00000000-0000-4000-9000-000000333d03', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333604', 'TEST-CR-T4', current_date, '00000000-0000-4000-9000-000000333e01',
   '00000000-0000-4000-9000-000000333b03', NULL, '00000000-0000-4000-9000-000000333a01', 'PLANNED'),
  ('00000000-0000-4000-9000-000000333605', 'TEST-CR-T5', current_date, '00000000-0000-4000-9000-000000333e01',
   NULL, NULL, '00000000-0000-4000-9000-000000333a01', 'PLANNED'),
  -- b07 et b08 : voyages du poste B (chauffeur d02 inapte pour la journee ; d01 sans fiche).
  ('00000000-0000-4000-9000-000000333607', 'TEST-CR-T7', current_date, '00000000-0000-4000-9000-000000333e02',
   '00000000-0000-4000-9000-000000333b07', '00000000-0000-4000-9000-000000333d02', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333608', 'TEST-CR-T8', current_date, '00000000-0000-4000-9000-000000333e02',
   '00000000-0000-4000-9000-000000333b08', '00000000-0000-4000-9000-000000333d01', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  -- b09 : voyage d'un quart dont le poste n'est jamais ouvert ; b10 : voyage sans quart. Chauffeur d02 inapte.
  ('00000000-0000-4000-9000-000000333609', 'TEST-CR-T9', current_date, '00000000-0000-4000-9000-000000333e03',
   '00000000-0000-4000-9000-000000333b09', '00000000-0000-4000-9000-000000333d02', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333610', 'TEST-CR-T10', current_date, NULL,
   '00000000-0000-4000-9000-000000333b10', '00000000-0000-4000-9000-000000333d02', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  -- b11 : voyage du quart courant (d01) et voyage du quart suivant (d03, sans prise de poste).
  ('00000000-0000-4000-9000-000000333611', 'TEST-CR-T11', (now() - interval '1 hour')::date, '00000000-0000-4000-9000-000000333e04',
   '00000000-0000-4000-9000-000000333b11', '00000000-0000-4000-9000-000000333d01', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333612', 'TEST-CR-T12', (now() + interval '3 hours')::date, '00000000-0000-4000-9000-000000333e05',
   '00000000-0000-4000-9000-000000333b11', '00000000-0000-4000-9000-000000333d03', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  -- b12 : voyage d'hier 10:00-11:00 en retard (d01) et voyage d'hier 14:00-16:00 a venir (d03), vus a 12:00.
  ('00000000-0000-4000-9000-000000333613', 'TEST-CR-T13', current_date - 1, '00000000-0000-4000-9000-000000333e06',
   '00000000-0000-4000-9000-000000333b12', '00000000-0000-4000-9000-000000333d01', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000333614', 'TEST-CR-T14', current_date - 1, '00000000-0000-4000-9000-000000333e07',
   '00000000-0000-4000-9000-000000333b12', '00000000-0000-4000-9000-000000333d03', '00000000-0000-4000-9000-000000333a01', 'ASSIGNED');

-- Constat 1 : poste demarre.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000333c01');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000333e01', '00000000-0000-4000-9000-000000333a01')$$,
  'C1 : le chef ouvre le poste A');
SELECT lives_ok($$SELECT public.changer_etat_poste(pg_temp.poste('1'), 'en_cours')$$, 'C1 : le chef demarre le poste A (en_cours)');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b01', 'sortie', now() - interval '30 minutes')$$,
  'C1 : sortie de base vie acceptee pendant un poste demarre');
SELECT is((SELECT poste_id FROM public.pointages_base_vie WHERE vehicle_id = '00000000-0000-4000-9000-000000333b01' AND type = 'sortie'),
  pg_temp.poste('1'), 'C1 : la sortie porte le poste demarre');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b01', 'retour', now() - interval '20 minutes')$$,
  'C1 : retour pointe');
SELECT is((SELECT poste_id FROM public.pointages_base_vie WHERE vehicle_id = '00000000-0000-4000-9000-000000333b01' AND type = 'retour'),
  pg_temp.poste('1'), 'C1 : le retour porte le poste demarre (jamais NULL)');

-- Constat 3 : aptitude du chauffeur (HSEC 1).
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000333d02',
  jsonb_build_object('decision', 'inapte', 'motif_inaptitude', 'Alcootest positif constate au poste')))$$,
  'C3 : chauffeur d02 declare inapte');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b02', 'sortie', now() - interval '10 minutes')$$,
  '22023', 'Sortie refusee : plusieurs voyages de l''engin pour ce moment avec des chauffeurs differents (ou sans chauffeur) ; designer le voyage',
  'C3 (a) : voyage sans chauffeur a cote d''un chauffeur inapte : sortie refusee, designation exigee');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b02', 'sortie', now() - interval '10 minutes',
  p_voyage_id => '00000000-0000-4000-9000-000000333601')$$,
  '22023', 'Sortie refusee : le voyage designe n''a pas de chauffeur ; affecter le chauffeur ou pointer sans voyage',
  'C3 (c) : voyage designe sans chauffeur a cote d''un chauffeur inapte : refuse');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b02', 'sortie', now() - interval '10 minutes',
  p_voyage_id => '00000000-0000-4000-9000-000000333603')$$,
  '22023', 'Sortie refusee : le voyage designe n''est pas un voyage planifie ou affecte de l''engin de la veille, du jour ou du lendemain',
  'C3 (b) : ancien voyage designe pour contourner l''inaptitude : refuse');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b03', 'sortie', now() - interval '10 minutes')$$,
  'C3 (d) : candidat unique sans chauffeur : sortie acceptee (jamais bloquer un engin sain)');
SELECT is((SELECT (p.voyage_id IS NULL)::text || ' ' || count(e.id)::text
             FROM public.pointages_base_vie p
             LEFT JOIN public.exceptions_poste e ON e.vehicle_id = p.vehicle_id AND e.categorie = 'sortie_sans_voyage'
            WHERE p.vehicle_id = '00000000-0000-4000-9000-000000333b03' AND p.type = 'sortie'
            GROUP BY p.voyage_id),
  'true 1', 'C3 (d) : traitee comme sortie sans voyage, exception attribuee au chef');

-- Constat 8 : camion jamais revenu d'un poste anterieur.
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b04', 'sortie', now() - interval '25 minutes',
  p_poste_id => pg_temp.poste('1'))$$, 'C8 : b04 sort pour le poste A');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000333e02', '00000000-0000-4000-9000-000000333a01')$$,
  'C8 : le chef ouvre le poste B');
SELECT lives_ok($$INSERT INTO public.postes_equipe (poste_id, vehicle_id, present) VALUES
  (pg_temp.poste('2'), '00000000-0000-4000-9000-000000333b04', true),
  (pg_temp.poste('2'), '00000000-0000-4000-9000-000000333b05', true)$$, 'C8 : b04 et b05 dans l''equipe du poste B');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b05', 'sortie', now() - interval '5 minutes',
  p_poste_id => pg_temp.poste('2'))$$, 'C8 : b05 sort pour le poste B');
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000333b04')).etat, 'sorti_base_vie',
  'C8 : sorti au poste A, jamais revenu, dans l''equipe du poste B : reste sorti (pas en poste)');
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000333b05')).etat, 'en_poste',
  'C8 : sorti pour son propre poste : en poste (exploitation normale)');

-- Constat 3 bis : deux postes ouverts (A et B) ; voyage du poste B.
SELECT throws_like($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b07', 'sortie', now() - interval '5 minutes',
  p_poste_id => pg_temp.poste('1'))$$,
  'Sortie refusee : le voyage TEST-CR-T7 releve d''un autre poste ouvert du site%',
  'C3 bis : poste A choisi alors que le voyage releve du poste B ouvert : refuse (attribution vraie)');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b07', 'sortie', now() - interval '5 minutes')$$,
  '22023', 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)',
  'C3 bis : sans poste designe, voyage du poste B au chauffeur inapte : sortie refusee');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b08', 'sortie', now() - interval '5 minutes')$$,
  'C3 bis : voyage du poste B au chauffeur sans fiche (non exigee) : sortie acceptee');
SELECT is((SELECT (poste_id = pg_temp.poste('2'))::text || ' ' || voyage_id::text FROM public.pointages_base_vie
            WHERE vehicle_id = '00000000-0000-4000-9000-000000333b08' AND type = 'sortie'),
  'true 00000000-0000-4000-9000-000000333608', 'C3 bis : la sortie est rattachee au poste et au voyage B');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b08', 'retour', now() - interval '2 minutes',
  p_poste_id => pg_temp.poste('1'))$$, 'C3 bis : retour pointe depuis le poste A');
SELECT is((SELECT poste_id FROM public.pointages_base_vie WHERE vehicle_id = '00000000-0000-4000-9000-000000333b08' AND type = 'retour'),
  pg_temp.poste('2'), 'C3 bis : le retour suit le poste de sa sortie (B, ouvert)');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b09', 'sortie', now() - interval '5 minutes')$$,
  '22023', 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)',
  'C3 bis : voyage d''un poste seulement planifie ou absent, chauffeur inapte : sortie refusee');
SELECT throws_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b10', 'sortie', now() - interval '5 minutes')$$,
  '22023', 'Sortie refusee : chauffeur du voyage affecte inapte (prise de poste HSE)',
  'C3 bis : voyage sans quart, chauffeur inapte : sortie refusee');

-- Constat 3 ter : chauffeur du quart courant apte, chauffeur du quart suivant
-- sans prise de poste, prise de poste exigee : sortie acceptee sans designation,
-- voyage du quart courant retenu.
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000333d01',
  jsonb_build_object('date_poste', (now() - interval '1 hour')::date, 'shift_id', '00000000-0000-4000-9000-000000333e04',
                     'effectue_le', now() - interval '10 minutes')))$$,
  'C3 ter : chauffeur d01 apte pour le quart courant');
INSERT INTO public.settings (key, value, category) VALUES ('prise_poste_hse_exigee', '{"value": "true"}', 'hse');
-- Aptitude effective a l'enregistrement serveur (clock_timestamp) : sortie deux minutes apres.
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000333b11', 'sortie', now() + interval '2 minutes')$$,
  'C3 ter : chauffeurs de quarts differents, prise de poste exigee : sortie acceptee sans designation');
SELECT is((SELECT voyage_id FROM public.pointages_base_vie WHERE vehicle_id = '00000000-0000-4000-9000-000000333b11' AND type = 'sortie'),
  '00000000-0000-4000-9000-000000333611'::uuid, 'C3 ter : le voyage du quart courant est retenu (jamais le suivant)');
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
SELECT is((SELECT string_agg(r.reference, ',') FROM public.base_vie_voyages_retenus('00000000-0000-4000-9000-000000333b12',
            ((current_date - 1) + time '12:00') AT TIME ZONE 'Africa/Conakry') r),
  'TEST-CR-T13', 'C3 ter : un voyage du jour en retard passe avant un voyage a venir');

-- Constat 2 : lecture interne seulement.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000333c02');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.sortie_base_vie_ouverte('00000000-0000-4000-9000-000000333b04')$$,
  '42501', NULL, 'C2 : sortie_base_vie_ouverte non executable par un compte authentifie');
RESET ROLE;

-- Constat 5 : tare de reference (D-095).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000333c01');
SELECT is((SELECT c.ok FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000333605',
            '00000000-0000-4000-9000-000000333b06', '00000000-0000-4000-9000-000000333d01', NULL) c
            WHERE c.code = 'tare_validee'), false,
  'C5 : camion sans tare validee : controle tare_validee faux');
SELECT throws_ok($$SELECT public.decider_affectation('00000000-0000-4000-9000-000000333605', 'acceptee',
  '00000000-0000-4000-9000-000000333b06', '00000000-0000-4000-9000-000000333d01', NULL)$$,
  '22023', 'Controles d''affectation non satisfaits : tare_validee',
  'C5 : affectation sans tare et sans derogation : refusee');
SELECT lives_ok($$SELECT public.decider_affectation('00000000-0000-4000-9000-000000333605', 'acceptee',
  '00000000-0000-4000-9000-000000333b06', '00000000-0000-4000-9000-000000333d01', NULL, '{}'::jsonb, NULL,
  'Tare non encore pesee, pesee prevue au premier passage')$$,
  'C5 : affectation sans tare avec derogation motivee : acceptee');

-- Constat 7 : voyages sans tare lisibles sans le droit Flotte.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000333c03');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.vehicles WHERE id = '00000000-0000-4000-9000-000000333b06'), 0,
  'C7 : premisse, le role contrats ne lit pas la table vehicles');
SELECT is((SELECT registration FROM public.v_voyages_sans_tare WHERE id = '00000000-0000-4000-9000-000000333605'),
  'TEST-CR-B06', 'C7 : le voyage sans tare reste visible, immatriculation lue dans l''annuaire');
RESET ROLE;
SELECT is((SELECT 'security_invoker=true' = ANY (reloptions) FROM pg_class WHERE oid = 'public.v_voyages_sans_tare'::regclass), true,
  'C7 : v_voyages_sans_tare reste en security_invoker');

SELECT * FROM finish();
ROLLBACK;
