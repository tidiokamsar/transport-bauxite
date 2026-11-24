-- Test T5-05, T5-07 (D-197 proposee, migration 20261213100000) : cout par
-- engin par poste, nature et devise ; location sur factures du loueur
-- controlees et incluses dans la periode (reel HT et contractuel) ; ligne sans
-- engin jamais repartie ; facture a cheval, propriete inconnue, carburant non
-- valorise : non calculable avec raison ; couts saisis par devise, pieces
-- reprises exclues (D-082) ; total NULL si un poste est inconnu ou si HT et
-- TTC se melent ; ratios publies seulement sur denominateur mesure.
-- Jeu isole (annee 2001), tout est annule.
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

SELECT plan(28);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b121-000000000001', 'controle.t121@exemple.invalid'),
  ('00000000-0000-4000-b121-000000000002', 'couts.t121@exemple.invalid'),
  ('00000000-0000-4000-b121-000000000003', 'site.t121@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b121-000000000001', 'operations_manager', 'Controle T121', 'active'),
  ('00000000-0000-4000-b121-000000000002', 'operations_manager', 'Couts seuls T121', 'active'),
  ('00000000-0000-4000-b121-000000000003', 'operations_manager', 'Site T121', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b121-000000000001'::uuid, m, 'lecture'
  FROM unnest(ARRAY['contracts', 'fuel', 'vehicles', 'maintenance', 'stock', 'costs', 'trips', 'invoices']) m
UNION ALL
SELECT '00000000-0000-4000-b121-000000000002'::uuid, m, n
  FROM (VALUES ('costs', 'lecture'), ('vehicles', 'lecture'), ('contracts', 'aucun'), ('fuel', 'aucun')) x(m, n)
UNION ALL
SELECT '00000000-0000-4000-b121-000000000003'::uuid, m, 'lecture'
  FROM unnest(ARRAY['contracts', 'fuel', 'vehicles', 'maintenance', 'stock', 'costs', 'trips']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b121-0000000000a1', 'Mine T121', 'mine');
UPDATE public.profiles SET site_id = '00000000-0000-4000-b121-0000000000a1' WHERE id = '00000000-0000-4000-b121-000000000003';
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-b121-0000000000c1', 'TEST-T121-LOC', 'Location T121', 'location', 'Loueur', 'USD', '2001-01-01', 'actif'),
  ('00000000-0000-4000-b121-0000000000c2', 'TEST-T121-AUT', 'Prestations T121', 'autre', 'Prestataire', 'USD', '2001-01-01', 'actif');
-- L1 loue (facture controlee du mois) ; L2 loue (facture a cheval) ; K1 de KOGON ; I1 propriete inconnue.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete, contrat_id) VALUES
  ('00000000-0000-4000-b121-0000000000b1', 'T121-L1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b121-0000000000a1', 'loue', '00000000-0000-4000-b121-0000000000c1'),
  ('00000000-0000-4000-b121-0000000000b2', 'T121-L2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b121-0000000000a1', 'loue', '00000000-0000-4000-b121-0000000000c1'),
  ('00000000-0000-4000-b121-0000000000b3', 'T121-K1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b121-0000000000a1', 'kogon', NULL),
  ('00000000-0000-4000-b121-0000000000b4', 'T121-I1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b121-0000000000a1', NULL, NULL),
  ('00000000-0000-4000-b121-0000000000b5', 'T121-K2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b121-0000000000a1', 'kogon', NULL);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b121-000000000101', '00000000-0000-4000-b121-0000000000c1', 'T121-MAI', '2001-06-02', '2001-05-01', '2001-05-31', 'USD', 1050, 'controlee'),
  ('00000000-0000-4000-b121-000000000102', '00000000-0000-4000-b121-0000000000c1', 'T121-AVR-MAI', '2001-05-20', '2001-04-15', '2001-05-15', 'USD', 700, 'controlee'),
  ('00000000-0000-4000-b121-000000000105', '00000000-0000-4000-b121-0000000000c2', 'T121-PREST-MAI', '2001-06-03', '2001-05-01', '2001-05-31', 'USD', 5070, 'controlee');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture, montant_attendu) VALUES
  ('00000000-0000-4000-b121-000000000101', '00000000-0000-4000-b121-0000000000b1', 'L1 mai', 1000, 900),
  ('00000000-0000-4000-b121-000000000101', NULL, 'Frais de transport', 50, 50),
  ('00000000-0000-4000-b121-000000000102', '00000000-0000-4000-b121-0000000000b2', 'L2 avril-mai', 700, 700),
  ('00000000-0000-4000-b121-000000000105', '00000000-0000-4000-b121-0000000000b5', 'K2 prestation', 5000, 5000),
  ('00000000-0000-4000-b121-000000000105', '00000000-0000-4000-b121-0000000000b1', 'L1 prestation', 70, 70);
-- Couts saisis : L1 200 USD et 300 USD repris d'une facture du loueur (exclu) ; K1 100 GNF ; I1 40 sans devise.
INSERT INTO public.costs (date, vehicle_id, description, amount, devise, site_id, piece_reprise_source, piece_reprise_id) VALUES
  ('2001-05-10', '00000000-0000-4000-b121-0000000000b1', 'Reparation T121', 200, 'USD', '00000000-0000-4000-b121-0000000000a1', NULL, NULL),
  ('2001-05-11', '00000000-0000-4000-b121-0000000000b1', 'Reprise facture loueur T121', 300, 'USD', '00000000-0000-4000-b121-0000000000a1', 'facture_loueur', '00000000-0000-4000-b121-000000000101'),
  ('2001-05-12', '00000000-0000-4000-b121-0000000000b3', 'Graissage T121', 100, 'GNF', '00000000-0000-4000-b121-0000000000a1', NULL, NULL),
  ('2001-05-14', '00000000-0000-4000-b121-0000000000b3', 'Filtres sur bon de commande T121', 25, 'GNF', '00000000-0000-4000-b121-0000000000a1', 'bon_commande', '00000000-0000-4000-b121-0000000000ff'),
  ('2001-05-13', '00000000-0000-4000-b121-0000000000b4', 'Divers T121', 40, NULL, '00000000-0000-4000-b121-0000000000a1', NULL, NULL);
-- Carburant : 250 L distribues a L1 (distribution validee).
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-b121-0000000000d1', 'CUVE-T121', 'Cuve T121', 'cuve_fixe', '00000000-0000-4000-b121-0000000000a1', 10000);
INSERT INTO public.fuel_transactions (id, transaction_date, vehicle_id, volume_liters, reference, site_id) VALUES
  ('00000000-0000-4000-b121-0000000000e1', '2001-05-05', '00000000-0000-4000-b121-0000000000b1', 250, 'FT-T121-1', '00000000-0000-4000-b121-0000000000a1');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, fuel_transaction_id, statut) VALUES
  ('00000000-0000-4000-b121-0000000000d1', 'distribution', -250, '2001-05-05 08:00+00', '00000000-0000-4000-b121-0000000000e1', 'valide');
-- K1 : deux rotations terminees, sans km valide ni tonnage retenu.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, etat) VALUES
  ('00000000-0000-4000-b121-000000000201', 'T121-R1', '2001-05-20', '00000000-0000-4000-b121-0000000000b3', '00000000-0000-4000-b121-0000000000a1', 'ACCEPTED'),
  ('00000000-0000-4000-b121-000000000202', 'T121-R2', '2001-05-21', '00000000-0000-4000-b121-0000000000b3', '00000000-0000-4000-b121-0000000000a1', 'CLOSED');

SELECT pg_temp.se_connecter('00000000-0000-4000-b121-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c AS SELECT * FROM public.couts_engin('2001-05-01', '2001-05-31', '00000000-0000-4000-b121-0000000000a1');
CREATE TEMP TABLE r AS SELECT * FROM public.ratios_couts_engin('2001-05-01', '2001-05-31', '00000000-0000-4000-b121-0000000000a1');

-- 1. Location
SELECT is((SELECT concat_ws('|', statut, montant, devise, base) FROM c WHERE registration = 'T121-L1' AND poste = 'location' AND nature = 'reel'),
  'mesure|1000|USD|HT', 'L1 : location reelle = ligne de la facture controlee du mois (HT)');
SELECT is((SELECT concat_ws('|', statut, montant) FROM c WHERE registration = 'T121-L1' AND poste = 'location' AND nature = 'contractuel'),
  'mesure|900', 'L1 : location contractuelle = montant attendu du controle');
SELECT ok((SELECT statut = 'non_calculable' AND montant IS NULL AND raison LIKE '%a cheval%' FROM c WHERE registration = 'T121-L2' AND poste = 'location' AND nature = 'reel'),
  'L2 : facture a cheval sur la periode : non calculable, aucun prorata');
SELECT is((SELECT concat_ws('|', statut, montant) FROM c WHERE registration = 'T121-K1' AND poste = 'location' AND nature = 'reel'),
  'sans_objet|0', 'K1 (KOGON) : location sans objet');
SELECT ok((SELECT statut = 'non_calculable' AND raison LIKE 'propriete%' FROM c WHERE registration = 'T121-I1' AND poste = 'location' AND nature = 'reel'),
  'I1 : propriete inconnue : non calculable, jamais supposee');
SELECT ok((SELECT vehicle_id IS NULL AND statut = 'non_calculable' AND quantite = 1 AND raison LIKE '%50.00 USD HT : aucune cle de repartition%'
             FROM c WHERE poste = 'location' AND vehicle_id IS NULL),
  'ligne du loueur sans engin : listee, non repartie');

-- 2. Carburant, pneus, maintenance, couts saisis, budget
SELECT ok((SELECT statut = 'non_calculable' AND quantite = 250 AND montant IS NULL AND raison LIKE '1 distribution(s) sans CMUP (250.00 L sur 250.00 L)%'
             FROM c WHERE registration = 'T121-L1' AND poste = 'carburant'),
  'L1 : 250 L distribues d''une cuve sans livraison valorisee : non calculable (CMUP inconnu, D-237)');
SELECT is((SELECT concat_ws('|', statut, montant) FROM c WHERE registration = 'T121-K1' AND poste = 'carburant'),
  'sans_objet|0', 'K1 : aucune distribution : sans objet');
SELECT is((SELECT concat_ws('|', statut, montant, devise, base, quantite) FROM c WHERE registration = 'T121-L1' AND poste = 'couts_directs'),
  'mesure|200|USD|TTC|1', 'L1 : cout saisi compte une fois, la piece reprise du loueur est exclue (D-082)');
SELECT ok((SELECT statut = 'non_calculable' AND raison LIKE '1 cout(s) sans devise%' FROM c WHERE registration = 'T121-I1' AND poste = 'couts_directs'),
  'I1 : cout sans devise : non calculable');
SELECT is((SELECT count(*)::integer FROM c WHERE poste = 'budget' AND nature = 'budgete' AND statut = 'non_calculable'), 5,
  'budget par engin : non calculable pour chaque engin (nature budgete)');
SELECT is((SELECT count(*)::integer FROM c WHERE nature = 'estime'), 0, 'aucune valeur estimee produite');

-- 3. Totaux et ratios
SELECT ok((SELECT total_reel IS NULL AND postes_non_calculables = 1 AND raison_total LIKE 'carburant : 1 distribution(s) sans CMUP%' FROM r WHERE registration = 'T121-L1'),
  'L1 : un poste inconnu (carburant) : total NULL et poste liste');
SELECT is((SELECT concat_ws('|', devise, total_reel, rotations, cout_rotation) FROM r WHERE registration = 'T121-K1'),
  'GNF|125.00|2|62.50', 'K1 : total par devise (cout repris d''un bon de commande compte, D-082) et cout par rotation terminee');
-- Revue PR #192 : facture d'un contrat « autre » jamais ignoree ni ajoutee a la location
SELECT is((SELECT string_agg(concat_ws('|', poste, statut, montant, devise), ' ; ' ORDER BY poste) FROM c
            WHERE registration = 'T121-K2' AND nature = 'reel' AND poste IN ('location', 'autres_factures')),
  'autres_factures|mesure|5000|USD ; location|sans_objet|0', 'K2 (KOGON) : facture d''un contrat autre comptee dans un poste distinct');
SELECT is((SELECT concat_ws('|', devise, total_reel) FROM r WHERE registration = 'T121-K2'), 'USD|5000.00',
  'K2 : total publie avec la facture du contrat autre');
SELECT is((SELECT string_agg(concat_ws('|', poste, montant), ' ; ' ORDER BY poste) FROM c
            WHERE registration = 'T121-L1' AND nature = 'reel' AND poste IN ('location', 'autres_factures')),
  'autres_factures|70 ; location|1000', 'L1 : la ligne du contrat autre n''est pas additionnee a la location');
SELECT ok((SELECT km IS NULL AND cout_km IS NULL AND raison_km = '2 voyage(s) livre(s) sans km valide' FROM r WHERE registration = 'T121-K1'),
  'K1 : km non valides : cout par km non publie, raison');
SELECT ok((SELECT tonnes IS NULL AND cout_tonne IS NULL AND raison_tonne LIKE '2 voyage(s) livre(s) sans tonnage retenu%' FROM r WHERE registration = 'T121-K1'),
  'K1 : tonnage provisoire : cout par tonne non publie (doc 15 section 6)');
SELECT ok((SELECT cout_heure_productive IS NULL AND raison_heure = 'aucun pointage valide sur la periode' AND fiabilite = 'partielle' FROM r WHERE registration = 'T121-K1'),
  'K1 : sans pointage : cout par heure productive non publie, fiabilite partielle');
SELECT ok((SELECT total_reel IS NULL AND devise IS NULL FROM r WHERE registration = 'T121-I1'), 'I1 : total NULL');
RESET ROLE;

-- 4. Melange HT et TTC : total non publie
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b121-000000000103', '00000000-0000-4000-b121-0000000000c1', 'T121-JUIN', '2001-07-02', '2001-06-01', '2001-06-30', 'USD', 500, 'conforme');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture, montant_attendu) VALUES
  ('00000000-0000-4000-b121-000000000103', '00000000-0000-4000-b121-0000000000b1', 'L1 juin', 500, 500);
INSERT INTO public.costs (date, vehicle_id, description, amount, devise, site_id) VALUES
  ('2001-06-10', '00000000-0000-4000-b121-0000000000b1', 'Reparation juin T121', 80, 'USD', '00000000-0000-4000-b121-0000000000a1');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT total_reel IS NULL AND raison_total LIKE 'bases de montant differentes%' FROM public.ratios_couts_engin('2001-06-01', '2001-06-30') WHERE registration = 'T121-L1'),
  'location HT et couts TTC : total non publie (aucune addition de bases differentes)');
SELECT ok((SELECT devise IS NULL AND total_reel IS NULL AND raison_total = 'aucun cout mesure sur la periode'
             FROM public.ratios_couts_engin('2001-06-01', '2001-06-30') WHERE registration = 'T121-K1'),
  'K1 en juin : aucun cout mesure, total NULL et raison (jamais 0)');
RESET ROLE;

-- 4 bis. Facture regularisee (avoir au niveau de la facture) : reel non ventile
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b121-000000000104', '00000000-0000-4000-b121-0000000000c1', 'T121-JUIL', '2001-08-02', '2001-07-01', '2001-07-31', 'USD', 400, 'controlee');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture, montant_attendu) VALUES
  ('00000000-0000-4000-b121-000000000104', '00000000-0000-4000-b121-0000000000b1', 'L1 juillet', 400, 380);
INSERT INTO public.regularisations_fournisseur (facture_id, date_regularisation, montant, mode) VALUES
  ('00000000-0000-4000-b121-000000000104', '2001-08-10', 20, 'avoir');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT statut = 'non_calculable' AND montant IS NULL AND raison LIKE 'facture du loueur regularisee%'
             FROM public.couts_engin('2001-07-01', '2001-07-31') WHERE registration = 'T121-L1' AND poste = 'location' AND nature = 'reel'),
  'facture regularisee : location reelle non calculable (avoir non ventile par engin)');
SELECT is((SELECT concat_ws('|', statut, montant) FROM public.couts_engin('2001-07-01', '2001-07-31')
             WHERE registration = 'T121-L1' AND poste = 'location' AND nature = 'contractuel'),
  'mesure|380', 'facture regularisee : le montant contractuel reste mesure');
RESET ROLE;

-- 5. Lecteur sans droit sur les factures ni le carburant : dit, jamais 0
SELECT pg_temp.se_connecter('00000000-0000-4000-b121-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT statut = 'non_calculable' AND raison = 'factures du loueur non lisibles avec vos droits'
             FROM public.couts_engin('2001-05-01', '2001-05-31') WHERE registration = 'T121-K1' AND poste = 'location' AND nature = 'reel'),
  'factures non lisibles : non calculable, meme pour un engin de KOGON');
SELECT ok((SELECT statut = 'non_calculable' AND quantite IS NULL FROM public.couts_engin('2001-05-01', '2001-05-31') WHERE registration = 'T121-L1' AND poste = 'carburant'),
  'carburant non lisible : non calculable, litres non affiches');
RESET ROLE;

-- Lecteur limite a son site : une absence de mouvement ne prouve pas un cout nul
SELECT pg_temp.se_connecter('00000000-0000-4000-b121-000000000003');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT statut = 'non_calculable' AND montant IS NULL AND raison LIKE 'perimetre limite a votre site%'
             FROM public.couts_engin('2001-05-01', '2001-05-31') WHERE registration = 'T121-K1' AND poste = 'carburant'),
  'perimetre de site : carburant non calculable, jamais sans objet 0');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
