-- Tests D-244 (migration 20270114090000) : previsions et optimisation.
-- (1) Seuils : sous le seuil, « donnees insuffisantes (N sur M requis) » et
-- aucune valeur publiee. (2) Les donnees d'exemple (dec0de00-, DEMO-) sont
-- exclues du mode reel et lues seules, etiquetees EXEMPLE, en mode exemple.
-- (3) Aucune ecriture metier automatique : les previsions et la proposition
-- optimisee ne modifient ni voyages ni decisions ; seule l'acceptation par un
-- humain passe par affecter_voyage. (4) Parametres et intervalles ecrits par
-- l'administrateur, journalises. Jeu isole, tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;

SELECT plan(43);

DELETE FROM public.settings WHERE key = 'controle_depart_exige';
DELETE FROM public.habilitations_requises;
UPDATE public.dispatch_reco_parametres SET valeur = 1 WHERE code = 'contrat_exige';
-- Valeurs par defaut D-244 reconstituees pour le test (annule en fin).
UPDATE public.previsions_parametres SET valeur = 14 WHERE code = 'production_seuil_jours';
UPDATE public.previsions_parametres SET valeur = 28 WHERE code IN ('production_fenetre_jours', 'carburant_fenetre_jours', 'maintenance_fenetre_jours', 'cycle_fenetre_jours');
UPDATE public.previsions_parametres SET valeur = 10 WHERE code = 'cycle_seuil_rotations';
UPDATE public.previsions_parametres SET valeur = 14 WHERE code = 'carburant_seuil_jours';
UPDATE public.previsions_parametres SET valeur = 7 WHERE code = 'maintenance_seuil_jours';
UPDATE public.previsions_parametres SET valeur = 90 WHERE code = 'maintenance_alerte_pourcent';
UPDATE public.previsions_parametres SET valeur = 60 WHERE code = 'dispatch_poids_attente';
UPDATE public.previsions_parametres SET valeur = 40 WHERE code = 'dispatch_poids_equilibre';

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b258-000000000001', 'operations.t258@exemple.invalid'),
  ('00000000-0000-4000-b258-000000000002', 'admin.t258@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b258-000000000001', 'operations_manager', 'Operations T258', 'active', NULL),
  ('00000000-0000-4000-b258-000000000002', 'admin', 'Admin T258', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b258-000000000001'::uuid, m, CASE WHEN m = 'trips' THEN 'ecriture' ELSE 'lecture' END
  FROM unnest(ARRAY['trips', 'planning', 'maintenance', 'vehicles', 'fuel', 'settings']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

-- Site reel A (mine), depot D ; site d'exemple X (prefixe dec0de00-).
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b258-0000000000a1', 'Mine T258', 'mine'),
  ('00000000-0000-4000-b258-0000000000a2', 'Depot T258', 'depot'),
  ('dec0de00-0000-4000-b258-0000000000a9', 'DEMO-Mine T258 (exemple)', 'mine');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-b258-0000000000d1', 'test_jour_t258', 'Jour T258', '06:00', '18:00', 258);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut)
  VALUES ('00000000-0000-4000-b258-0000000000f1', 'TEST-T258-LOC', 'Location T258', 'location', 'Neemba', 'USD', current_date - 30, 'actif');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, contrat_id) VALUES
  ('00000000-0000-4000-b258-0000000000b1', 'T258-1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b258-0000000000a1', '00000000-0000-4000-b258-0000000000f1'),
  ('00000000-0000-4000-b258-0000000000b2', 'T258-2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b258-0000000000a1', '00000000-0000-4000-b258-0000000000f1'),
  ('00000000-0000-4000-b258-0000000000e1', 'T258-CHG', 'Test', 10, 'loader', 'active', '00000000-0000-4000-b258-0000000000a1', NULL),
  ('dec0de00-0000-4000-b258-0000000000b9', 'DEMO-T258-9', 'Exemple', 40, 'tipper', 'active', 'dec0de00-0000-4000-b258-0000000000a9', NULL);
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, status, site_id) VALUES
  ('00000000-0000-4000-b258-0000000000c1', 'A chauffeur T258', 'T258-1', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-b258-0000000000a1'),
  ('00000000-0000-4000-b258-0000000000c2', 'B chauffeur T258', 'T258-2', 'C', current_date + 100, current_date - 100, 'active', '00000000-0000-4000-b258-0000000000a1');

-- Historique : 3 jours reels livres au site A ; 20 jours d'exemple au site X.
INSERT INTO public.trips (reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, shift_id, etat, accepted_tonnage)
SELECT 'T258-H' || k, current_date - k, '00000000-0000-4000-b258-0000000000b1', '00000000-0000-4000-b258-0000000000a1',
       '00000000-0000-4000-b258-0000000000a2', '00000000-0000-4000-b258-0000000000d1', 'ACCEPTED', 40
  FROM generate_series(1, 3) k;
INSERT INTO public.trips (reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, shift_id, etat, accepted_tonnage)
SELECT 'DEMO-T258-H' || k, current_date - k, 'dec0de00-0000-4000-b258-0000000000b9', 'dec0de00-0000-4000-b258-0000000000a9',
       '00000000-0000-4000-b258-0000000000a2', '00000000-0000-4000-b258-0000000000d1', 'ACCEPTED', 40
  FROM generate_series(1, 20) k;

-- Releves et entretien de T258-1 : intervalle 10 000 km, entretien il y a 20 jours a 1 000 km.
INSERT INTO public.releves_compteur (vehicle_id, moment, valeur_km, releve_le, source) VALUES
  ('00000000-0000-4000-b258-0000000000b1', 'autre', 1000, now() - interval '21 days', 'saisie'),
  ('00000000-0000-4000-b258-0000000000b1', 'autre', 5000, now() - interval '10 days', 'saisie'),
  ('00000000-0000-4000-b258-0000000000b1', 'autre', 10200, now() - interval '1 day', 'saisie');
INSERT INTO public.immobilisations (vehicle_id, debut, fin, cause, imputation, description, statut) VALUES
  ('00000000-0000-4000-b258-0000000000b1', now() - interval '20 days 4 hours', now() - interval '20 days', 'maintenance_planifiee', 'loueur', 'Vidange T258', 'cloturee');
UPDATE public.vehicles SET status = 'active' WHERE id = '00000000-0000-4000-b258-0000000000b1';

-- Carburant : cuve reelle avec inventaire et deux jours de distribution ; cuve d'exemple.
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-b258-0000000000d5', 'T258-C', 'Cuve T258', 'cuve_fixe', '00000000-0000-4000-b258-0000000000a1', 10000),
  ('dec0de00-0000-4000-b258-0000000000d9', 'DEMO-T258-C', 'Cuve exemple T258', 'cuve_fixe', 'dec0de00-0000-4000-b258-0000000000a9', 10000);
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, statut) VALUES
  ('00000000-0000-4000-b258-000000000301', '00000000-0000-4000-b258-0000000000d5', now() - interval '5 days', 5000, 'jauge', 'valide');
INSERT INTO public.fuel_transactions (id, transaction_date, vehicle_id, volume_liters, unit_price, total_cost, reference, site_id) VALUES
  ('00000000-0000-4000-b258-000000000401', current_date - 3, '00000000-0000-4000-b258-0000000000b1', 300, 0, 0, 'FT-T258-1', '00000000-0000-4000-b258-0000000000a1'),
  ('00000000-0000-4000-b258-000000000402', current_date - 2, '00000000-0000-4000-b258-0000000000b1', 200, 0, 0, 'FT-T258-2', '00000000-0000-4000-b258-0000000000a1');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, inventaire_id, fuel_transaction_id, statut) VALUES
  ('00000000-0000-4000-b258-0000000000d5', 'ajustement_inventaire', 5000, now() - interval '5 days', '00000000-0000-4000-b258-000000000301', NULL, 'valide'),
  ('00000000-0000-4000-b258-0000000000d5', 'distribution', -300, now() - interval '3 days', NULL, '00000000-0000-4000-b258-000000000401', 'valide'),
  ('00000000-0000-4000-b258-0000000000d5', 'distribution', -200, now() - interval '2 days', NULL, '00000000-0000-4000-b258-000000000402', 'valide');

-- 1. Structure et droits
SELECT ok((SELECT bool_and(relrowsecurity) FROM pg_class WHERE oid IN ('public.previsions_parametres'::regclass,
  'public.intervalles_entretien'::regclass, 'public.propositions_optimisees'::regclass, 'public.previsions_parametres_journal'::regclass)),
  'RLS active sur les tables D-244');
SELECT ok(NOT has_table_privilege('authenticated', 'public.propositions_optimisees', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.intervalles_entretien', 'INSERT')
  AND NOT has_table_privilege('authenticated', 'public.previsions_parametres', 'UPDATE'),
  'aucune ecriture directe : fonctions serveur seulement');
SELECT ok((SELECT NOT bool_or(a_confirmer) FROM public.previsions_parametres), 'seuils et poids valides par le proprietaire (D-245)');
SELECT ok((SELECT count(*) >= 19 FROM public.previsions_parametres_journal WHERE motif LIKE '%D-245%'), 'validation D-245 tracee au journal');
SELECT ok(public.prevision_exemple(ARRAY['dec0de00-0000-4000-b258-0000000000a9'::uuid], NULL), 'identifiant dec0de00- : exemple');
SELECT ok(public.prevision_exemple(ARRAY['00000000-0000-4000-b258-0000000000a1'::uuid], 'DEMO-X'), 'reference DEMO- : exemple');
SELECT ok(NOT public.prevision_exemple(ARRAY['00000000-0000-4000-b258-0000000000a1'::uuid], 'T258-H1'), 'ligne reelle : pas exemple');

SELECT pg_temp.se_connecter('00000000-0000-4000-b258-000000000001');
SET LOCAL ROLE authenticated;

-- Etat metier avant tout calcul (aucune ecriture metier attendue).
CREATE TEMP TABLE avant AS SELECT
  (SELECT count(*) FROM public.trips) AS voyages,
  (SELECT md5(string_agg(t.id::text || t.etat || coalesce(t.vehicle_id::text, '') || coalesce(t.driver_id::text, ''), ',' ORDER BY t.id)) FROM public.trips t) AS empreinte,
  (SELECT count(*) FROM public.decisions_dispatch) AS decisions,
  (SELECT count(*) FROM public.recommandations_dispatch) AS recos,
  (SELECT count(*) FROM public.immobilisations) AS immos,
  (SELECT count(*) FROM public.mouvements_carburant) AS mouvements;

-- 2. Production : seuil non atteint, exemple exclu
CREATE TEMP TABLE p_reel AS SELECT public.prevision_production('00000000-0000-4000-b258-0000000000a1') AS r;
SELECT is((SELECT (r->'seuil'->>'atteint')::boolean FROM p_reel), false, 'production : seuil de 14 jours non atteint');
SELECT is((SELECT r->>'message' FROM p_reel), 'Donnees insuffisantes (3 jours sur 14 requis)', 'production : message N sur M');
SELECT ok((SELECT bool_and(l->'tonnes_par_jour' = 'null'::jsonb AND l->'jours' = 'null'::jsonb) FROM p_reel, jsonb_array_elements(r->'lignes') l),
  'production : aucune valeur publiee sous le seuil');
SELECT ok((SELECT r ? 'periode' AND r ? 'source' AND r ? 'calcule_le' AND r->>'etiquette' = 'REEL' FROM p_reel), 'production : periode, source, heure, etiquette');
SELECT is((SELECT (r->'seuil'->>'observe')::integer FROM (SELECT public.prevision_production('dec0de00-0000-4000-b258-0000000000a9') AS r) x), 0,
  'production : mode reel, donnees d''exemple exclues');
CREATE TEMP TABLE p_ex AS SELECT public.prevision_production('dec0de00-0000-4000-b258-0000000000a9', 'exemple') AS r;
SELECT is((SELECT r->>'etiquette' FROM p_ex), 'EXEMPLE', 'production : mode exemple etiquete');
SELECT is((SELECT (l->>'tonnes_par_jour')::numeric FROM p_ex, jsonb_array_elements(r->'lignes') l WHERE (l->>'total')::boolean), 40.0,
  'production : mode exemple au seuil, moyenne mobile publiee');
SELECT is((SELECT jsonb_array_length(l->'jours') FROM p_ex, jsonb_array_elements(r->'lignes') l WHERE (l->>'total')::boolean), 7, 'production : 7 jours prevus');
SELECT is((SELECT (r->'seuil'->>'observe')::integer FROM (SELECT public.prevision_production('00000000-0000-4000-b258-0000000000a1', 'exemple') AS r) x), 0,
  'production : mode exemple, donnees reelles exclues');
SELECT throws_ok($$SELECT public.prevision_production(NULL, 'simule')$$, '22023', NULL, 'mode inconnu refuse');

-- 3. Temps de cycle : aucune rotation mesuree
SELECT is((SELECT r->>'message' FROM (SELECT public.prevision_temps_cycle('00000000-0000-4000-b258-0000000000a1') AS r) x),
  'Donnees insuffisantes (0 rotations sur 10 requis)', 'cycle : aucune rotation mesuree, jamais estimee');

-- 4. Maintenance : sans intervalle, puis intervalle saisi par l'administrateur
CREATE TEMP TABLE m1 AS SELECT public.prevision_maintenance() AS r;
SELECT is((SELECT l->>'statut' FROM m1, jsonb_array_elements(r->'lignes') l WHERE l->>'engin' = 'T258-1'), 'sans_intervalle',
  'maintenance : aucun intervalle invente');
SELECT ok(NOT EXISTS (SELECT 1 FROM m1, jsonb_array_elements(r->'lignes') l WHERE l->>'engin' = 'DEMO-T258-9'), 'maintenance : engin d''exemple exclu');
SELECT throws_ok($$SELECT public.definir_intervalle_entretien('00000000-0000-4000-b258-0000000000b1', NULL, 10000, NULL, true, 'Constructeur')$$,
  '42501', NULL, 'intervalle : administrateur ou parametrage en ecriture requis');

SELECT pg_temp.se_connecter('00000000-0000-4000-b258-000000000002');
SELECT throws_ok($$SELECT public.definir_intervalle_entretien('00000000-0000-4000-b258-0000000000b1', 'tipper', 10000, NULL, true, 'Constructeur')$$,
  '22023', NULL, 'intervalle : engin ou type, pas les deux');
SELECT lives_ok($$SELECT public.definir_intervalle_entretien('00000000-0000-4000-b258-0000000000b1', NULL, 10000, NULL, true, 'Constructeur (test)')$$,
  'intervalle saisi par l''administrateur');
SELECT throws_ok($$SELECT public.definir_parametre_prevision('production_seuil_jours', 2.5, 'Essai T258')$$, '22023', NULL, 'parametre : entier exige');
SELECT lives_ok($$SELECT public.definir_parametre_prevision('production_seuil_jours', 3, 'Seuil abaisse pour le test')$$, 'parametre defini par l''administrateur');
SELECT is((SELECT count(*)::integer FROM public.previsions_parametres_journal WHERE code = 'production_seuil_jours' AND motif = 'Seuil abaisse pour le test'), 1,
  'parametre : changement journalise');
SELECT throws_ok($$UPDATE public.previsions_parametres_journal SET motif = 'x'$$, '42501', NULL, 'journal des parametres non modifiable');

SELECT pg_temp.se_connecter('00000000-0000-4000-b258-000000000001');
CREATE TEMP TABLE m2 AS SELECT public.prevision_maintenance() AS r;
SELECT is((SELECT l->>'statut' || ' ' || (l->>'consomme_pourcent') FROM m2, jsonb_array_elements(r->'lignes') l WHERE l->>'engin' = 'T258-1'), 'a_planifier 92.0',
  'maintenance : 9 200 km sur 10 000 depuis l''entretien, a planifier');
SELECT ok((SELECT (l->>'echeance_prevue')::date BETWEEN current_date AND current_date + 3 FROM m2, jsonb_array_elements(r->'lignes') l WHERE l->>'engin' = 'T258-1'),
  'maintenance : echeance datee au rythme d''usage');
SELECT is((SELECT (r->'seuil'->>'atteint')::boolean FROM (SELECT public.prevision_production('00000000-0000-4000-b258-0000000000a1') AS r) x), true,
  'production : seuil parametre (3 jours) atteint, prevision publiee');

-- 5. Carburant : jours de sortie insuffisants, cuve d'exemple exclue
CREATE TEMP TABLE c1 AS SELECT public.prevision_carburant('00000000-0000-4000-b258-0000000000a1') AS r;
SELECT is((SELECT l->>'message' FROM c1, jsonb_array_elements(r->'lignes'->'cuves') l WHERE l->>'stockage_id' = '00000000-0000-4000-b258-0000000000d5'),
  'Donnees insuffisantes (2 jours de sortie sur 14 requis)', 'carburant : epuisement non date sous le seuil');
SELECT is((SELECT (l->>'solde_litres')::numeric FROM c1, jsonb_array_elements(r->'lignes'->'cuves') l WHERE l->>'stockage_id' = '00000000-0000-4000-b258-0000000000d5'),
  4500::numeric, 'carburant : solde de la cuve depuis l''inventaire');
SELECT is((SELECT count(*)::integer FROM (SELECT public.prevision_carburant() AS r) x, jsonb_array_elements(r->'lignes'->'cuves') l WHERE l->>'cuve' LIKE 'DEMO-%'), 0,
  'carburant : cuve d''exemple exclue du mode reel');

-- 6. Dispatch : proposition optimisee, aucune affectation automatique
SELECT lives_ok($$SELECT public.planifier_poste(current_date, '00000000-0000-4000-b258-0000000000d1', '00000000-0000-4000-b258-0000000000a1')$$, 'shift planifie');
SELECT lives_ok($$SELECT public.confirmer_plan_shift(current_date, '00000000-0000-4000-b258-0000000000a1', '00000000-0000-4000-b258-0000000000d1',
  '00000000-0000-4000-b258-0000000000a2', NULL, 2, 'Test T258', 0)$$, 'deux voyages prepares');
DELETE FROM avant;
INSERT INTO avant SELECT
  (SELECT count(*) FROM public.trips),
  (SELECT md5(string_agg(t.id::text || t.etat || coalesce(t.vehicle_id::text, '') || coalesce(t.driver_id::text, ''), ',' ORDER BY t.id)) FROM public.trips t),
  (SELECT count(*) FROM public.decisions_dispatch), (SELECT count(*) FROM public.recommandations_dispatch),
  (SELECT count(*) FROM public.immobilisations), (SELECT count(*) FROM public.mouvements_carburant);
CREATE TEMP TABLE opt AS SELECT public.proposer_dispatch_optimise('00000000-0000-4000-b258-0000000000a1', '00000000-0000-4000-b258-0000000000d1') AS r;
SELECT is((SELECT jsonb_array_length(r->'propositions') FROM opt), 2, 'dispatch : deux propositions (deux couples)');
SELECT is((SELECT count(*)::integer FROM public.propositions_optimisees WHERE site_id = '00000000-0000-4000-b258-0000000000a1' AND statut = 'proposee'), 2,
  'dispatch : propositions journalisees');
SELECT ok((SELECT a.voyages = (SELECT count(*) FROM public.trips)
              AND a.empreinte = (SELECT md5(string_agg(t.id::text || t.etat || coalesce(t.vehicle_id::text, '') || coalesce(t.driver_id::text, ''), ',' ORDER BY t.id)) FROM public.trips t)
              AND a.decisions = (SELECT count(*) FROM public.decisions_dispatch)
              AND a.recos = (SELECT count(*) FROM public.recommandations_dispatch)
              AND a.immos = (SELECT count(*) FROM public.immobilisations)
              AND a.mouvements = (SELECT count(*) FROM public.mouvements_carburant) FROM avant a),
  'aucune ecriture metier : voyages, decisions, recommandations, immobilisations et carburant inchanges');
SELECT is((public.proposer_dispatch_optimise('00000000-0000-4000-b258-0000000000a1', '00000000-0000-4000-b258-0000000000d1'))->'propositions',
  (SELECT r->'propositions' FROM opt), 'dispatch : deterministe, memes propositions et identifiants');
SELECT lives_ok($$SELECT public.accepter_proposition_optimisee((SELECT (r->'propositions'->0->>'proposition_id')::uuid FROM opt), 0, 'Derogation tare : test T258')$$,
  'dispatch : acceptation humaine par affecter_voyage');
SELECT is((SELECT p.statut || ' ' || t.etat FROM public.propositions_optimisees p JOIN public.trips t ON t.id = p.trip_id
            WHERE p.id = (SELECT (r->'propositions'->0->>'proposition_id')::uuid FROM opt)), 'acceptee ASSIGNED',
  'dispatch : proposition acceptee, rattachee a la decision, voyage affecte');
SELECT throws_ok($$SELECT public.ecarter_proposition_optimisee((SELECT (r->'propositions'->1->>'proposition_id')::uuid FROM opt), 'non')$$,
  '22023', NULL, 'dispatch : ecarter exige un motif');
SELECT lives_ok($$SELECT public.ecarter_proposition_optimisee((SELECT (r->'propositions'->1->>'proposition_id')::uuid FROM opt), 'Chauffeur en formation ce matin')$$,
  'dispatch : proposition ecartee avec motif');

SELECT * FROM finish();
ROLLBACK;
