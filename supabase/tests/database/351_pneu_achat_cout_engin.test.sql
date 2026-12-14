-- Reception achat et montage : la carcasse reste hors des couts additionnels.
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
SELECT plan(4);
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d351-000000000001', 'maintenance.d351@exemple.invalid'),
  ('00000000-0000-4000-d351-000000000003', 'admin.d351@exemple.invalid'),
  ('00000000-0000-4000-d351-000000000006', 'logistique.d351@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d351-0000000000a1', 'Site A D-351', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d351-000000000001', 'maintenance_chief', 'Maintenance D-351', 'active', NULL),
  ('00000000-0000-4000-d351-000000000003', 'admin', 'Admin D-351', 'active', NULL),
  ('00000000-0000-4000-d351-000000000006', 'logistician', 'Logistique D-351', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d351-0000000000b1', 'TEST-D351-1', 'Camion test D-351', 40, 'tipper', 'active', '00000000-0000-4000-d351-0000000000a1');
INSERT INTO public.warehouses (id, name, code, warehouse_type, site_id) VALUES
  ('00000000-0000-4000-d351-0000000000c1', 'Magasin D-351', 'TEST-MAG-D351', 'main', '00000000-0000-4000-d351-0000000000a1');
INSERT INTO public.suppliers (id, supplier_number, supplier_type, company_name) VALUES
  ('00000000-0000-4000-d351-0000000000f1', 'TEST-F-D351', 'parts', 'Fournisseur D-351');
SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000003');
CREATE TEMP TABLE cfg AS SELECT public.definir_configuration_pneus('cfg-d351', 'Camion 6x4 (test)', 'camion test d-351', '[
  {"code": "e1-g", "essieu": 1, "cote": "gauche", "rang": "simple", "dimensions": ["315/80 R22.5"], "ordre": 1},
  {"code": "E1-D", "essieu": 1, "cote": "droite", "rang": "simple", "dimensions": ["315/80 R22.5"], "ordre": 2},
  {"code": "E2-G-EXT", "essieu": 2, "cote": "gauche", "rang": "exterieure", "dimensions": ["315/80 R22.5"], "ordre": 3},
  {"code": "SECOURS", "secours": true, "ordre": 9}]') AS id;
CREATE TEMP TABLE p (n text PRIMARY KEY, id uuid);
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000006');
CREATE TEMP TABLE bc AS SELECT public.enregistrer_bon_commande('00000000-0000-4000-d351-0000000000f1', '00000000-0000-4000-d351-0000000000c1',
  '[{"quantite": 1, "prix_unitaire": 3900000, "pneu": {"marque": "Michelin", "modele": "X Works", "dimension": "315/80 R22.5"}}]') AS id;
SELECT public.soumettre_bon_commande((SELECT id FROM bc));
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000003');
SELECT public.decider_bon_commande((SELECT id FROM bc), true);
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000006');
SELECT public.receptionner_bon_commande((SELECT id FROM bc),
  (SELECT jsonb_agg(jsonb_build_object('ligne', id, 'recue', 1, 'pneus', '[{"numero": "mx-t351", "profondeur_mm": 18}]'::jsonb))
     FROM public.purchase_order_items WHERE purchase_order_id = (SELECT id FROM bc)), 'BL-D351');
INSERT INTO p SELECT 'R', id FROM public.tires WHERE tire_number = 'MX-T351';
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000001');
CREATE TEMP TABLE m1 AS SELECT public.monter_pneu((SELECT id FROM p WHERE n = 'R'), '00000000-0000-4000-d351-0000000000b1', 'e1-g',
  now(), 1000, 16, 8.5, NULL, 'cle-montage-d351-0001') AS id;
SELECT pg_temp.se_connecter('00000000-0000-4000-d351-000000000003');

SELECT is((SELECT count(*) FROM public.v_pneus_couts WHERE tire_id = (SELECT id FROM p)), 1::bigint,
  'une seule ligne de cout apres reception et montage');
SELECT ok((SELECT acquisition = 3900000 AND total = acquisition AND deja_compte_achats = acquisition
 AND hors_achats IS NULL FROM public.v_pneus_couts_synthese WHERE tire_id = (SELECT id FROM p)),
  'le montant deja compte par les achats reste exclu du montant hors achats');
CREATE TEMP TABLE c AS SELECT * FROM public.couts_engin(current_date - 1, current_date, '00000000-0000-4000-d351-0000000000a1')
 WHERE registration = 'TEST-D351-1';
SELECT ok((SELECT statut = 'non_calculable' AND montant IS NULL AND quantite = 1 FROM c WHERE poste = 'pneus'),
  'un montage connu sans regle de repartition ne cree aucun cout engin chiffre');
SELECT ok(NOT EXISTS (SELECT FROM c WHERE montant = 3900000),
  'le prix de la carcasse ne reapparait pas sur un autre poste engin');
RESET ROLE;
SELECT * FROM finish();
ROLLBACK;
