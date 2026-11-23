-- Tests T2-15 (D-200 proposee) : plus d'ecriture directe par l'API sur les
-- tables basculees en fonctions serveur par T2 suite ; lecture inchangee.
-- Tout est annule.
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

SELECT plan(18);

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b143-0000000000a1', 'Mine T143', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b143-000000000001', 'admin.t143@exemple.invalid'),
  ('00000000-0000-4000-b143-000000000002', 'chauffeur.t143@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b143-000000000001', 'admin', 'Admin T143', 'active', NULL),
  ('00000000-0000-4000-b143-000000000002', 'driver', 'Chauffeur T143', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b143-0000000000e1', 'T143-A', 'Camion T143', 40, 'tipper', '00000000-0000-4000-b143-0000000000a1');
INSERT INTO public.stock_items (id, item_code, name) VALUES ('00000000-0000-4000-b143-0000000000f1', 'A143', 'Article T143');
INSERT INTO public.settings (key, value, category) VALUES ('tolerance_poids_cbg_t', '{"value": "1"}', 'serveur')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

-- Aucune politique d'insertion, de modification ou de suppression ne reste.
SELECT is((SELECT count(*)::int FROM pg_policies WHERE schemaname = 'public' AND cmd <> 'SELECT'
            AND tablename IN ('vehicle_documents', 'stockages_carburant', 'maintenance_orders', 'maintenance_schedules',
                              'stock_items', 'warehouses', 'points_controle_depart', 'settings', 'societe', 'profiles',
                              'quick_actions_log')), 0,
  'tables basculees : plus aucune politique d''ecriture directe');

-- Administrateur (tous les droits de module) : ecritures directes refusees.
SELECT pg_temp.se_connecter('00000000-0000-4000-b143-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$INSERT INTO public.vehicle_documents (vehicle_id, document_type, document_name)
  VALUES ('00000000-0000-4000-b143-0000000000e1', 'insurance', 'Direct')$$, '42501', NULL, 'vehicle_documents : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.stockages_carburant (code, libelle, type, site_id, capacite_litres)
  VALUES ('C143', 'Direct', 'cuve_fixe', '00000000-0000-4000-b143-0000000000a1', 100)$$, '42501', NULL, 'stockages_carburant : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.maintenance_orders (vehicle_id, maintenance_type, description)
  VALUES ('00000000-0000-4000-b143-0000000000e1', 'corrective', 'Direct')$$, '42501', NULL, 'maintenance_orders : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.maintenance_schedules (vehicle_id, title, maintenance_type, interval_days, frequency_type, frequency_value)
  VALUES ('00000000-0000-4000-b143-0000000000e1', 'Direct', 'vidange', 30, 'jours', 30)$$, '42501', NULL, 'maintenance_schedules : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.stock_items (item_code, name) VALUES ('A143B', 'Direct')$$, '42501', NULL,
  'stock_items : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.warehouses (code, name, warehouse_type, site_id)
  VALUES ('W143', 'Direct T143', 'main', '00000000-0000-4000-b143-0000000000a1')$$, '42501', NULL, 'warehouses : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.points_controle_depart (libelle, categorie, bloquant) VALUES ('Direct', 'autre', false)$$, '42501', NULL,
  'points_controle_depart : insertion directe refusee');
SELECT throws_ok($$INSERT INTO public.settings (key, value) VALUES ('mfa_exige', '{"value": "false"}')$$, '42501', NULL,
  'settings : insertion directe refusee (mfa_exige compris)');
SELECT throws_ok($$INSERT INTO public.quick_actions_log (user_id, action_type, action_name)
  VALUES ('00000000-0000-4000-b143-000000000001', 'test', 'Direct')$$, '42501', NULL, 'quick_actions_log : insertion directe refusee');
-- Modifications directes : aucune ligne touchee (pas de politique UPDATE).
UPDATE public.stock_items SET name = 'Direct' WHERE id = '00000000-0000-4000-b143-0000000000f1';
UPDATE public.settings SET value = '{"value": "9"}' WHERE key = 'tolerance_poids_cbg_t';
UPDATE public.societe SET ville = 'Direct' WHERE id = 1;
UPDATE public.profiles SET full_name = 'Direct' WHERE id = '00000000-0000-4000-b143-000000000002';
-- Lecture inchangee pour l'administrateur.
SELECT is((SELECT count(*)::int FROM public.settings WHERE key = 'tolerance_poids_cbg_t'), 1, 'administrateur : reglages lisibles');
SELECT is((SELECT count(*)::int FROM public.profiles WHERE id = '00000000-0000-4000-b143-000000000002'), 1, 'administrateur : profils lisibles');
SELECT is((SELECT count(*)::int FROM public.stock_items WHERE id = '00000000-0000-4000-b143-0000000000f1'), 1, 'administrateur : articles lisibles');
RESET ROLE;
SELECT is((SELECT name FROM public.stock_items WHERE id = '00000000-0000-4000-b143-0000000000f1'), 'Article T143', 'article inchange');
SELECT is((SELECT value ->> 'value' FROM public.settings WHERE key = 'tolerance_poids_cbg_t'), '1', 'reglage inchange');
SELECT isnt((SELECT ville FROM public.societe WHERE id = 1), 'Direct', 'fiche societe inchangee');
SELECT is((SELECT full_name FROM public.profiles WHERE id = '00000000-0000-4000-b143-000000000002'), 'Chauffeur T143', 'profil inchange');

-- Compte non administrateur : son propre profil reste lisible.
SELECT pg_temp.se_connecter('00000000-0000-4000-b143-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.profiles WHERE id = '00000000-0000-4000-b143-000000000002'), 1, 'chacun lit son profil');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
