-- Tests (D-165) : simulation et reaffectation proposee, lot 15 (migration
-- 20261207090000_simulation). Droits, hypotheses typees, lecture seule des
-- operations reelles, resultat SIMULATED immuable et rejouable, « non
-- estimable » sans mesure, moteur de projection deterministe, propositions
-- de reaffectation sans application. Tout est annule.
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

SELECT plan(47);

DELETE FROM public.habilitations_requises;
INSERT INTO public.habilitations_requises (type, note) VALUES ('visite_medicale', 'Test D-165');

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-a165-000000000001', 'operations.d165@exemple.invalid'),
  ('00000000-0000-4000-a165-000000000002', 'operations.site.d165@exemple.invalid'),
  ('00000000-0000-4000-a165-000000000003', 'directeur.d165@exemple.invalid'),
  ('00000000-0000-4000-a165-000000000004', 'flotte.d165@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-a165-0000000000a1', 'Mine D-165', 'mine'),
  ('00000000-0000-4000-a165-0000000000a2', 'Depot D-165', 'depot'),
  ('00000000-0000-4000-a165-0000000000a3', 'Autre mine D-165', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-a165-000000000001', 'operations_manager', 'Operations D-165', 'active', NULL),
  ('00000000-0000-4000-a165-000000000002', 'operations_manager', 'Operations autre site D-165', 'active', '00000000-0000-4000-a165-0000000000a3'),
  ('00000000-0000-4000-a165-000000000003', 'director', 'Directeur D-165', 'active', NULL),
  ('00000000-0000-4000-a165-000000000004', 'fleet_manager', 'Flotte sans voyages D-165', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-a165-000000000004', 'trips', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-a165-0000000000d1', 'test_jour_d165', 'Jour D-165', '06:00', '18:00', 165);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-a165-0000000000b1', 'TEST-D165-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-a165-0000000000a1'),
  ('00000000-0000-4000-a165-0000000000b2', 'TEST-D165-2', 'Test', 30, 'tipper', 'active', '00000000-0000-4000-a165-0000000000a1'),
  ('00000000-0000-4000-a165-0000000000e1', 'TEST-D165-CHG', 'Test', 10, 'loader', 'active', '00000000-0000-4000-a165-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, status, site_id) VALUES
  ('00000000-0000-4000-a165-0000000000c1', 'A chauffeur D-165', 'D165-1', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-a165-0000000000a1'),
  ('00000000-0000-4000-a165-0000000000c2', 'B chauffeur D-165', 'D165-2', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-a165-0000000000a1');
INSERT INTO public.habilitations_chauffeur (driver_id, type, libelle, delivre_le) VALUES
  ('00000000-0000-4000-a165-0000000000c1', 'visite_medicale', 'Visite D-165', current_date - 10),
  ('00000000-0000-4000-a165-0000000000c2', 'visite_medicale', 'Visite D-165', current_date - 10);
INSERT INTO public.infrastructures_site (id, site_id, type, code, libelle, geom) VALUES
  ('00000000-0000-4000-a165-0000000000f1', '00000000-0000-4000-a165-0000000000a1', 'route', 'RT-D165', 'Route D-165',
   extensions.st_setsrid(extensions.st_geomfromgeojson('{"type":"LineString","coordinates":[[-8.31,7.89],[-8.29,7.91]]}'), 4326));
-- Voyage reel du shift, prevu sur le camion 1.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, shift_id, etat) VALUES
  ('00000000-0000-4000-a165-000000000101', 'TSIM-D165-1', current_date, '00000000-0000-4000-a165-0000000000b1',
   '00000000-0000-4000-a165-0000000000a1', '00000000-0000-4000-a165-0000000000a2', '00000000-0000-4000-a165-0000000000d1', 'PLANNED');
-- Historique : un chargement mesure (20 min) et une charge pesee, sans retour : temps de cycle non mesure.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, accepted_tonnage) VALUES
  ('00000000-0000-4000-a165-000000000102', 'TSIM-D165-H', current_date - 2, '00000000-0000-4000-a165-0000000000b2',
   '00000000-0000-4000-a165-0000000000a1', '00000000-0000-4000-a165-0000000000a2', 'DELIVERED', 35);
INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine) VALUES
  ('00000000-0000-4000-a165-000000000102', 'ASSIGNED', 'AT_LOADING', (current_date - 2) + time '08:10', 'declare'),
  ('00000000-0000-4000-a165-000000000102', 'AT_LOADING', 'LOADING', (current_date - 2) + time '08:40', 'declare'),
  ('00000000-0000-4000-a165-000000000102', 'LOADING', 'LOADED', (current_date - 2) + time '09:00', 'valide');

SELECT ok((SELECT bool_and(c.relrowsecurity) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace
            AND c.relname IN ('simulation_scenarios', 'simulation_hypotheses', 'simulation_resultats')), 'trois tables sous RLS');

-- 1. Droits
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-a165-000000000003');
SELECT throws_ok($$SELECT public.creer_scenario_simulation('Essai directeur', '00000000-0000-4000-a165-0000000000a1', current_date, NULL)$$,
  '42501', NULL, 'role hors exploitation et dispatch refuse');
SELECT pg_temp.se_connecter('00000000-0000-4000-a165-000000000004');
SELECT throws_ok($$SELECT public.creer_scenario_simulation('Essai flotte', '00000000-0000-4000-a165-0000000000a1', current_date, NULL)$$,
  '42501', NULL, 'fleet_manager sans lecture des voyages refuse');
SELECT pg_temp.se_connecter('00000000-0000-4000-a165-000000000002');
SELECT throws_ok($$SELECT public.creer_scenario_simulation('Essai autre site', '00000000-0000-4000-a165-0000000000a1', current_date, NULL)$$,
  '42501', NULL, 'site hors perimetre refuse (site_permis)');

SELECT pg_temp.se_connecter('00000000-0000-4000-a165-000000000001');
SELECT throws_ok($$SELECT public.creer_scenario_simulation('x', '00000000-0000-4000-a165-0000000000a1', current_date, NULL)$$,
  '22023', NULL, 'nom trop court refuse');
SELECT throws_ok($$INSERT INTO public.simulation_scenarios (nom, site_id, date_base, perimetre, instant_base, auteur)
  VALUES ('Direct', '00000000-0000-4000-a165-0000000000a1', current_date, 'journee', now(), auth.uid())$$,
  '42501', NULL, 'aucune ecriture directe');

CREATE TEMP TABLE sc ON COMMIT DROP AS SELECT public.creer_scenario_simulation('Panne camion 1 a midi', '00000000-0000-4000-a165-0000000000a1',
  current_date, '00000000-0000-4000-a165-0000000000d1', (current_date + time '06:00') AT TIME ZONE 'Africa/Conakry', 'Test D-165') AS id;
SELECT is((SELECT perimetre FROM public.simulation_scenarios WHERE id = (SELECT id FROM sc)), 'shift', 'scenario cree sur le shift');

-- 2. Hypotheses typees
SELECT throws_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'meteo', '{}')$$, '22023', NULL, 'type inconnu refuse');
SELECT throws_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'panne_camion',
  '{"vehicle_id": "00000000-0000-4000-a165-0000000000b1"}')$$, '22023', NULL, 'panne : heure requise');
SELECT throws_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'panne_engin',
  jsonb_build_object('vehicle_id', '00000000-0000-4000-a165-0000000000b1', 'a_partir_de', now()))$$, '22023', NULL, 'panne d''engin sur un camion refusee');
SELECT throws_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'fermeture_zone',
  jsonb_build_object('site_id', '00000000-0000-4000-a165-0000000000a2', 'a_partir_de', now(), 'jusqua', now() - interval '1 hour'))$$,
  '22023', NULL, 'fermeture : fin avant debut refusee');
SELECT lives_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'panne_camion',
  jsonb_build_object('vehicle_id', '00000000-0000-4000-a165-0000000000b1', 'a_partir_de', (current_date + time '12:00') AT TIME ZONE 'Africa/Conakry'))$$,
  'panne du camion 1 a midi');
SELECT lives_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'fermeture_route',
  jsonb_build_object('infrastructure_id', '00000000-0000-4000-a165-0000000000f1', 'a_partir_de', now()))$$, 'fermeture de route sans detour');
SELECT lives_ok($$SELECT public.ajouter_hypothese_simulation((SELECT id FROM sc), 'objectif_modifie', '{"voyages_cible": 5}')$$, 'objectif modifie');
SELECT is((SELECT parametres->>'immatriculation' FROM public.simulation_hypotheses WHERE scenario_id = (SELECT id FROM sc) AND type = 'panne_camion'),
  'TEST-D165-1', 'hypothese normalisee (immatriculation)');

-- 3. Lancement : lecture seule des operations reelles
CREATE TEMP TABLE avant ON COMMIT DROP AS SELECT
  (SELECT count(*) FROM public.trips) AS trips, (SELECT md5(string_agg(t::text, ',' ORDER BY t.id)) FROM public.trips t) AS trips_md5,
  (SELECT count(*) FROM public.decisions_dispatch) AS decisions, (SELECT count(*) FROM public.recommandations_dispatch) AS recos,
  (SELECT count(*) FROM public.immobilisations) AS immos, (SELECT count(*) FROM public.trip_events) AS evenements;
CREATE TEMP TABLE lance ON COMMIT DROP AS SELECT public.lancer_simulation((SELECT id FROM sc)) AS r;
SELECT ok((SELECT a.trips = (SELECT count(*) FROM public.trips) AND a.trips_md5 = (SELECT md5(string_agg(t::text, ',' ORDER BY t.id)) FROM public.trips t)
                  AND a.decisions = (SELECT count(*) FROM public.decisions_dispatch) AND a.recos = (SELECT count(*) FROM public.recommandations_dispatch)
                  AND a.immos = (SELECT count(*) FROM public.immobilisations) AND a.evenements = (SELECT count(*) FROM public.trip_events) FROM avant a),
  'aucune operation reelle modifiee (voyages, decisions, recommandations, immobilisations, journal)');
SELECT is((SELECT count(*)::integer FROM public.simulation_resultats WHERE scenario_id = (SELECT id FROM sc)), 1, 'resultat stocke');
SELECT is((SELECT etiquette || '/' || confiance FROM public.simulation_resultats WHERE scenario_id = (SELECT id FROM sc)), 'SIMULATED/non_estimable',
  'resultat etiquete SIMULATED, confiance non estimable sans temps de cycle mesure');
SELECT is((SELECT r->'resultat'->'scenario'->'totaux'->>'rotations' FROM lance), NULL, 'rotations non estimees (jamais inventees)');
SELECT is((SELECT r->'resultat'->'scenario'->'cycle'->>'nature' FROM lance), 'non_estimable', 'temps de cycle : non estimable');
SELECT is((SELECT (r->'resultat'->'scenario'->'chargement'->>'mesure_min')::numeric FROM lance), 20::numeric, 'temps de chargement mesure repris (D-162)');
SELECT is((SELECT (r->'resultat'->'scenario'->'confiance'->>'part_mesuree_pct')::numeric FROM lance), 67::numeric, 'part mesuree : deux entrees sur trois');
SELECT ok((SELECT r->'resultat'->'scenario'->'hypotheses_appliquees' @> '[{"type": "fermeture_route"}]'
              AND (SELECT h->>'effet' FROM jsonb_array_elements(r->'resultat'->'scenario'->'hypotheses_appliquees') h WHERE h->>'type' = 'fermeture_route') LIKE 'Non estimable%'
            FROM lance), 'fermeture sans lien voyage-route : non estimable');
SELECT is((SELECT (r->'resultat'->'scenario'->'objectif'->>'voyages_cible')::numeric FROM lance), 5::numeric, 'objectif simule applique');
SELECT is((SELECT r->'resultat'->'reference'->'objectif'->>'voyages_cible' FROM lance), NULL, 'reference sans hypothese : objectif reel (aucun)');
-- Un engin reel sans site (commun) peut etre propose : le test ne suppose
-- pas une base vide, il exige un autre camion actif admissible pour le site.
SELECT ok((SELECT p->'propose'->>'camion' FROM lance, jsonb_array_elements(r->'resultat'->'propositions') p WHERE p->>'reference' = 'TSIM-D165-1')
  IN (SELECT registration FROM public.vehicles WHERE status = 'active' AND vehicle_type = 'tipper' AND registration <> 'TEST-D165-1'
        AND (site_id IS NULL OR site_id = '00000000-0000-4000-a165-0000000000a1')),
  'reaffectation proposee du voyage du camion en panne');
SELECT matches((SELECT p->>'application' FROM lance, jsonb_array_elements(r->'resultat'->'propositions') p WHERE p->>'reference' = 'TSIM-D165-1'),
  'Aucune application automatique', 'proposition seulement, application par le dispatcher');
SELECT is((SELECT vehicle_id FROM public.trips WHERE id = '00000000-0000-4000-a165-000000000101'), '00000000-0000-4000-a165-0000000000b1'::uuid,
  'le voyage reel garde son camion');
SELECT is((SELECT (public.rejouer_simulation((SELECT (r->>'resultat_id')::uuid FROM lance))->>'identique')::boolean), true,
  'rejeu sur la base stockee : resultat identique');

-- 4. Retrait d'hypothese, second lancement, lecture sous RLS
SELECT throws_ok($$SELECT public.retirer_hypothese_simulation((SELECT id FROM public.simulation_hypotheses WHERE type = 'objectif_modifie'
  AND scenario_id = (SELECT id FROM sc)), 'x')$$, '22023', NULL, 'retrait : motif requis');
SELECT lives_ok($$SELECT public.retirer_hypothese_simulation((SELECT id FROM public.simulation_hypotheses WHERE type = 'objectif_modifie'
  AND scenario_id = (SELECT id FROM sc)), 'Objectif reel conserve')$$, 'hypothese retiree avec motif');
SELECT is((SELECT (public.lancer_simulation((SELECT id FROM sc))->>'numero')::integer), 2, 'second lancement numerote');
SELECT is((SELECT jsonb_array_length(hypotheses) FROM public.simulation_resultats WHERE scenario_id = (SELECT id FROM sc) AND numero = 2), 2,
  'hypothese retiree exclue du second lancement');
SELECT is((SELECT count(*)::integer FROM public.simulation_hypotheses WHERE scenario_id = (SELECT id FROM sc)), 3, 'hypothese retiree conservee');
SELECT pg_temp.se_connecter('00000000-0000-4000-a165-000000000002');
SELECT is((SELECT count(*)::integer FROM public.simulation_scenarios WHERE id = (SELECT id FROM sc)), 0, 'lecture : scenario hors perimetre invisible');
RESET ROLE;

-- 5. Immuabilite
SELECT throws_ok($$UPDATE public.simulation_resultats SET rotations = 1 WHERE scenario_id = (SELECT id FROM sc)$$, '42501', NULL, 'resultat immuable');
SELECT throws_ok($$DELETE FROM public.simulation_hypotheses WHERE scenario_id = (SELECT id FROM sc)$$, '42501', NULL, 'hypothese jamais supprimee');

-- 6. Moteur de projection (pur, deterministe) sur une base de reference
CREATE TEMP TABLE b ON COMMIT DROP AS SELECT jsonb_build_object(
  'site_id', 's', 'instant', '2001-01-01T06:00:00+00:00', 'debut_fenetre', '2001-01-01T06:00:00+00:00', 'fin_fenetre', '2001-01-01T18:00:00+00:00',
  'camions', '[{"id": "t1", "immatriculation": "T1", "capacite_t": 40, "etat": "disponible"},
               {"id": "t2", "immatriculation": "T2", "capacite_t": 30, "etat": "affecte"},
               {"id": "t3", "immatriculation": "T3", "capacite_t": 40, "etat": "immobilise"}]'::jsonb,
  'engins', '[{"id": "e1", "immatriculation": "E1", "etat": "disponible"}]'::jsonb,
  'destination_principale', '{"id": "d1", "nom": "D1"}'::jsonb,
  'realise', '{"voyages_livres": 0, "tonnes_livrees": 0}'::jsonb,
  'mesures', '{"historique_jours": 14, "temps_cycle": {"mediane_min": 120, "couvertes": 25, "fiabilite_pct": 90},
               "chargement": {"mediane_min": 10}, "temps_cycle_par_destination": {}, "charge_t": {"moyenne_t": 35, "voyages_pesees": 25}}'::jsonb) AS base;
SELECT is((SELECT (public.simulation_projeter(base, '[]')->'totaux'->>'rotations')::numeric FROM b), 12::numeric,
  'reference : 2 camions x plancher(720 / 120) = 12 rotations');
SELECT is((SELECT (public.simulation_projeter(base, '[]')->'totaux'->>'tonnage_t')::numeric FROM b), 420::numeric, 'tonnage = rotations x charge pesee');
SELECT is((SELECT public.simulation_projeter(base, '[]')->'confiance'->>'niveau' FROM b), 'elevee', 'confiance elevee (25 rotations, 90 %)');
SELECT is((SELECT (public.simulation_projeter(base, '[{"id": "h1", "type": "panne_camion", "parametres": {"vehicle_id": "t1", "a_partir_de": "2001-01-01T12:00:00+00:00"}}]')
                     ->'totaux'->>'rotations')::numeric FROM b), 9::numeric, 'panne a midi : 3 + 6 = 9 rotations');
SELECT is((SELECT (public.simulation_projeter(base, '[{"id": "h1", "type": "saturation", "parametres": {"cible": "destination", "attente_supplementaire_min": 30}}]')
                     ->'totaux'->>'rotations')::numeric FROM b), 8::numeric, 'saturation +30 min : cycle 150, 8 rotations');
SELECT is((SELECT (public.simulation_projeter(jsonb_set(base, '{mesures,chargement,mediane_min}', '100'), '[]')->'totaux'->>'file_rotations')::numeric FROM b),
  5::numeric, 'chargement limitant : 12 demandees, 7 chargees, file de 5');
SELECT is((SELECT (public.simulation_projeter(base, '[{"id": "h1", "type": "fermeture_zone", "parametres": {"site_id": "s", "a_partir_de": "2001-01-01T12:00:00+00:00", "jusqua": "2001-01-01T14:00:00+00:00"}}]')
                     ->'totaux'->>'rotations')::numeric FROM b), 10::numeric, 'chargement ferme deux heures : 10 rotations');
SELECT is((SELECT public.simulation_projeter(base, '[{"id": "h1", "type": "changement_destination", "parametres": {"destination_id": "d9", "libelle": "D9"}}]')
                     ->'totaux'->>'rotations' FROM b), NULL, 'destination sans mesure : non estimable');
SELECT is((SELECT (public.simulation_calculer(base, '[{"id": "h1", "type": "ajout_ressource", "parametres": {"categorie": "camion", "nombre": 1, "capacite_t": 50}}]')
                     ->'ecarts'->>'rotations')::numeric FROM b), 6::numeric, 'camion ajoute : +6 rotations par rapport a la reference');
SELECT ok((SELECT public.simulation_calculer(base, '[{"id": "h1", "type": "retard", "parametres": {"duree_min": 15}}]')
               = public.simulation_calculer(base, '[{"id": "h1", "type": "retard", "parametres": {"duree_min": 15}}]') FROM b), 'calcul deterministe');

SELECT * FROM finish();
ROLLBACK;
