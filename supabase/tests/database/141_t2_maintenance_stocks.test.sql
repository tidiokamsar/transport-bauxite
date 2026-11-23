-- Tests T2-10 et T2-11 (D-200 proposee) : ordres de travail, plans
-- preventifs, articles et depots par fonctions serveur. Droit refuse,
-- perimetre de site, transitions d'etat, motif exige, archivage refuse avec
-- du stock en depot, journal. Tout est annule.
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

SELECT plan(30);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b141-0000000000a1', 'Mine T141', 'mine'),
  ('00000000-0000-4000-b141-0000000000a2', 'Port T141', 'port');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b141-000000000001', 'direction.t141@exemple.invalid'),
  ('00000000-0000-4000-b141-000000000002', 'borne.t141@exemple.invalid'),
  ('00000000-0000-4000-b141-000000000003', 'comptable.t141@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b141-000000000001', 'director', 'Direction T141', 'active', NULL),
  ('00000000-0000-4000-b141-000000000002', 'director', 'Direction bornee T141', 'active', '00000000-0000-4000-b141-0000000000a1'),
  ('00000000-0000-4000-b141-000000000003', 'accountant', 'Comptable T141', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b141-0000000000e1', 'T141-A', 'Camion T141', 40, 'tipper', '00000000-0000-4000-b141-0000000000a1'),
  ('00000000-0000-4000-b141-0000000000e2', 'T141-B', 'Camion T141', 40, 'tipper', '00000000-0000-4000-b141-0000000000a2');

SELECT ok(NOT has_function_privilege('authenticated', 'public.avancer_ordre_travail(uuid, boolean)', 'execute'),
  'transition interne non executable par authenticated');

-- Droit refuse (comptable : lecture seule).
SELECT pg_temp.se_connecter('00000000-0000-4000-b141-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_ordre_travail(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e1","title":"Freins","description":"Freins","maintenance_type":"corrective"}'::jsonb) $$,
  '42501', NULL, 'sans ecriture maintenance : ordre refuse');
SELECT throws_ok($$ SELECT public.definir_article_stock(NULL, '{"item_code":"A141","name":"Filtre"}'::jsonb) $$,
  '42501', NULL, 'comptable sans ecriture stock : article refuse');
RESET ROLE;

-- Ordres de travail : profil borne au site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b141-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_ordre_travail(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e2","title":"Pneu","description":"Pneu","maintenance_type":"corrective"}'::jsonb) $$,
  '42501', NULL, 'profil borne : ordre sur un engin d''un autre site refuse');
SELECT throws_ok($$ SELECT public.definir_ordre_travail(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e1","title":"Pneu","description":"Pneu","maintenance_type":"corrective","status":"completed"}'::jsonb) $$,
  '42501', NULL, 'statut non saisissable (liste blanche)');
CREATE TEMP TABLE o141 AS SELECT public.definir_ordre_travail(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e1","title":"Pneu creve","description":"Remplacement pneu avant","maintenance_type":"corrective","workshop":"internal"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_ordre_travail((SELECT id FROM o141), '{"actual_cost":150000}'::jsonb) $$,
  '22023', NULL, 'modification d''un ordre sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_ordre_travail((SELECT id FROM o141), '{"labor_hours":2}'::jsonb, 'Temps constate') $$,
  'modification motivee');
SELECT throws_ok($$ SELECT public.definir_ordre_travail((SELECT id FROM o141), '{"vehicle_id":"00000000-0000-4000-b141-0000000000e2"}'::jsonb, 'Erreur d''engin') $$,
  '42501', NULL, 'transfert vers un engin hors perimetre refuse');
SELECT throws_ok($$ SELECT public.cloturer_ordre_travail((SELECT id FROM o141)) $$,
  '22023', NULL, 'un ordre ouvert ne se termine pas');
SELECT lives_ok($$ SELECT public.demarrer_ordre_travail((SELECT id FROM o141)) $$, 'demarrage');
SELECT throws_ok($$ SELECT public.demarrer_ordre_travail((SELECT id FROM o141)) $$,
  '22023', NULL, 'un ordre en cours ne redemarre pas');
SELECT lives_ok($$ SELECT public.cloturer_ordre_travail((SELECT id FROM o141)) $$, 'cloture');
RESET ROLE;
SELECT is((SELECT status::text || '|' || (completion_date = current_date)::text || '|' || (started_at IS NOT NULL)::text
              || '|' || (requested_by = '00000000-0000-4000-b141-000000000002')::text || '|' || (work_order_number IS NOT NULL)::text
             FROM public.maintenance_orders WHERE id = (SELECT id FROM o141)), 'completed|true|true|true|true',
  'ordre termine, dates serveur, demandeur et numero poses par les declencheurs');
SELECT is((SELECT string_agg(operation, ',' ORDER BY le) FROM public.journal_referentiels
            WHERE table_cible = 'maintenance_orders' AND ligne_id = (SELECT id FROM o141)::text),
  'creation,modification,demarrage,cloture', 'journal de l''ordre');

-- Plans preventifs.
SELECT pg_temp.se_connecter('00000000-0000-4000-b141-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE p141 AS SELECT public.definir_plan_preventif(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e1","title":"Vidange","maintenance_type":"vidange","interval_km":10000,"last_maintenance_km":50000}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_plan_preventif(NULL,
  '{"vehicle_id":"00000000-0000-4000-b141-0000000000e2","title":"Vidange","maintenance_type":"vidange","interval_days":90}'::jsonb) $$,
  '42501', NULL, 'profil borne : planning d''un engin d''un autre site refuse');
SELECT throws_ok($$ SELECT public.definir_plan_preventif((SELECT id FROM p141), '{"interval_km":12000}'::jsonb) $$,
  '22023', NULL, 'modification d''un planning sans motif refusee');
SELECT throws_ok($$ SELECT public.changer_statut_plan_preventif((SELECT id FROM p141), false, '') $$,
  '22023', NULL, 'desactivation sans motif refusee');
SELECT lives_ok($$ SELECT public.changer_statut_plan_preventif((SELECT id FROM p141), false, 'Engin restitue') $$,
  'desactivation motivee');
RESET ROLE;
SELECT is((SELECT next_service_km::int || '|' || is_active::text FROM public.maintenance_schedules WHERE id = (SELECT id FROM p141)),
  '60000|false', 'echeance calculee par le serveur, planning desactive');

-- Articles et depots.
SELECT pg_temp.se_connecter('00000000-0000-4000-b141-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_article_stock(NULL, '{"item_code":"A141","name":"Filtre","quantity_in_stock":10}'::jsonb) $$,
  '42501', NULL, 'quantite en stock non saisissable');
CREATE TEMP TABLE a141 AS SELECT public.definir_article_stock(NULL, '{"item_code":"A141","name":"Filtre a huile","unit_price":45000}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_depot(NULL, '{"code":"D141B","name":"Magasin port T141","site_id":"00000000-0000-4000-b141-0000000000a2"}'::jsonb) $$,
  '42501', NULL, 'profil borne : depot d''un autre site refuse');
CREATE TEMP TABLE w141 AS SELECT public.definir_depot(NULL, '{"code":"D141","name":"Magasin mine T141","site_id":"00000000-0000-4000-b141-0000000000a1"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_depot((SELECT id FROM w141), '{"site_id":"00000000-0000-4000-b141-0000000000a2"}'::jsonb, 'Demenagement') $$,
  '42501', NULL, 'site d''un depot fige (liste blanche)');
SELECT throws_ok($$ SELECT public.definir_article_stock((SELECT id FROM a141), '{"unit_price":47000}'::jsonb) $$,
  '22023', NULL, 'modification d''un article sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_article_stock((SELECT id FROM a141), '{"unit_price":47000}'::jsonb, 'Nouveau tarif fournisseur') $$,
  'modification d''un article motivee');
RESET ROLE;
-- Stock en depot (entree posee hors API).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.stock_movements (movement_number, movement_type, stock_item_id, quantity, to_warehouse_id)
VALUES ('MS-T141-1', 'entry', (SELECT id FROM a141), 5, (SELECT id FROM w141));
SELECT pg_temp.se_connecter('00000000-0000-4000-b141-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.changer_statut_article_stock((SELECT id FROM a141), false, 'Article obsolete') $$,
  '22023', NULL, 'archivage refuse tant qu''un depot detient l''article');
CREATE TEMP TABLE a141b AS SELECT public.definir_article_stock(NULL, '{"item_code":"A141B","name":"Joint"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.changer_statut_article_stock((SELECT id FROM a141b), false, NULL) $$,
  '22023', NULL, 'archivage sans motif refuse');
SELECT lives_ok($$ SELECT public.changer_statut_article_stock((SELECT id FROM a141b), false, 'Doublon') $$,
  'archivage motive d''un article sans stock');
SELECT throws_ok($$ SELECT public.definir_article_stock((SELECT id FROM a141b), '{"name":"Joint torique"}'::jsonb, 'Correction') $$,
  '22023', 'Article archive : il ne se modifie plus', 'article archive fige');
RESET ROLE;
SELECT is((SELECT string_agg(operation || ':' || coalesce(motif, '-'), ',' ORDER BY le) FROM public.journal_referentiels
            WHERE table_cible = 'stock_items' AND ligne_id = (SELECT id FROM a141b)::text), 'creation:-,archivage:Doublon',
  'journal de l''article avec motif d''archivage');
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'warehouses' AND ligne_id = (SELECT id FROM w141)::text),
  1, 'creation du depot journalisee');

SELECT * FROM finish();
ROLLBACK;
