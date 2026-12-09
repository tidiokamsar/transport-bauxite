-- Tests (D-241) : saisies terrain carburant, magasin par scan et pneus
-- (migration 20270113100000_terrain_carburant_stock_pneus). Inscription a la
-- liste blanche (comptes seulement), signature unique, idempotence par cle
-- client en appel direct et par la porte, cle reutilisee pour une autre
-- operation refusee, droits du module verifies par la fonction d'origine,
-- code-barres fabricant (saisie, unicite). Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(36);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- 1. Liste blanche --------------------------------------------------------------------------------
SELECT is((SELECT count(*)::integer FROM public.sync_operations_autorisees
            WHERE decision = 'D-241' AND actif AND emetteurs = ARRAY['compte'] AND regle_conflit = 'arbitrage'),
          7, 'sept saisies terrain inscrites, actives, comptes seulement, en arbitrage');
SELECT is((SELECT array_agg(fonction ORDER BY fonction) FROM public.sync_operations_autorisees WHERE decision = 'D-241'),
          ARRAY['demonter_pneu', 'monter_pneu', 'mouvement_stock_terrain', 'permuter_pneu_terrain',
                'receptionner_livraison_cbg_terrain', 'saisir_inventaire_carburant_terrain', 'transferer_carburant_terrain'],
          'fonctions inscrites');
SELECT ok(NOT EXISTS (SELECT 1 FROM public.sync_operations_autorisees
                       WHERE fonction IN ('receptionner_livraison_cbg', 'saisir_inventaire_carburant', 'transferer_carburant',
                                          'mouvement_stock', 'permuter_pneu', 'receptionner_bon_commande')),
          'fonctions sans cle client jamais inscrites directement');

-- 2. Signature unique (exigence de sync_executer_operation) ----------------------------------------
SELECT is((SELECT count(*)::integer FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = f), 1, f || ' : une signature')
  FROM unnest(ARRAY['receptionner_livraison_cbg_terrain', 'saisir_inventaire_carburant_terrain', 'transferer_carburant_terrain',
                    'mouvement_stock_terrain', 'monter_pneu', 'demonter_pneu', 'permuter_pneu_terrain']) AS f;

-- 3. Droits d'execution -----------------------------------------------------------------------------
SELECT ok(NOT has_function_privilege('anon', 'public.transferer_carburant_terrain(text, uuid, uuid, numeric, timestamptz, text, text)', 'EXECUTE'),
          'anon n''execute pas les fonctions terrain');
SELECT ok(NOT has_function_privilege('authenticated', 'public.cle_terrain_rejouee(text, text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.cle_terrain_memoriser(text, text, uuid)', 'EXECUTE'),
          'les aides de cle ne sont pas appelables par un compte');
SELECT ok(NOT has_table_privilege('authenticated', 'public.cles_client_terrain', 'INSERT')
          AND NOT has_table_privilege('authenticated', 'public.cles_client_terrain', 'UPDATE')
          AND NOT has_table_privilege('authenticated', 'public.cles_client_terrain', 'DELETE'),
          'cles client : aucune ecriture directe');

-- 4. Jeu de donnees -----------------------------------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d241-000000000001', 'pompiste.d241@exemple.invalid'),
  ('00000000-0000-4000-d241-000000000002', 'lecteur.d241@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-d241-0000000000a1', 'Mine D241', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d241-000000000001', 'operations_manager', 'Terrain D241', 'active', '00000000-0000-4000-d241-0000000000a1'),
  ('00000000-0000-4000-d241-000000000002', 'operations_manager', 'Lecteur D241', 'active', '00000000-0000-4000-d241-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d241-000000000001', 'fuel', 'ecriture'),
  ('00000000-0000-4000-d241-000000000001', 'stock', 'ecriture'),
  ('00000000-0000-4000-d241-000000000002', 'fuel', 'lecture'),
  ('00000000-0000-4000-d241-000000000002', 'stock', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d241-0000000000c1', 'TEST-D241-C1', 'Cuve D241', 'cuve_fixe', '00000000-0000-4000-d241-0000000000a1', 30000),
  ('00000000-0000-4000-d241-0000000000c2', 'TEST-D241-C2', 'Citerne D241', 'citerne_mobile', '00000000-0000-4000-d241-0000000000a1', 5000);
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre) VALUES
  ('00000000-0000-4000-d241-0000000000d1', 'TEST-D241-BL1', current_date, '00000000-0000-4000-d241-0000000000a1', 8000, 12000);
INSERT INTO public.warehouses (id, name, code, warehouse_type, site_id) VALUES
  ('00000000-0000-4000-d241-0000000000e1', 'Magasin D241', 'TEST-D241-M', 'main', '00000000-0000-4000-d241-0000000000a1');
INSERT INTO public.stock_items (id, item_code, name, unit_of_measure) VALUES
  ('00000000-0000-4000-d241-0000000000f1', 'TEST-D241-A1', 'Filtre D241', 'piece');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d241-0000000000b1', 'TEST-D241-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d241-0000000000a1');

-- 5. Carburant : idempotence en appel direct ----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d241-000000000001');
SET LOCAL ROLE authenticated;

SELECT set_config('t.r1', public.receptionner_livraison_cbg_terrain('d241-reception-0001', '00000000-0000-4000-d241-0000000000d1',
  '00000000-0000-4000-d241-0000000000c1', now() - interval '1 hour', 8000, 8000, 'jauge')::text, true);
SELECT is(public.receptionner_livraison_cbg_terrain('d241-reception-0001', '00000000-0000-4000-d241-0000000000d1',
  '00000000-0000-4000-d241-0000000000c1', now() - interval '1 hour', 8000, 8000, 'jauge')::text, current_setting('t.r1'),
  'reception rejouee avec la meme cle : meme identifiant, pas de seconde ecriture');
SELECT throws_ok($$SELECT public.receptionner_livraison_cbg_terrain('d241-reception-0002', '00000000-0000-4000-d241-0000000000d1',
  '00000000-0000-4000-d241-0000000000c1', now() - interval '1 hour', 8000, 8000, 'jauge')$$, '22023', NULL,
  'nouvelle cle sur une livraison deja receptionnee : refus metier (arbitrage)');

SELECT set_config('t.i1', public.saisir_inventaire_carburant_terrain('d241-inventaire1', '00000000-0000-4000-d241-0000000000c2',
  now() - interval '10 minutes', 400, 'pige')::text, true);
SELECT is(public.saisir_inventaire_carburant_terrain('d241-inventaire1', '00000000-0000-4000-d241-0000000000c2',
  now() - interval '10 minutes', 400, 'pige')::text, current_setting('t.i1'), 'inventaire rejoue : meme inventaire');
SELECT set_config('t.t1', public.transferer_carburant_terrain('d241-transfert-01', '00000000-0000-4000-d241-0000000000c1',
  '00000000-0000-4000-d241-0000000000c2', 500, now() - interval '30 minutes', 'BT-1')::text, true);
SELECT is(public.transferer_carburant_terrain('d241-transfert-01', '00000000-0000-4000-d241-0000000000c1',
  '00000000-0000-4000-d241-0000000000c2', 500, now() - interval '30 minutes', 'BT-1')::text, current_setting('t.t1'),
  'transfert rejoue avec la meme cle : meme transfert');
SELECT throws_ok($$SELECT public.transferer_carburant_terrain(NULL, '00000000-0000-4000-d241-0000000000c1',
  '00000000-0000-4000-d241-0000000000c2', 500, now())$$, '22023', NULL, 'transfert sans cle client refuse');
SELECT throws_ok($$SELECT public.saisir_inventaire_carburant_terrain('d241-transfert-01', '00000000-0000-4000-d241-0000000000c1',
  now(), 7000, 'jauge')$$, '23505', NULL, 'cle deja utilisee pour une autre operation : refusee');

RESET ROLE;

SELECT is((SELECT count(*)::integer FROM public.receptions_carburant WHERE livraison_id = '00000000-0000-4000-d241-0000000000d1'),
          1, 'une seule reception ecrite');
SELECT is((SELECT count(*)::integer FROM public.mouvements_carburant WHERE reception_id = current_setting('t.r1')::uuid),
          1, 'une reception rejouee produit un seul mouvement physique');
SELECT is((SELECT sum(variation) FROM public.mouvements_carburant WHERE reception_id = current_setting('t.r1')::uuid),
          8000::numeric, 'le stock est credite une seule fois du volume accepte');
SELECT is((SELECT count(*)::integer FROM public.mouvements_carburant WHERE transfert_id = current_setting('t.t1')::uuid),
          2, 'un seul transfert (sortie et entree) ecrit');
SELECT is((SELECT count(*)::integer FROM public.inventaires_carburant WHERE stockage_id = '00000000-0000-4000-d241-0000000000c2'),
          1, 'un seul inventaire ecrit');

-- 6. Droits : un compte en lecture seule est refuse par la fonction d'origine ------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d241-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.transferer_carburant_terrain('d241-lecteur-01', '00000000-0000-4000-d241-0000000000c1',
  '00000000-0000-4000-d241-0000000000c2', 10, now())$$, '42501', NULL, 'transfert refuse sans ecriture carburant');
SELECT throws_ok($$SELECT public.mouvement_stock_terrain('d241-lecteur-02', '00000000-0000-4000-d241-0000000000f1', 'entry', 1, 'reception',
  p_depot_destination => '00000000-0000-4000-d241-0000000000e1')$$, '42501', NULL, 'entree refusee sans ecriture stock');
RESET ROLE;

-- 7. Magasin : entree puis sortie vers un engin, par la porte des comptes ------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d241-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.lot', jsonb_build_array(
  jsonb_build_object('client_id', 'd241-porte-entree', 'fonction', 'mouvement_stock_terrain', 'capture_le', now() - interval '5 minutes',
    'args', jsonb_build_object('p_cle_client', 'd241-cle-entree-1', 'p_article', '00000000-0000-4000-d241-0000000000f1', 'p_type', 'entry',
      'p_quantite', 10, 'p_motif', 'Livraison fournisseur', 'p_depot_destination', '00000000-0000-4000-d241-0000000000e1',
      'p_date', now() - interval '5 minutes', 'p_prix_unitaire', 25000)),
  jsonb_build_object('client_id', 'd241-porte-sortie', 'fonction', 'mouvement_stock_terrain', 'capture_le', now() - interval '4 minutes',
    'args', jsonb_build_object('p_cle_client', 'd241-cle-sortie-1', 'p_article', '00000000-0000-4000-d241-0000000000f1', 'p_type', 'exit',
      'p_quantite', 3, 'p_motif', 'Vidange', 'p_depot_source', '00000000-0000-4000-d241-0000000000e1',
      'p_vehicle_id', '00000000-0000-4000-d241-0000000000b1', 'p_date', now() - interval '4 minutes')))::text, true);
SELECT set_config('t.s1', public.synchroniser_saisies_mobile(current_setting('t.lot')::jsonb)::text, true);
SELECT is(current_setting('t.s1')::jsonb -> 0 ->> 'accuse', 'accepte', 'entree en stock acceptee par la porte');
SELECT is(current_setting('t.s1')::jsonb -> 1 ->> 'accuse', 'accepte', 'sortie vers l''engin acceptee par la porte');
-- Saisie faite en ligne puis remise en file avec un NOUVEAU client_id (reponse perdue) : la cle client protege.
SELECT set_config('t.s2', public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 'd241-porte-sortie-bis', 'fonction', 'mouvement_stock_terrain', 'capture_le', now() - interval '4 minutes',
    'args', (current_setting('t.lot')::jsonb -> 1 -> 'args'))))::text, true);
SELECT is(current_setting('t.s2')::jsonb -> 0 ->> 'accuse', 'accepte', 'sortie renvoyee sous un autre client_id : acceptee sans rejouer');
SELECT is(current_setting('t.s2')::jsonb -> 0 -> 'resultat' ->> 'id', current_setting('t.s1')::jsonb -> 1 -> 'resultat' ->> 'id',
          'meme mouvement rendu');
SELECT throws_ok($$SELECT public.mouvement_stock_terrain('d241-sortie-sans-dest', '00000000-0000-4000-d241-0000000000f1', 'exit', 1, 'x',
  p_depot_source => '00000000-0000-4000-d241-0000000000e1')$$, '22023', NULL, 'sortie sans engin ni ordre de travail refusee');
SELECT throws_ok($$SELECT public.mouvement_stock_terrain('d241-transfert-mag', '00000000-0000-4000-d241-0000000000f1', 'transfer', 1, 'x')$$,
  '22023', NULL, 'transfert magasin hors terrain refuse');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.stock_movements WHERE stock_item_id = '00000000-0000-4000-d241-0000000000f1' AND movement_type = 'exit'),
          1, 'une seule sortie ecrite malgre le renvoi');

-- 8. Code-barres fabricant ---------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d241-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.definir_article_stock('00000000-0000-4000-d241-0000000000f1',
  jsonb_build_object('code_barres_fabricant', ' 3600000000017 '), 'code-barres du carton')$$, 'code-barres fabricant saisi par definir_article_stock');
SELECT throws_ok($$SELECT public.definir_article_stock(NULL, jsonb_build_object('item_code', 'TEST-D241-A2', 'name', 'Autre',
  'code_barres_fabricant', '3600000000017'))$$, '23505', NULL, 'un code-barres fabricant designe un seul article');
RESET ROLE;
SELECT is((SELECT code_barres_fabricant FROM public.stock_items WHERE id = '00000000-0000-4000-d241-0000000000f1'),
          '3600000000017', 'code-barres enregistre sans espaces de bord');

SELECT * FROM finish();
ROLLBACK;
