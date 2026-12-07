-- Tests R2 du recentrage : HSEC 1 (prise de poste du conducteur) et HSEC 2
-- (inspection pre-operationnelle) conditionnent le Dispatch (D-279, migration
-- 20270118090000_r2_hsec_prise_poste_inspection). Fin du lot : un chauffeur
-- inapte et un camion bloque sont refuses par le serveur, y compris par
-- decider_affectation. Confidentialite : le detail de la prise de poste n'est
-- lu qu'avec le droit hse et dans le perimetre, ni par le Dispatch ni par
-- l'administrateur sans ce droit ; le Dispatch ne lit qu'apte, inapte ou en
-- attente, et aucun message ne porte le motif.
-- Jeu isole (sites, quarts, engins, comptes, droits) ; reglages fixes dans le
-- test ; fuseau UTC. Tout est annule.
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
-- Prise de poste type ; les cles passees remplacent celles du modele.
CREATE FUNCTION pg_temp.fiche(p_driver text, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000325e01',
    'effectue_le', now() - interval '1 hour',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

SELECT plan(47);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
-- Isolation des referentiels de la base (tests 242, 258) : points de controle et habilitations.
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000325a01', 'Site R2 A (test)', 'mine'),
  ('00000000-0000-4000-9000-000000325a02', 'Site R2 B (test)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000325e01', 'test_jour_r2', 'Jour R2', '06:00', '18:00', 325),
  ('00000000-0000-4000-9000-000000325e02', 'test_nuit_r2', 'Nuit R2', '18:00', '06:00', 326);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000325b01', 'TEST-R2-B01', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325b02', 'TEST-R2-B02', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325b03', 'TEST-R2-B03', 'Test', 0, 'loader', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325b04', 'TEST-R2-B04', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325b05', 'TEST-R2-B05', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325b06', 'TEST-R2-B06', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-000000325a01');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000325c01', 'hse.site.r2@exemple.invalid'),
  ('00000000-0000-4000-9000-000000325c02', 'hse.global.r2@exemple.invalid'),
  ('00000000-0000-4000-9000-000000325c03', 'dispatch.site.r2@exemple.invalid'),
  ('00000000-0000-4000-9000-000000325c04', 'admin.r2@exemple.invalid'),
  ('00000000-0000-4000-9000-000000325c05', 'hse.siteb.r2@exemple.invalid'),
  ('00000000-0000-4000-9000-000000325c06', 'sans.droit.r2@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000325c01', 'operations_manager', 'Agent HSE site A R2 (test)', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325c02', 'operations_manager', 'Agent HSE global R2 (test)', 'active', NULL),
  ('00000000-0000-4000-9000-000000325c03', 'operations_manager', 'Dispatch site A R2 (test)', 'active', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325c04', 'admin', 'Administrateur R2 (test)', 'active', NULL),
  ('00000000-0000-4000-9000-000000325c05', 'operations_manager', 'Agent HSE site B R2 (test)', 'active', '00000000-0000-4000-9000-000000325a02'),
  ('00000000-0000-4000-9000-000000325c06', 'driver', 'Sans droit R2 (test)', 'active', '00000000-0000-4000-9000-000000325a01')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000325c01', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000325c01', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000325c01', 'maintenance', 'aucun'),
  ('00000000-0000-4000-9000-000000325c01', 'vehicles', 'aucun'),
  ('00000000-0000-4000-9000-000000325c02', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000325c03', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000325c03', 'maintenance', 'aucun'),
  ('00000000-0000-4000-9000-000000325c03', 'vehicles', 'aucun'),
  ('00000000-0000-4000-9000-000000325c05', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000325c06', 'trips', 'aucun'),
  ('00000000-0000-4000-9000-000000325c06', 'planning', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-9000-000000325d01', 'Chauffeur R2 un', 'TEST-R2-P1', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325d02', 'Chauffeur R2 deux', 'TEST-R2-P2', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325d03', 'Chauffeur R2 trois', 'TEST-R2-P3', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000325a02'),
  ('00000000-0000-4000-9000-000000325d04', 'Chauffeur R2 quatre', 'TEST-R2-P4', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000325a01'),
  ('00000000-0000-4000-9000-000000325d05', 'Chauffeur R2 cinq', 'TEST-R2-P5', 'C', '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000325a01');
-- T01 : a affecter (decider_affectation) ; T02 et T03 : affectes, pour le depart.
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-9000-000000325601', 'TEST-R2-T01', current_date, '00000000-0000-4000-9000-000000325e01', NULL, NULL, '00000000-0000-4000-9000-000000325a01', 'PLANNED'),
  ('00000000-0000-4000-9000-000000325602', 'TEST-R2-T02', current_date, '00000000-0000-4000-9000-000000325e01', '00000000-0000-4000-9000-000000325b04', '00000000-0000-4000-9000-000000325d02', '00000000-0000-4000-9000-000000325a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000325603', 'TEST-R2-T03', current_date, '00000000-0000-4000-9000-000000325e01', '00000000-0000-4000-9000-000000325b05', '00000000-0000-4000-9000-000000325d05', '00000000-0000-4000-9000-000000325a01', 'ASSIGNED'),
  ('00000000-0000-4000-9000-000000325604', 'TEST-R2-T04', current_date, '00000000-0000-4000-9000-000000325e01', NULL, NULL, '00000000-0000-4000-9000-000000325a01', 'PLANNED');

-- 1-4. Module hse : catalogue, formules couvrant trips, matrice a faux, droit par compte.
SELECT is((SELECT count(*)::int FROM public.modules_catalogue WHERE code = 'hse'), 1, 'module hse au catalogue');
SELECT is((SELECT count(*)::int FROM public.formule_modules f WHERE f.module = 'trips'
             AND NOT EXISTS (SELECT 1 FROM public.formule_modules h WHERE h.formule = f.formule AND h.module = 'hse')), 0,
  'toute formule qui couvre trips couvre hse');
SELECT is((SELECT count(*)::int FROM public.role_permissions WHERE module = 'hse' AND (can_view OR can_create OR can_edit OR can_delete OR can_approve)), 0,
  'aucun role ne voit ni n''ecrit hse par la matrice');
SELECT is((SELECT count(*)::int FROM (SELECT DISTINCT role FROM public.role_permissions) r
            WHERE NOT EXISTS (SELECT 1 FROM public.role_permissions x WHERE x.role = r.role AND x.module = 'hse')), 0,
  'chaque role a sa ligne hse (definir_droit_module accepte le module)');

-- 5-12. Prise de poste : regles du serveur.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01', '{"alcoolemie": "non_realise"}'))$$,
  '22023', 'Alcoolemie non realisee ou positive : le chauffeur est inapte', 'apte refuse : alcoolemie non realisee');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01', '{"stupefiants": "realise_positif"}'))$$,
  '22023', 'Depistage de stupefiants positif : le chauffeur est inapte', 'apte refuse : stupefiants positif');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01', '{"alcoolemie": "non_realise", "decision": "inapte"}'))$$,
  '22023', 'Motif d''inaptitude de 5 caracteres au moins requis', 'inapte sans motif refuse');
SELECT isnt(public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01',
  '{"alcoolemie": "non_realise", "decision": "inapte", "motif_inaptitude": "Refus du test d''alcoolemie (confidentiel)", "chauffeur_remplacant": "00000000-0000-4000-9000-000000325d04"}')),
  NULL, 'inapte enregistre (alcoolemie non realisee), remplacant propose');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01', '{"decision": "apte"}'))$$,
  '22023', 'Une prise de poste existe deja pour ce chauffeur, ce jour et ce quart : motif de correction de 5 caracteres au moins requis',
  'deuxieme prise de poste sans motif de correction refusee');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01', '{"motif_correction": "Test refait negatif"}'))$$,
  '42501', 'Levee d''une inaptitude : par une autre personne habilitee que l''auteur de l''inaptitude',
  'l''auteur de l''inaptitude ne la leve pas lui-meme');
SELECT isnt(public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d02',
  jsonb_build_object('effectue_le', now() - interval '1 hour', 'alcoolemie', 'realise_positif', 'decision', 'inapte',
                     'motif_inaptitude', 'Taux positif (confidentiel)'))),
  NULL, 'inapte enregistre pour le chauffeur du depart, une heure avant');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01',
                     '{"shift_id": "00000000-0000-4000-9000-000000325e02"}'))$$,
  '42501', 'Levee d''une inaptitude : par une autre personne habilitee que l''auteur de l''inaptitude',
  'l''auteur de l''inaptitude ne declare pas apte le meme chauffeur sur un autre quart du jour');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c05');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d04', '{}'))$$,
  '42501', 'Chauffeur hors de votre perimetre', 'agent HSE d''un autre site : chauffeur hors perimetre');

-- 13-14. Sans droit d'ecriture hse : refus ; table non modifiable directement.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT throws_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d04', '{}'))$$,
  '42501', 'Droit d''ecriture HSE requis (prise de poste)', 'Dispatch sans droit hse : saisie refusee');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$UPDATE public.hse_prises_poste SET decision = 'apte'$$, '42501', NULL, 'aucune modification directe de la table');
RESET ROLE;

-- 15-20. Confidentialite : detail lu avec le droit hse et dans le perimetre seulement.
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT is((SELECT count(*)::int FROM public.hse_prises_poste), 0, 'Dispatch (droit trips) : aucune ligne de detail');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c04');
SELECT is((SELECT count(*)::int FROM public.hse_prises_poste), 0, 'administrateur sans droit hse : aucune ligne de detail');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c05');
SELECT is((SELECT count(*)::int FROM public.hse_prises_poste WHERE site_id = '00000000-0000-4000-9000-000000325a01'), 0,
  'agent HSE d''un autre site : aucune ligne hors perimetre');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
SELECT is((SELECT count(*)::int FROM public.hse_prises_poste WHERE driver_id = '00000000-0000-4000-9000-000000325d01'), 1,
  'agent HSE du site : detail lisible');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c06');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date, '00000000-0000-4000-9000-000000325e01'), NULL,
  'sans droit trips, planning ni hse : aptitude non lue');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date, '00000000-0000-4000-9000-000000325e01'), 'inapte',
  'Dispatch : aptitude lue (inapte), sans detail');

-- 21-25. Lectures du Dispatch.
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d04', current_date, '00000000-0000-4000-9000-000000325e01'), 'en_attente',
  'chauffeur sans prise de poste : en attente');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date, '00000000-0000-4000-9000-000000325e02'), 'inapte',
  'autre quart du meme jour, sans prise de poste sur ce quart : l''inaptitude du jour vaut');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date - 5, NULL), NULL,
  'Dispatch sans droit hse : pas d''historique d''aptitude avant la veille');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date, NULL), 'inapte',
  'quart non precise : un inapte du jour suffit');
SELECT is((SELECT row(a.aptitude, a.chauffeur_remplacant)::text FROM public.aptitudes_chauffeurs(current_date, '00000000-0000-4000-9000-000000325e01') a
            WHERE a.driver_id = '00000000-0000-4000-9000-000000325d01'),
  row('inapte', '00000000-0000-4000-9000-000000325d04'::uuid)::text, 'liste du Dispatch : inapte et remplacant propose');
SELECT is((SELECT row(c.ok, c.bloquant)::text
             FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000325601', '00000000-0000-4000-9000-000000325b01',
                                                     '00000000-0000-4000-9000-000000325d01', NULL) c WHERE c.code = 'aptitude_hse'),
  row(false, true)::text, 'controle affiche au Dispatch : aptitude_hse bloquant');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c06');
SELECT is((SELECT count(*)::int
             FROM public.controles_avant_affectation('00000000-0000-4000-9000-000000325601', '00000000-0000-4000-9000-000000325b01',
                                                     '00000000-0000-4000-9000-000000325d01', NULL) c WHERE c.code IN ('aptitude_hse', 'prise_poste_hse')), 0,
  'sans droit trips, planning ni hse : controles d''aptitude omis (rien a deduire)');
RESET ROLE;

-- 26-28. Fin du lot : affectation d'un inapte refusee par decider_affectation ; sans prise de
-- poste, l'affectation passe (le Dispatch affecte avant la prise de poste).
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT throws_ok($$SELECT public.decider_affectation('00000000-0000-4000-9000-000000325601', 'acceptee', '00000000-0000-4000-9000-000000325b01',
                     '00000000-0000-4000-9000-000000325d01', NULL, '{}'::jsonb, NULL, 'Derogation tare R2 (test)')$$,
  '22023', 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur',
  'decider_affectation : chauffeur inapte refuse');
SELECT throws_ok($$UPDATE public.trips SET driver_id = '00000000-0000-4000-9000-000000325d01' WHERE id = '00000000-0000-4000-9000-000000325604'$$,
  '22023', 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur',
  'ecriture directe : chauffeur inapte refuse');
SELECT lives_ok($$SELECT public.decider_affectation('00000000-0000-4000-9000-000000325601', 'acceptee', '00000000-0000-4000-9000-000000325b01',
                    '00000000-0000-4000-9000-000000325d04', NULL, '{}'::jsonb, NULL, 'Derogation tare R2 (test)')$$,
  'decider_affectation : chauffeur sans prise de poste affecte (reglage inactif)');
SELECT throws_ok($$SELECT public.decider_affectation('00000000-0000-4000-9000-000000325604', 'acceptee', '00000000-0000-4000-9000-000000325b06',
                     '00000000-0000-4000-9000-000000325d03', NULL, '{}'::jsonb, NULL, 'Derogation tare R2 (test)')$$,
  '42501', 'Camion, engin ou chauffeur hors de votre perimetre', 'chauffeur d''un autre site : refuse avant tout controle');

-- 29-30. Depart : inapte refuse ; depart saisi apres coup, anterieur a l'inaptitude : accepte.
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                   VALUES ('00000000-0000-4000-9000-000000325602', 'ASSIGNED', 'AT_LOADING', now(), 'declare')$$,
  '22023', 'Depart refuse : chauffeur Chauffeur R2 deux inapte (prise de poste HSE) : reaffecter le voyage depuis le Dispatch',
  'depart refuse : chauffeur inapte, sans le motif');
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                   VALUES ('00000000-0000-4000-9000-000000325602', 'ASSIGNED', 'AT_LOADING', now() - interval '2 hours', 'declare')$$,
  '22023', 'Depart refuse : chauffeur Chauffeur R2 deux inapte (prise de poste HSE) : reaffecter le voyage depuis le Dispatch',
  'depart saisi apres coup, anterieur a une inaptitude qui tient encore : refuse');
SELECT throws_ok($$UPDATE public.trips SET shift_id = '00000000-0000-4000-9000-000000325e02' WHERE id = '00000000-0000-4000-9000-000000325602'$$,
  '22023', 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur',
  'voyage deplace sur un autre quart du jour : chauffeur inapte refuse');
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000325b06' WHERE id = '00000000-0000-4000-9000-000000325602'$$,
  '22023', 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur',
  'changement de camion en gardant le chauffeur inapte : refuse');

-- 31-33. Reglage prise_poste_hse_exigee : valeur controlee ; actif, la prise de poste absente
-- refuse le depart ; inactif, elle ne le refuse pas.
SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$INSERT INTO public.settings (key, value, category) VALUES ('prise_poste_hse_exigee', '{"value": "oui"}', 'hse')$$,
  '22023', 'Reglage prise_poste_hse_exigee : valeur true ou false attendue', 'reglage : valeur controlee');
INSERT INTO public.settings (key, value, category) VALUES ('prise_poste_hse_exigee', '{"value": "true"}', 'hse');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT throws_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                   VALUES ('00000000-0000-4000-9000-000000325603', 'ASSIGNED', 'AT_LOADING', now(), 'declare')$$,
  '22023', 'Depart refuse : prise de poste HSE du chauffeur Chauffeur R2 cinq absente (reglage prise_poste_hse_exigee) : reaffecter le voyage depuis le Dispatch',
  'reglage actif : depart sans prise de poste refuse');
SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = '{"value": "false"}' WHERE key = 'prise_poste_hse_exigee';
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT lives_ok($$INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine)
                  VALUES ('00000000-0000-4000-9000-000000325603', 'ASSIGNED', 'AT_LOADING', now(), 'declare')$$,
  'reglage inactif : depart sans prise de poste accepte');

-- 34. Levee de l'inaptitude par une autre personne habilitee, avec motif.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c02');
SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche('00000000-0000-4000-9000-000000325d01',
  jsonb_build_object('motif_correction', 'Test refait, negatif, devant temoin',
                     'effectue_le', now() - interval '30 minutes')));
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT is(public.aptitude_chauffeur('00000000-0000-4000-9000-000000325d01', current_date, '00000000-0000-4000-9000-000000325e01'), 'apte',
  'inaptitude levee par un autre agent : apte');

-- 35-40. HSEC 2 : points (preuve exigee), inspection, camion bloque refuse, levee.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c04');
CREATE TEMP TABLE r2_points AS
SELECT public.definir_point_controle_depart(NULL, '{"libelle": "Freins R2", "categorie": "freinage", "bloquant": true, "types_vehicule": ["tipper"], "preuve_levee_requise": true}') AS p1,
       public.definir_point_controle_depart(NULL, '{"libelle": "Eclairage R2", "categorie": "eclairage", "bloquant": true, "types_vehicule": ["tipper"]}') AS p3,
       public.definir_point_controle_depart(NULL, '{"libelle": "Godet R2", "categorie": "autre", "bloquant": false, "types_vehicule": ["loader"]}') AS p2;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
-- L'appel est fait d'abord (une fonction dans un WHERE n'est evaluee que s'il y a des lignes).
CREATE TEMP TABLE r2_inspection AS SELECT public.enregistrer_inspection_preoperationnelle(
  '00000000-0000-4000-9000-000000325b02',
  jsonb_build_array(jsonb_build_object('point', (SELECT p1 FROM r2_points), 'resultat', 'non_conforme', 'observation', 'Pedale molle'),
                    jsonb_build_object('point', (SELECT p3 FROM r2_points), 'resultat', 'conforme')),
  NULL, NULL, now() - interval '30 minutes', 120000, NULL, 'Inspection R2') AS id;
SELECT is((SELECT c.resultat FROM public.controles_depart c WHERE c.id = (SELECT id FROM r2_inspection)),
  'non_conforme', 'inspection : point bloquant non conforme = immobilise (bloque HSE)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c03');
SELECT throws_ok($$UPDATE public.trips SET vehicle_id = '00000000-0000-4000-9000-000000325b02' WHERE id = '00000000-0000-4000-9000-000000325604'$$,
  '22023', 'Camion bloque HSE (defaut_bloquant) : affectation refusee ; lever le defaut ou remettre le pneu en service',
  'Fin du lot : camion bloque par l''inspection refuse a l''affectation');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
SELECT throws_ok($$SELECT public.lever_defaut_vehicule((SELECT d.id FROM public.defauts_vehicule d
                     WHERE d.vehicle_id = '00000000-0000-4000-9000-000000325b02' AND d.statut = 'ouvert'), 'Freins regles et essayes', NULL)$$,
  '42501', 'Droit d''ecriture sur la maintenance ou la flotte requis', 'levee : le droit hse seul ne suffit pas (D-180)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c04');
SELECT throws_ok($$SELECT public.lever_defaut_vehicule((SELECT d.id FROM public.defauts_vehicule d
                     WHERE d.vehicle_id = '00000000-0000-4000-9000-000000325b02' AND d.statut = 'ouvert'), 'Freins regles et essayes', NULL)$$,
  '22023', 'Preuve requise pour lever ce defaut : deposer une piece sur le defaut', 'levee sans preuve refusee quand le point l''exige');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
SELECT public.enregistrer_inspection_preoperationnelle('00000000-0000-4000-9000-000000325b06',
  jsonb_build_array(jsonb_build_object('point', (SELECT p1 FROM r2_points), 'resultat', 'conforme'),
                    jsonb_build_object('point', (SELECT p3 FROM r2_points), 'resultat', 'non_conforme', 'observation', 'Feux HS')),
  NULL, NULL, now() - interval '30 minutes', NULL, NULL, NULL);
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c04');
SELECT lives_ok($$SELECT public.lever_defaut_vehicule((SELECT d.id FROM public.defauts_vehicule d
                    WHERE d.vehicle_id = '00000000-0000-4000-9000-000000325b06' AND d.statut = 'ouvert'), 'Feux remplaces et essayes', NULL)$$,
  'levee motivee par un droit maintenance, point sans preuve exigee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000325c01');
CREATE TEMP TABLE r2_inspection_engin AS SELECT public.enregistrer_inspection_preoperationnelle(
  '00000000-0000-4000-9000-000000325b03',
  jsonb_build_array(jsonb_build_object('point', (SELECT p2 FROM r2_points), 'resultat', 'conforme')),
  NULL, NULL, now() - interval '20 minutes', NULL, 1234.5, NULL) AS id;
SELECT is((SELECT h.compteur_heures FROM public.controles_depart_compteurs h WHERE h.controle_id = (SELECT id FROM r2_inspection_engin)),
  1234.5::numeric, 'compteur horaire de l''inspection d''une chargeuse');
SELECT throws_ok($$SELECT public.definir_famille_inspection('benne', '{"libelle": "Benne"}', 'Test R2')$$,
  '42501', 'Familles d''inspection reservees a l''administrateur', 'familles d''inspection : administrateur seulement');

SELECT * FROM finish();
ROLLBACK;
