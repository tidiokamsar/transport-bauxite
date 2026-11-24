-- Test D-237 (migration 20261231150000) : devise des livraisons CBG exigee a
-- la saisie ; CMUP par cuve et par devise recalcule a chaque entree (deux
-- livraisons, une distribution avant et une apres la seconde), inventaire
-- sans effet sur le CMUP ; livraison sans devise et stock de depart non
-- valorise : CMUP NULL avec motif ; deux devises jamais melees, ni dans une
-- cuve ni dans le cout d'un engin. Jeu isole (annee 2001), tout est annule.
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

SELECT plan(16);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b248-000000000001', 'cmup.t248@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b248-000000000001', 'operations_manager', 'Controle T248', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b248-000000000001'::uuid, m, CASE WHEN m = 'fuel' THEN 'ecriture' ELSE 'lecture' END
  FROM unnest(ARRAY['contracts', 'fuel', 'vehicles', 'maintenance', 'stock', 'costs']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b248-0000000000a1', 'Mine T248', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b248-0000000000b1', 'T248-V1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b248-0000000000a1', 'kogon'),
  ('00000000-0000-4000-b248-0000000000b2', 'T248-V2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b248-0000000000a1', 'kogon'),
  ('00000000-0000-4000-b248-0000000000b3', 'T248-V3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b248-0000000000a1', 'kogon');
-- Cuves : A (GNF), B (livraison sans devise), C (USD puis GNF), D (stock de depart sans prix).
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-b248-0000000000d1', 'T248-A', 'Cuve A', 'cuve_fixe', '00000000-0000-4000-b248-0000000000a1', 10000),
  ('00000000-0000-4000-b248-0000000000d2', 'T248-B', 'Cuve B', 'cuve_fixe', '00000000-0000-4000-b248-0000000000a1', 10000),
  ('00000000-0000-4000-b248-0000000000d3', 'T248-C', 'Cuve C', 'cuve_fixe', '00000000-0000-4000-b248-0000000000a1', 10000),
  ('00000000-0000-4000-b248-0000000000d4', 'T248-D', 'Cuve D', 'cuve_fixe', '00000000-0000-4000-b248-0000000000a1', 10000);
-- L3 : livraison anterieure a D-237, sans devise (devise inconnue).
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre, devise) VALUES
  ('00000000-0000-4000-b248-000000000101', 'T248-L1', '2001-05-01', '00000000-0000-4000-b248-0000000000a1', 1000, 10, 'GNF'),
  ('00000000-0000-4000-b248-000000000102', 'T248-L2', '2001-05-02', '00000000-0000-4000-b248-0000000000a1', 3000, 14, 'GNF'),
  ('00000000-0000-4000-b248-000000000103', 'T248-L3', '2001-05-01', '00000000-0000-4000-b248-0000000000a1', 1000, 12, NULL),
  ('00000000-0000-4000-b248-000000000104', 'T248-L4', '2001-05-01', '00000000-0000-4000-b248-0000000000a1', 1000, 1, 'USD'),
  ('00000000-0000-4000-b248-000000000105', 'T248-L5', '2001-05-05', '00000000-0000-4000-b248-0000000000a1', 500, 10000, 'GNF'),
  ('00000000-0000-4000-b248-000000000106', 'T248-L6', '2001-05-02', '00000000-0000-4000-b248-0000000000a1', 1000, 12, 'GNF');
INSERT INTO public.receptions_carburant (id, livraison_id, stockage_id, date_reception, volume_mesure, volume_accepte, methode_mesure) VALUES
  ('00000000-0000-4000-b248-000000000201', '00000000-0000-4000-b248-000000000101', '00000000-0000-4000-b248-0000000000d1', '2001-05-01 08:00+00', 1000, 1000, 'jauge'),
  ('00000000-0000-4000-b248-000000000202', '00000000-0000-4000-b248-000000000102', '00000000-0000-4000-b248-0000000000d1', '2001-05-02 08:00+00', 3000, 3000, 'jauge'),
  ('00000000-0000-4000-b248-000000000203', '00000000-0000-4000-b248-000000000103', '00000000-0000-4000-b248-0000000000d2', '2001-05-01 08:00+00', 1000, 1000, 'jauge'),
  ('00000000-0000-4000-b248-000000000204', '00000000-0000-4000-b248-000000000104', '00000000-0000-4000-b248-0000000000d3', '2001-05-01 08:00+00', 1000, 1000, 'jauge'),
  ('00000000-0000-4000-b248-000000000205', '00000000-0000-4000-b248-000000000105', '00000000-0000-4000-b248-0000000000d3', '2001-05-05 08:00+00', 500, 500, 'jauge'),
  ('00000000-0000-4000-b248-000000000206', '00000000-0000-4000-b248-000000000106', '00000000-0000-4000-b248-0000000000d4', '2001-05-02 08:00+00', 1000, 1000, 'jauge');
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, statut) VALUES
  ('00000000-0000-4000-b248-000000000301', '00000000-0000-4000-b248-0000000000d1', '2001-05-02 10:00+00', 3700, 'jauge', 'valide'),
  ('00000000-0000-4000-b248-000000000302', '00000000-0000-4000-b248-0000000000d4', '2001-05-01 06:00+00', 500, 'jauge', 'valide');
INSERT INTO public.fuel_transactions (id, transaction_date, vehicle_id, volume_liters, reference, site_id) VALUES
  ('00000000-0000-4000-b248-000000000401', '2001-05-01', '00000000-0000-4000-b248-0000000000b1', 200, 'FT-T248-1', '00000000-0000-4000-b248-0000000000a1'),
  ('00000000-0000-4000-b248-000000000402', '2001-05-03', '00000000-0000-4000-b248-0000000000b1', 500, 'FT-T248-2', '00000000-0000-4000-b248-0000000000a1'),
  ('00000000-0000-4000-b248-000000000403', '2001-05-03', '00000000-0000-4000-b248-0000000000b2', 100, 'FT-T248-3', '00000000-0000-4000-b248-0000000000a1'),
  ('00000000-0000-4000-b248-000000000404', '2001-05-03', '00000000-0000-4000-b248-0000000000b3', 100, 'FT-T248-4', '00000000-0000-4000-b248-0000000000a1'),
  ('00000000-0000-4000-b248-000000000405', '2001-05-04', '00000000-0000-4000-b248-0000000000b3', 100, 'FT-T248-5', '00000000-0000-4000-b248-0000000000a1'),
  ('00000000-0000-4000-b248-000000000406', '2001-05-06', '00000000-0000-4000-b248-0000000000b2', 50, 'FT-T248-6', '00000000-0000-4000-b248-0000000000a1');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reception_id, inventaire_id, fuel_transaction_id, statut) VALUES
  -- Cuve A : L1 (1000 L a 10), V1 200 L, L2 (3000 L a 14), inventaire -100 L, V1 500 L, V3 100 L.
  ('00000000-0000-4000-b248-0000000000d1', 'reception', 1000, '2001-05-01 08:00+00', '00000000-0000-4000-b248-000000000201', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d1', 'distribution', -200, '2001-05-01 12:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000401', 'valide'),
  ('00000000-0000-4000-b248-0000000000d1', 'reception', 3000, '2001-05-02 08:00+00', '00000000-0000-4000-b248-000000000202', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d1', 'ajustement_inventaire', -100, '2001-05-02 10:00+00', NULL, '00000000-0000-4000-b248-000000000301', NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d1', 'distribution', -500, '2001-05-03 08:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000402', 'valide'),
  ('00000000-0000-4000-b248-0000000000d1', 'distribution', -100, '2001-05-04 08:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000405', 'valide'),
  -- Cuve B : livraison sans devise, V2 100 L.
  ('00000000-0000-4000-b248-0000000000d2', 'reception', 1000, '2001-05-01 08:00+00', '00000000-0000-4000-b248-000000000203', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d2', 'distribution', -100, '2001-05-03 08:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000403', 'valide'),
  -- Cuve C : L4 en USD, V3 100 L, L5 en GNF sur stock USD, V2 50 L.
  ('00000000-0000-4000-b248-0000000000d3', 'reception', 1000, '2001-05-01 08:00+00', '00000000-0000-4000-b248-000000000204', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d3', 'distribution', -100, '2001-05-03 08:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000404', 'valide'),
  ('00000000-0000-4000-b248-0000000000d3', 'reception', 500, '2001-05-05 08:00+00', '00000000-0000-4000-b248-000000000205', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d3', 'distribution', -50, '2001-05-06 08:00+00', NULL, NULL, '00000000-0000-4000-b248-000000000406', 'valide'),
  -- Cuve D : ouverture par inventaire (500 L sans prix), puis L6.
  ('00000000-0000-4000-b248-0000000000d4', 'ajustement_inventaire', 500, '2001-05-01 06:00+00', NULL, '00000000-0000-4000-b248-000000000302', NULL, 'valide'),
  ('00000000-0000-4000-b248-0000000000d4', 'reception', 1000, '2001-05-02 08:00+00', '00000000-0000-4000-b248-000000000206', NULL, NULL, 'valide');

SELECT pg_temp.se_connecter('00000000-0000-4000-b248-000000000001');
SET LOCAL ROLE authenticated;

-- 1. Devise exigee a la saisie d'une livraison
SELECT throws_ok($$SELECT public.enregistrer_livraison_cbg('T248-SANS-DEVISE', DATE '2001-05-07', '00000000-0000-4000-b248-0000000000a1', 100, 12)$$,
  '22023', NULL, 'livraison sans devise refusee');
SELECT throws_ok($$SELECT public.enregistrer_livraison_cbg('T248-DEVISE-KO', DATE '2001-05-07', '00000000-0000-4000-b248-0000000000a1', 100, 12, p_devise => 'francs')$$,
  '22023', NULL, 'devise hors code ISO refusee');
CREATE TEMP TABLE nouvelle AS SELECT public.enregistrer_livraison_cbg('T248-AVEC-DEVISE', DATE '2001-05-07', '00000000-0000-4000-b248-0000000000a1', 100, 12, p_devise => ' gnf ') AS id;
SELECT is((SELECT devise FROM public.livraisons_carburant_cbg WHERE id = (SELECT id FROM nouvelle)), 'GNF', 'devise enregistree en code ISO');

-- 2. CMUP de la cuve A sur deux livraisons
CREATE TEMP TABLE m AS SELECT * FROM public.cmup_carburant_mouvements();
SELECT is((SELECT concat_ws('|', cmup, devise) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b248-000000000401'),
  '10|GNF', 'distribution avant la seconde livraison : au CMUP fonde par la premiere (10 GNF/L)');
SELECT is((SELECT round(cmup, 6) FROM m WHERE type_mouvement = 'reception' AND stockage_id = '00000000-0000-4000-b248-0000000000d1' AND litres_avant = 800),
  round(50000::numeric / 3800, 6), 'seconde livraison : CMUP = (800 L x 10 + 3000 L x 14) / 3800 L');
SELECT is((SELECT round(cmup, 6) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b248-000000000402'),
  round(50000::numeric / 3800, 6), 'inventaire sans effet : la distribution suivante sort au meme CMUP');

-- 3. Devise inconnue, devises differentes, stock de depart non valorise
SELECT ok((SELECT cmup IS NULL AND devise IS NULL AND motif LIKE 'livraison CBG T248-L3 sans devise enregistree (devise inconnue)%'
             FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b248-000000000403'),
  'livraison sans devise : CMUP NULL, motif devise inconnue');
SELECT is((SELECT concat_ws('|', cmup, devise) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b248-000000000404'),
  '1|USD', 'cuve C : CMUP en USD tant que seules des livraisons USD y entrent');
SELECT ok((SELECT cmup IS NULL AND motif LIKE 'entrees de devises differentes dans la cuve (USD puis GNF)%'
             FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b248-000000000406'),
  'livraison GNF sur un stock USD : CMUP NULL, aucune conversion');
-- D-238 (20261231160000) : le stock de depart est desormais valorise par
-- hypothese au prix de la 1re livraison CBG de la cuve (voir 249).
SELECT ok((SELECT cmup = 12 AND devise = 'GNF' AND litres_registre = 1500 AND motif IS NULL AND hypothese_stock_initial
             FROM public.cmup_carburant_cuves() WHERE code = 'T248-D'),
  'stock de depart sans prix : valorise par hypothese au prix de la 1re livraison (D-238), signale');
SELECT is((SELECT concat_ws('|', round(cmup, 6), devise, litres_registre) FROM public.cmup_carburant_cuves() WHERE code = 'T248-A'),
  concat_ws('|', round(50000::numeric / 3800, 6), 'GNF', 3100), 'etat courant de la cuve A');

-- 4. Cout par engin
CREATE TEMP TABLE c AS SELECT * FROM public.couts_engin('2001-05-01', '2001-05-31', '00000000-0000-4000-b248-0000000000a1');
SELECT is((SELECT concat_ws('|', statut, montant, devise, base, quantite) FROM c WHERE registration = 'T248-V1' AND poste = 'carburant'),
  'mesure|8578.95|GNF|TTC|700.00', 'V1 : 200 L x 10 + 500 L x CMUP apres la seconde livraison');
SELECT is((SELECT string_agg(concat_ws('|', statut, montant, devise, quantite), ' ; ' ORDER BY devise) FROM c WHERE registration = 'T248-V3' AND poste = 'carburant'),
  'mesure|1315.79|GNF|100.00 ; mesure|100.00|USD|100.00', 'V3 : une ligne par devise, jamais additionnees');
SELECT ok((SELECT statut = 'non_calculable' AND montant IS NULL AND devise IS NULL AND quantite = 150
                  AND raison LIKE '2 distribution(s) sans CMUP (150.00 L sur 150.00 L) : %'
                  AND raison LIKE '%devise inconnue%' AND raison LIKE '%devises differentes%'
             FROM c WHERE registration = 'T248-V2' AND poste = 'carburant'),
  'V2 : distributions sans CMUP : non calculable, montant NULL (jamais 0), motifs precis');
SELECT is((SELECT count(*)::integer FROM c WHERE poste = 'carburant' AND statut = 'mesure' AND montant = 0), 0,
  'aucun cout carburant a 0 pour une absence');
SELECT ok((SELECT total_reel IS NULL AND raison_total LIKE 'carburant : 2 distribution(s) sans CMUP%'
             FROM public.ratios_couts_engin('2001-05-01', '2001-05-31', '00000000-0000-4000-b248-0000000000a1') WHERE registration = 'T248-V2'),
  'V2 : total non publie, poste carburant liste');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
