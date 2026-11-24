-- Test D-238 (migration 20261231160000) : choix du proprietaire sur le
-- carburant. (1) Base TTC du poste carburant, jamais additionnee au HT.
-- (2) Factures carburant CBG en GNF : le controle n'additionne que les
-- livraisons de la devise de la facture et signale les autres comme ecart.
-- (3) Stock initial sans prix valorise au prix de la 1re livraison CBG de la
-- cuve, comme hypothese signalee tant que ses litres ne sont pas consommes
-- (y compris apres un transfert). Jeu isole (annee 2001), tout est annule.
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

SELECT plan(20);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b249-000000000001', 'choix.t249@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b249-000000000001', 'operations_manager', 'Controle T249', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b249-000000000001'::uuid, m, CASE WHEN m = 'fuel' THEN 'ecriture' ELSE 'lecture' END
  FROM unnest(ARRAY['contracts', 'fuel', 'vehicles', 'maintenance', 'stock', 'costs']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b249-0000000000a1', 'Mine T249', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b249-0000000000b1', 'T249-V1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b249-0000000000a1', 'kogon'),
  ('00000000-0000-4000-b249-0000000000b2', 'T249-V2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b249-0000000000a1', 'kogon'),
  ('00000000-0000-4000-b249-0000000000b3', 'T249-V3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b249-0000000000a1', 'kogon');
-- Cuves : E (stock initial puis deux livraisons), F (stock initial sans
-- livraison), G (stock initial, livraison, transfert vers H vide).
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-b249-0000000000d1', 'T249-E', 'Cuve E', 'cuve_fixe', '00000000-0000-4000-b249-0000000000a1', 10000),
  ('00000000-0000-4000-b249-0000000000d2', 'T249-F', 'Cuve F', 'cuve_fixe', '00000000-0000-4000-b249-0000000000a1', 10000),
  ('00000000-0000-4000-b249-0000000000d3', 'T249-G', 'Cuve G', 'cuve_fixe', '00000000-0000-4000-b249-0000000000a1', 10000),
  ('00000000-0000-4000-b249-0000000000d4', 'T249-H', 'Cuve H', 'cuve_fixe', '00000000-0000-4000-b249-0000000000a1', 10000);
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre, devise) VALUES
  ('00000000-0000-4000-b249-000000000101', 'T249-L1', '2001-06-02', '00000000-0000-4000-b249-0000000000a1', 2000, 20, 'GNF'),
  ('00000000-0000-4000-b249-000000000102', 'T249-L2', '2001-06-02', '00000000-0000-4000-b249-0000000000a1', 1000, 30, 'GNF'),
  ('00000000-0000-4000-b249-000000000103', 'T249-L3', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 1000, 10, 'GNF'),
  -- Livraisons non recues en cuve, pour le controle de facture.
  ('00000000-0000-4000-b249-000000000111', 'T249-F1', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 100, 10, 'GNF'),
  ('00000000-0000-4000-b249-000000000112', 'T249-F2', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 100, 2, 'USD'),
  ('00000000-0000-4000-b249-000000000113', 'T249-F3', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 100, 5, NULL),
  ('00000000-0000-4000-b249-000000000114', 'T249-F4', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 50, 10, 'GNF'),
  ('00000000-0000-4000-b249-000000000115', 'T249-F5', '2001-06-01', '00000000-0000-4000-b249-0000000000a1', 50, 3, 'USD');
INSERT INTO public.receptions_carburant (id, livraison_id, stockage_id, date_reception, volume_mesure, volume_accepte, methode_mesure) VALUES
  ('00000000-0000-4000-b249-000000000201', '00000000-0000-4000-b249-000000000101', '00000000-0000-4000-b249-0000000000d1', '2001-06-02 08:00+00', 2000, 2000, 'jauge'),
  ('00000000-0000-4000-b249-000000000202', '00000000-0000-4000-b249-000000000102', '00000000-0000-4000-b249-0000000000d1', '2001-06-02 12:00+00', 1000, 1000, 'jauge'),
  ('00000000-0000-4000-b249-000000000203', '00000000-0000-4000-b249-000000000103', '00000000-0000-4000-b249-0000000000d3', '2001-06-01 08:00+00', 1000, 1000, 'jauge');
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, statut) VALUES
  ('00000000-0000-4000-b249-000000000301', '00000000-0000-4000-b249-0000000000d1', '2001-06-01 06:00+00', 1000, 'jauge', 'valide'),
  ('00000000-0000-4000-b249-000000000302', '00000000-0000-4000-b249-0000000000d2', '2001-06-01 06:00+00', 500, 'jauge', 'valide'),
  ('00000000-0000-4000-b249-000000000303', '00000000-0000-4000-b249-0000000000d3', '2001-06-01 06:00+00', 1000, 'jauge', 'valide');
INSERT INTO public.fuel_transactions (id, transaction_date, vehicle_id, volume_liters, reference, site_id) VALUES
  ('00000000-0000-4000-b249-000000000401', '2001-06-01', '00000000-0000-4000-b249-0000000000b1', 300, 'FT-T249-1', '00000000-0000-4000-b249-0000000000a1'),
  ('00000000-0000-4000-b249-000000000402', '2001-06-03', '00000000-0000-4000-b249-0000000000b1', 500, 'FT-T249-2', '00000000-0000-4000-b249-0000000000a1'),
  ('00000000-0000-4000-b249-000000000403', '2001-06-04', '00000000-0000-4000-b249-0000000000b2', 400, 'FT-T249-3', '00000000-0000-4000-b249-0000000000a1'),
  ('00000000-0000-4000-b249-000000000404', '2001-06-05', '00000000-0000-4000-b249-0000000000b3', 100, 'FT-T249-4', '00000000-0000-4000-b249-0000000000a1');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, reception_id, inventaire_id, fuel_transaction_id, transfert_id, statut) VALUES
  -- Cuve E : stock initial 1000 L sans prix, V1 300 L, L1 2000 L a 20, L2 1000 L a 30, V1 500 L, V2 400 L, V3 100 L.
  ('00000000-0000-4000-b249-0000000000d1', 'ajustement_inventaire', 1000, '2001-06-01 06:00+00', NULL, '00000000-0000-4000-b249-000000000301', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'distribution', -300, '2001-06-01 10:00+00', NULL, NULL, '00000000-0000-4000-b249-000000000401', NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'reception', 2000, '2001-06-02 08:00+00', '00000000-0000-4000-b249-000000000201', NULL, NULL, NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'reception', 1000, '2001-06-02 12:00+00', '00000000-0000-4000-b249-000000000202', NULL, NULL, NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'distribution', -500, '2001-06-03 08:00+00', NULL, NULL, '00000000-0000-4000-b249-000000000402', NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'distribution', -400, '2001-06-04 08:00+00', NULL, NULL, '00000000-0000-4000-b249-000000000403', NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d1', 'distribution', -100, '2001-06-05 08:00+00', NULL, NULL, '00000000-0000-4000-b249-000000000404', NULL, 'valide'),
  -- Cuve F : stock initial sans aucune livraison.
  ('00000000-0000-4000-b249-0000000000d2', 'ajustement_inventaire', 500, '2001-06-01 06:00+00', NULL, '00000000-0000-4000-b249-000000000302', NULL, NULL, 'valide'),
  -- Cuve G : stock initial 1000 L, L3 1000 L a 10, transfert de 300 L vers H (vide).
  ('00000000-0000-4000-b249-0000000000d3', 'ajustement_inventaire', 1000, '2001-06-01 06:00+00', NULL, '00000000-0000-4000-b249-000000000303', NULL, NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d3', 'reception', 1000, '2001-06-01 08:00+00', '00000000-0000-4000-b249-000000000203', NULL, NULL, NULL, 'valide'),
  ('00000000-0000-4000-b249-0000000000d3', 'transfert_sortie', -300, '2001-06-01 09:00+00', NULL, NULL, NULL, '00000000-0000-4000-b249-000000000501', 'valide'),
  ('00000000-0000-4000-b249-0000000000d4', 'transfert_entree', 300, '2001-06-01 09:00+00', NULL, NULL, NULL, '00000000-0000-4000-b249-000000000501', 'valide');

SELECT pg_temp.se_connecter('00000000-0000-4000-b249-000000000001');
SET LOCAL ROLE authenticated;

-- 1. Stock initial valorise par hypothese (1re livraison de la cuve)
CREATE TEMP TABLE m AS SELECT * FROM public.cmup_carburant_mouvements();
SELECT is((SELECT concat_ws('|', cmup, devise, hypothese_stock_initial, litres_hypothese) FROM m
            WHERE type_mouvement = 'ajustement_inventaire' AND stockage_id = '00000000-0000-4000-b249-0000000000d1'),
  '20|GNF|t|1000', 'cuve E : stock initial valorise au prix de la 1re livraison (20 GNF), hypothese signalee');
SELECT ok((SELECT hypothese LIKE 'stock initial valorise par hypothese au prix de la 1re livraison CBG de la cuve (T249-L1, 20 GNF TTC/L, D-238)'
             FROM m WHERE type_mouvement = 'ajustement_inventaire' AND stockage_id = '00000000-0000-4000-b249-0000000000d1'),
  'texte de l''hypothese : livraison, prix et devise');
SELECT is((SELECT concat_ws('|', cmup, hypothese_stock_initial, litres_hypothese) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b249-000000000401'),
  '20|t|700', 'distribution avant toute livraison : au prix d''hypothese, 700 L d''hypothese restants');
SELECT is((SELECT round(cmup, 6) FROM m WHERE type_mouvement = 'reception' AND stockage_id = '00000000-0000-4000-b249-0000000000d1' AND litres_avant = 2700),
  round(84000::numeric / 3700, 6), 'seconde livraison : CMUP = (2700 L x 20 + 1000 L x 30) / 3700 L');
SELECT is((SELECT concat_ws('|', hypothese_stock_initial, litres_hypothese) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b249-000000000402'),
  't|200', 'V1 500 L : puise dans le stock initial, 200 L d''hypothese restants');
SELECT is((SELECT concat_ws('|', hypothese_stock_initial, litres_hypothese) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b249-000000000403'),
  't|0', 'V2 400 L : consomme les derniers litres du stock initial, encore signale');
SELECT is((SELECT concat_ws('|', hypothese_stock_initial, litres_hypothese, hypothese) FROM m WHERE fuel_transaction_id = '00000000-0000-4000-b249-000000000404'),
  'f|0', 'V3 100 L : stock initial consomme, plus d''hypothese');
SELECT ok((SELECT cmup IS NULL AND motif LIKE 'stock de depart de la cuve non valorise%' AND NOT hypothese_stock_initial
             FROM public.cmup_carburant_cuves() WHERE code = 'T249-F'),
  'cuve F sans livraison : stock de depart non valorise, jamais estime');
SELECT is((SELECT concat_ws('|', round(cmup, 2)::float8, devise, hypothese_stock_initial, litres_hypothese) FROM public.cmup_carburant_cuves() WHERE code = 'T249-G'),
  '10|GNF|t|700', 'cuve G : hypothese en cours, 300 L partis par transfert');
SELECT is((SELECT concat_ws('|', round(cmup, 2)::float8, devise, hypothese_stock_initial, litres_hypothese) FROM public.cmup_carburant_cuves() WHERE code = 'T249-H'),
  '10|GNF|t|300', 'cuve H : l''hypothese suit les litres transferes');
SELECT is((SELECT concat_ws('|', hypothese_stock_initial, litres_hypothese, litres_registre) FROM public.cmup_carburant_cuves() WHERE code = 'T249-E'),
  'f|0|2700', 'cuve E : etat courant sans hypothese une fois le stock initial consomme');

-- 2. Cout par engin : base TTC, hypothese dans la raison
CREATE TEMP TABLE c AS SELECT * FROM public.couts_engin('2001-06-01', '2001-06-30', '00000000-0000-4000-b249-0000000000a1');
SELECT is((SELECT concat_ws('|', statut, montant, devise, base, quantite) FROM c WHERE registration = 'T249-V1' AND poste = 'carburant'),
  'mesure|17351.35|GNF|TTC|800.00', 'V1 : 300 L x 20 + 500 L x CMUP, base TTC');
SELECT ok((SELECT raison LIKE 'hypothese : 2 distribution(s) (800.00 L) puisee(s) dans une cuve dont le stock initial est valorise%'
             FROM c WHERE registration = 'T249-V1' AND poste = 'carburant'),
  'V1 : hypothese du stock initial dite dans la raison, statut mesure');
SELECT is((SELECT concat_ws('|', statut, base, coalesce(raison, 'sans raison')) FROM c WHERE registration = 'T249-V3' AND poste = 'carburant'),
  'mesure|TTC|sans raison', 'V3 : aucune hypothese');
SELECT ok((SELECT total_reel = 17351.35 AND raison_total LIKE 'total incluant du carburant valorise par hypothese%'
             FROM public.ratios_couts_engin('2001-06-01', '2001-06-30', '00000000-0000-4000-b249-0000000000a1') WHERE registration = 'T249-V1'),
  'ratios V1 : total publie (une seule base TTC), hypothese signalee');

-- 3. Factures carburant CBG en GNF
SELECT col_not_null('public', 'factures_carburant_cbg', 'devise', 'devise de la facture carburant CBG obligatoire');
CREATE TEMP TABLE fa AS SELECT public.enregistrer_facture_carburant_cbg('T249-FA1', DATE '2001-06-10', 1000,
  ARRAY['00000000-0000-4000-b249-000000000111', '00000000-0000-4000-b249-000000000112', '00000000-0000-4000-b249-000000000113']::uuid[]) AS id;
SELECT is((SELECT devise FROM public.factures_carburant_cbg WHERE id = (SELECT id FROM fa)), 'GNF', 'facture carburant CBG en GNF par defaut (D-238)');
SELECT is((SELECT public.controler_facture_carburant_cbg((SELECT id FROM fa))), 'a_examiner', 'livraisons d''autres devises : facture a examiner');
SELECT ok((SELECT montant_attendu = 1000 AND ecart = 0 AND motif_controle LIKE '2 livraison(s) rattachee(s) dans une autre devise que la facture (GNF)%'
                  AND motif_controle LIKE '%T249-F2 (USD)%' AND motif_controle LIKE '%T249-F3 (devise inconnue)%'
             FROM public.factures_carburant_cbg WHERE id = (SELECT id FROM fa)),
  'seules les livraisons GNF sont additionnees ; les autres sont signalees comme ecart');
CREATE TEMP TABLE fb AS SELECT public.enregistrer_facture_carburant_cbg('T249-FA2', DATE '2001-06-10', 500,
  ARRAY['00000000-0000-4000-b249-000000000114']::uuid[]) AS id;
SELECT is((SELECT public.controler_facture_carburant_cbg((SELECT id FROM fb))), 'conforme', 'facture GNF sur livraison GNF egale : conforme');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
