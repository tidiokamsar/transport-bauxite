-- Tests (D-163) : dispatch assiste et recommande, lots 13 et 14 (migration
-- 20261205110000_dispatch_recommande). Vue des ressources, recommandation
-- serveur deterministe et expliquee, contraintes bloquantes, journal des
-- recommandations et suivi des decisions humaines, parametres. Tout est annule.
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

SELECT plan(37);

DELETE FROM public.settings WHERE key = 'controle_depart_exige';
DELETE FROM public.habilitations_requises;
INSERT INTO public.habilitations_requises (type, note) VALUES ('visite_medicale', 'Test D-163');
-- Etat initial des parametres D-163 reconstitue pour le test (annule en fin) :
-- la production porte les choix du proprietaire D-164 (contrat non bloquant,
-- poids confirmes), que ce test ne doit ni supposer ni contredire.
UPDATE public.dispatch_reco_parametres SET valeur = 1 WHERE code = 'contrat_exige';
UPDATE public.dispatch_reco_parametres SET a_confirmer = true WHERE groupe IN ('couple', 'besoin');

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-a163-000000000001', 'operations.d163@exemple.invalid'),
  ('00000000-0000-4000-a163-000000000002', 'operations.site.d163@exemple.invalid'),
  ('00000000-0000-4000-a163-000000000003', 'admin.d163@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-a163-0000000000a1', 'Mine D-163', 'mine'),
  ('00000000-0000-4000-a163-0000000000a2', 'Depot D-163', 'depot'),
  ('00000000-0000-4000-a163-0000000000a3', 'Autre mine D-163', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-a163-000000000001', 'operations_manager', 'Operations D-163', 'active', NULL),
  ('00000000-0000-4000-a163-000000000002', 'operations_manager', 'Operations autre site D-163', 'active', '00000000-0000-4000-a163-0000000000a3'),
  ('00000000-0000-4000-a163-000000000003', 'admin', 'Admin D-163', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-a163-0000000000d1', 'test_jour_d163', 'Jour D-163', '06:00', '18:00', 163);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut)
  VALUES ('00000000-0000-4000-a163-0000000000f1', 'TEST-D163-LOC', 'Location D-163', 'location', 'Neemba', 'USD', current_date - 30, 'actif');
-- B1 (40 t) et B2 (30 t) sous contrat ; B5 (50 t) sans contrat ; B3 immobilise.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, contrat_id) VALUES
  ('00000000-0000-4000-a163-0000000000b1', 'TEST-D163-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000f1'),
  ('00000000-0000-4000-a163-0000000000b2', 'TEST-D163-2', 'Test', 30, 'tipper', 'active', '00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000f1'),
  ('00000000-0000-4000-a163-0000000000b3', 'TEST-D163-3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000f1'),
  ('00000000-0000-4000-a163-0000000000b5', 'TEST-D163-5', 'Test', 50, 'tipper', 'active', '00000000-0000-4000-a163-0000000000a1', NULL),
  ('00000000-0000-4000-a163-0000000000e1', 'TEST-D163-CHG', 'Test', 10, 'loader', 'active', '00000000-0000-4000-a163-0000000000a1', NULL);
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description)
  VALUES ('00000000-0000-4000-a163-0000000000b3', now() - interval '1 hour', 'panne', 'loueur', 'Test D-163');
UPDATE public.vehicles SET status = 'active' WHERE id = '00000000-0000-4000-a163-0000000000b3';
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, status, site_id) VALUES
  ('00000000-0000-4000-a163-0000000000c1', 'A chauffeur D-163', 'D163-1', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-a163-0000000000a1'),
  ('00000000-0000-4000-a163-0000000000c2', 'B chauffeur D-163', 'D163-2', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-a163-0000000000a1'),
  ('00000000-0000-4000-a163-0000000000c3', 'C chauffeur non habilite D-163', 'D163-3', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-a163-0000000000a1');
INSERT INTO public.habilitations_chauffeur (driver_id, type, libelle, delivre_le) VALUES
  ('00000000-0000-4000-a163-0000000000c1', 'visite_medicale', 'Visite D-163', current_date - 10),
  ('00000000-0000-4000-a163-0000000000c2', 'visite_medicale', 'Visite D-163', current_date - 10);

-- 1. Parametres
SELECT is((SELECT count(*)::integer FROM public.dispatch_reco_parametres WHERE groupe IN ('couple', 'besoin') AND a_confirmer), 8,
  'huit poids proposes, marques a confirmer');

SELECT pg_temp.se_connecter('00000000-0000-4000-a163-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.definir_parametre_recommandation('poids_capacite', 15, 'x')$$, '22023', NULL, 'parametre : motif exige');
SELECT throws_ok($$SELECT public.definir_parametre_recommandation('poids_inconnu', 15, 'Essai D-163')$$, 'P0002', NULL, 'parametre inconnu refuse');
SELECT throws_ok($$SELECT public.definir_parametre_recommandation('contrat_exige', 2, 'Essai D-163')$$, '22023', NULL, 'reglage hors limites refuse');
SELECT lives_ok($$SELECT public.definir_parametre_recommandation('poids_capacite', 15, 'Confirme par le proprietaire (test)')$$, 'parametre defini par l''administrateur');
SELECT is((SELECT a_confirmer FROM public.dispatch_reco_parametres WHERE code = 'poids_capacite'), false, 'poids confirme');
SELECT is((SELECT count(*)::integer FROM public.dispatch_reco_parametres_journal WHERE code = 'poids_capacite' AND motif = 'Confirme par le proprietaire (test)'), 1, 'changement journalise');

-- 2. Shift prepare : trois voyages vers le depot
SELECT pg_temp.se_connecter('00000000-0000-4000-a163-000000000001');
SELECT throws_ok($$SELECT public.definir_parametre_recommandation('poids_capacite', 10, 'Essai sans droit')$$, '42501', NULL,
  'parametre : droit de parametrage requis');
SELECT lives_ok($$SELECT public.planifier_poste(current_date, '00000000-0000-4000-a163-0000000000d1', '00000000-0000-4000-a163-0000000000a1')$$, 'shift planifie');
SELECT lives_ok($$SELECT public.confirmer_plan_shift(current_date, '00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000d1',
  '00000000-0000-4000-a163-0000000000a2', NULL, 3, 'Test D-163 sans objectif', 0)$$, 'trois voyages prepares');

-- 3. Vue des ressources (niveau 1)
CREATE TEMP TABLE res AS SELECT public.ressources_dispatch(current_date, '00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000d1') AS r;
SELECT is((SELECT c->>'etat' FROM res, jsonb_array_elements(r->'camions') c WHERE c->>'immatriculation' = 'TEST-D163-3'), 'immobilise', 'ressources : camion immobilise');
SELECT is((SELECT c->>'etat' FROM res, jsonb_array_elements(r->'camions') c WHERE c->>'immatriculation' = 'TEST-D163-1'), 'disponible', 'ressources : camion disponible');
SELECT is((SELECT c->>'etat' FROM res, jsonb_array_elements(r->'chauffeurs') c WHERE c->>'nom' = 'C chauffeur non habilite D-163'), 'non_habilite',
  'ressources : chauffeur non habilite');
SELECT is((SELECT (d->>'voyages_shift')::integer FROM res, jsonb_array_elements(r->'destinations') d WHERE d->>'nom' = 'Depot D-163'), 3,
  'ressources : destination et voyages du shift');
SELECT ok((SELECT r ? 'sources' AND r ? 'calcule_le' FROM res), 'ressources : sources et heure du calcul');
SELECT throws_ok($$SELECT public.ressources_dispatch(current_date, '00000000-0000-4000-a163-0000000000a1', NULL)$$, '22023', NULL, 'ressources : shift requis');

-- 4. Recommandation serveur (niveau 2)
CREATE TEMP TABLE reco AS SELECT public.recommander_affectations('00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000d1', current_date) AS r;
SELECT is((SELECT jsonb_array_length(r->'recommandations') FROM reco), 2, 'deux recommandations (deux couples camion et chauffeur possibles)');
SELECT is((SELECT r->'recommandations'->0->>'camion' FROM reco), 'TEST-D163-1', 'premier besoin : camion de plus forte capacite sous contrat');
SELECT is((SELECT r->'recommandations'->0->>'chauffeur' FROM reco), 'A chauffeur D-163', 'chauffeur libre et habilite, par nom');
SELECT is((SELECT r->'recommandations'->0->>'engin' FROM reco), 'TEST-D163-CHG', 'engin de chargement retenu');
SELECT ok((SELECT r->'camions_ecartes' @> '[{"camion": "TEST-D163-5"}]' AND r->'camions_ecartes' @> '[{"camion": "TEST-D163-3"}]' FROM reco),
  'camion sans contrat et camion immobilise ecartes (le plus gros n''est pas retenu)');
SELECT matches((SELECT c->>'raison' FROM reco, jsonb_array_elements(r->'camions_ecartes') c WHERE c->>'camion' = 'TEST-D163-5'), 'contrat',
  'raison de l''ecart nommee');
SELECT is((SELECT r->'sans_recommandation'->0->>'raison' FROM reco), 'Plus de couple camion et chauffeur disponible pour ce shift',
  'troisieme besoin sans recommandation, raison donnee');
SELECT is((SELECT c->>'sens' FROM reco, jsonb_array_elements(r->'recommandations'->0->'criteres') c WHERE c->>'code' = 'approche'), 'non_evalue',
  'approche inconnue : non evaluee, jamais supposee');
SELECT matches((SELECT r->'recommandations'->0->>'temps_source' FROM reco), '^inconnu', 'temps de cycle non mesure : inconnu');
SELECT is((SELECT (r->'recommandations'->0->>'derogation_tare_requise')::boolean FROM reco), true, 'tare absente : derogation signalee');
SELECT ok((SELECT r->'recommandations'->0->'alternatives' @> '[{"camion": "TEST-D163-2"}]' FROM reco), 'alternative classee presentee');
SELECT is((SELECT count(*)::integer FROM public.recommandations_dispatch WHERE site_id = '00000000-0000-4000-a163-0000000000a1' AND statut = 'proposee'), 2,
  'journal : deux recommandations proposees');
SELECT is((public.recommander_affectations('00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000d1', current_date))->'recommandations',
  (SELECT r->'recommandations' FROM reco), 'deterministe : meme calcul, memes recommandations, memes identifiants');

-- 5. Decision humaine
SELECT lives_ok($$SELECT public.affecter_voyage(
  (SELECT (r->'recommandations'->0->>'trip_id')::uuid FROM reco), 'acceptee',
  '00000000-0000-4000-a163-0000000000b1', '00000000-0000-4000-a163-0000000000c1', '00000000-0000-4000-a163-0000000000e1',
  (SELECT r->'recommandations'->0->'instantane' FROM reco), NULL, 0, 'Derogation tare : test D-163')$$, 'recommandation acceptee par affecter_voyage');
SELECT is((SELECT statut FROM public.recommandations_dispatch WHERE id = (SELECT (r->'recommandations'->0->>'recommandation_id')::uuid FROM reco)),
  'acceptee', 'journal : recommandation acceptee, rattachee a la decision');
SELECT throws_ok($$SELECT public.ecarter_recommandation((SELECT (r->'recommandations'->1->>'recommandation_id')::uuid FROM reco), 'non')$$,
  '22023', NULL, 'ecarter : motif exige');
SELECT lives_ok($$SELECT public.affecter_voyage(
  (SELECT (r->'recommandations'->1->>'trip_id')::uuid FROM reco), 'modifiee',
  '00000000-0000-4000-a163-0000000000b5', '00000000-0000-4000-a163-0000000000c2', '00000000-0000-4000-a163-0000000000e1',
  (SELECT r->'recommandations'->1->'instantane' FROM reco), 'Camion de 50 t disponible, contrat en cours de signature', 0, 'Derogation tare : test D-163')$$,
  'decision differente de la recommandation, motivee');
SELECT is((SELECT statut || ' / ' || (ecart ? 'camion')::text FROM public.recommandations_dispatch
            WHERE id = (SELECT (r->'recommandations'->1->>'recommandation_id')::uuid FROM reco)),
  'divergente / true', 'journal : decision divergente avec son ecart et son motif');
SELECT throws_ok($$UPDATE public.recommandations_dispatch SET motif = 'reecriture' WHERE site_id = '00000000-0000-4000-a163-0000000000a1'$$,
  '42501', NULL, 'journal non modifiable directement');
SELECT is((SELECT nombre FROM public.bilan_recommandations(current_date, current_date, '00000000-0000-4000-a163-0000000000a1') WHERE statut = 'acceptee'), 1,
  'bilan : recommandations et decisions humaines comparees');

-- 6. Perimetre
SELECT pg_temp.se_connecter('00000000-0000-4000-a163-000000000002');
SELECT throws_ok($$SELECT public.recommander_affectations('00000000-0000-4000-a163-0000000000a1', '00000000-0000-4000-a163-0000000000d1', current_date)$$,
  '42501', NULL, 'recommandation refusee hors perimetre');

SELECT * FROM finish();
ROLLBACK;
