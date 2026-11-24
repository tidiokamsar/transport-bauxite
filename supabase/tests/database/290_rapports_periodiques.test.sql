-- Test D-253 (migration 20261227090000) : rapports periodiques et rapports
-- a produire. Periode vide (juin 2001) : sections presentes, valeurs
-- absentes, jamais 0 ; jeu de test (aout 2001) : compléments J1, registre
-- carburant, facturation, Neemba reserve aux profils globaux, lecteur de
-- site borne, rapports a produire (genere / a generer / sans donnees).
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

SELECT plan(32);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b290-0000000000a1', 'Mine T290', 'mine'),
  ('00000000-0000-4000-b290-0000000000a2', 'Autre T290', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b290-000000000001', 'dg.t290@exemple.invalid'),
  ('00000000-0000-4000-b290-000000000002', 'site.t290@exemple.invalid'),
  ('00000000-0000-4000-b290-000000000003', 'sansdroit.t290@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b290-000000000001', 'operations_manager', 'DG T290', 'active'),
  ('00000000-0000-4000-b290-000000000002', 'operations_manager', 'Site T290', 'active'),
  ('00000000-0000-4000-b290-000000000003', 'operations_manager', 'Sans droit T290', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
UPDATE public.profiles SET site_id = '00000000-0000-4000-b290-0000000000a1' WHERE id = '00000000-0000-4000-b290-000000000002';
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'lecture'
  FROM unnest(ARRAY['00000000-0000-4000-b290-000000000001', '00000000-0000-4000-b290-000000000002']::uuid[]) u,
       unnest(ARRAY['trips', 'invoices', 'contracts', 'reports', 'vehicles', 'planning', 'maintenance', 'fuel']) m
UNION ALL
SELECT '00000000-0000-4000-b290-000000000003'::uuid, m, 'aucun'
  FROM unnest(ARRAY['trips', 'invoices', 'contracts', 'reports', 'fuel', 'maintenance']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-b290-0000000000e1', 'test_jour_t290', 'Jour T290', '06:00', '18:00', 94);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b290-0000000000b1', 'T290-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b290-0000000000a1', 'kogon');
-- R1 retenu (ligne facturable 40 t) ; R2 accepte 38 t (provisoire).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, accepted_tonnage) VALUES
  ('00000000-0000-4000-b290-000000000201', 'T290-R1', '2001-08-03', '00000000-0000-4000-b290-0000000000b1', '00000000-0000-4000-b290-0000000000a1', '00000000-0000-4000-b290-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-b290-000000000202', 'T290-R2', '2001-08-04', '00000000-0000-4000-b290-0000000000b1', '00000000-0000-4000-b290-0000000000a1', '00000000-0000-4000-b290-0000000000a2', 'ACCEPTED', 38);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b290-0000000000c1', 'TEST-T290', 'Transport T290', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30),
  ('00000000-0000-4000-b290-0000000000c2', 'TEST-T290-LOC', 'Location T290', 'location', 'Loueur', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut, site_depart_id, site_arrivee_id) VALUES
  ('00000000-0000-4000-b290-0000000000d1', '00000000-0000-4000-b290-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, 'cloturee', '00000000-0000-4000-b290-0000000000a1', NULL);
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-b290-0000000000d1', '00000000-0000-4000-b290-000000000201', 'T290-R1', '2001-08-03', '00000000-0000-4000-b290-0000000000b1', 40);
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc) VALUES
  ('00000000-0000-4000-b290-0000000000f1', '00000000-0000-4000-b290-0000000000c1', '00000000-0000-4000-b290-0000000000d1',
   'Transport aout 2001 T290', 'USD', 0, 'emise', 'FT-T290-0001', now(), '2001-08-10', NULL, 1000, 1000);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b290-000000000301', '00000000-0000-4000-b290-0000000000c2', 'T290-AOUT', '2001-09-02', '2001-08-01', '2001-08-31', 'USD', 1050, 'controlee');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture, montant_attendu, ecart) VALUES
  ('00000000-0000-4000-b290-000000000301', '00000000-0000-4000-b290-0000000000b1', 'C1 aout', 1050, 1000, 50);
-- Carburant du site A : livraison 1000 L, reception acceptee 980 L ;
-- distribution validee 120 L ; inventaire valide -15 L ; inventaire a valider.
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-b290-0000000000cc', 'CUVE-T290', 'Cuve T290', 'cuve_fixe', '00000000-0000-4000-b290-0000000000a1', 10000);
INSERT INTO public.livraisons_carburant_cbg (id, reference, date_livraison, site_id, volume_litres, prix_litre) VALUES
  ('00000000-0000-4000-b290-0000000000cd', 'LIV-T290-1', '2001-08-05', '00000000-0000-4000-b290-0000000000a1', 1000, 1);
INSERT INTO public.receptions_carburant (livraison_id, stockage_id, date_reception, volume_mesure, volume_accepte, methode_mesure, motif_ecart) VALUES
  ('00000000-0000-4000-b290-0000000000cd', '00000000-0000-4000-b290-0000000000cc', '2001-08-05 10:00+00', 990, 980, 'jauge', 'Ecart T290');
INSERT INTO public.fuel_transactions (id, transaction_date, vehicle_id, volume_liters, reference, site_id) VALUES
  ('00000000-0000-4000-b290-0000000000ce', '2001-08-06', '00000000-0000-4000-b290-0000000000b1', 120, 'FT-T290-1', '00000000-0000-4000-b290-0000000000a1');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, fuel_transaction_id, statut) VALUES
  ('00000000-0000-4000-b290-0000000000cc', 'distribution', -120, '2001-08-06 08:00+00', '00000000-0000-4000-b290-0000000000ce', 'valide');
INSERT INTO public.inventaires_carburant (stockage_id, date_mesure, volume_mesure, methode_mesure, solde_theorique, ecart, statut) VALUES
  ('00000000-0000-4000-b290-0000000000cc', '2001-08-20 18:00+00', 845, 'jauge', 860, -15, 'valide'),
  ('00000000-0000-4000-b290-0000000000cc', '2001-08-30 18:00+00', 840, 'jauge', 845, -5, 'a_valider');
-- Postes du site A : P1 clos et fige, P2 clos non fige, P3 ouvert.
INSERT INTO public.postes (id, date_poste, shift_id, site_id, statut) VALUES
  ('00000000-0000-4000-b290-0000000000e7', '2001-08-03', '00000000-0000-4000-b290-0000000000e1', '00000000-0000-4000-b290-0000000000a1', 'cloture'),
  ('00000000-0000-4000-b290-0000000000e8', '2001-08-04', '00000000-0000-4000-b290-0000000000e1', '00000000-0000-4000-b290-0000000000a1', 'cloture'),
  ('00000000-0000-4000-b290-0000000000e9', '2001-08-05', '00000000-0000-4000-b290-0000000000e1', '00000000-0000-4000-b290-0000000000a1', 'ouvert');
INSERT INTO public.rapports_figes (numero, type, periode_debut, periode_fin, site_id, poste_id, lignes) VALUES
  ('RAP-T290-00001', 'shift', '2001-08-03', '2001-08-03', '00000000-0000-4000-b290-0000000000a1', '00000000-0000-4000-b290-0000000000e7', '[]');

-- 1. Lecteur global, periode vide (juin 2001), portee direction
SELECT pg_temp.se_connecter('00000000-0000-4000-b290-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE vide AS SELECT * FROM public.rapport_periodique('2001-06-01', '2001-06-30', '00000000-0000-4000-b290-0000000000a1', 'direction');
SELECT is((SELECT count(*)::integer FROM vide WHERE rang IN (14, 15, 16, 26, 43, 53, 54, 55, 56, 57)), 10,
  'periode vide : complements J1 et registre carburant presents');
SELECT ok((SELECT bool_and(valeur IS NULL AND remarque IS NOT NULL) FROM vide WHERE rang IN (14, 15, 16, 26, 43, 53, 54, 55, 56, 57)),
  'periode vide : valeurs absentes avec motif, jamais 0');
SELECT ok((SELECT bool_and(source IS NOT NULL AND source <> '') FROM vide), 'chaque ligne porte sa source');
SELECT ok((SELECT count(*) > 0 FROM vide WHERE section = 'Facturation CBG' AND valeur IS NULL)
          AND (SELECT count(*) > 0 FROM vide WHERE section = 'Neemba (loueur)' AND valeur IS NULL)
          AND (SELECT count(*) > 0 FROM vide WHERE section = 'Coût par tonne' AND valeur IS NULL),
  'periode vide : sections facturation, Neemba et cout par tonne presentes sans valeur');
SELECT is((SELECT count(*)::integer FROM public.rapport_periodique('2001-06-01', '2001-06-30', NULL, 'exploitation') x
            WHERE x.rang >= 53 AND x.rang <= 57 OR x.rang >= 200), 0,
  'portee exploitation : ni registre carburant, ni facturation, ni Neemba');
SELECT is((SELECT count(*)::integer FROM public.rapport_periodique('2001-06-01', '2001-06-30', NULL, 'exploitation') x
            WHERE x.indicateur = 'Tonnes livrées (convention D-023)'), 1, 'indicateurs d''exploitation D-058 repris');

-- 2. Jeu de test, lecteur global, site A, aout 2001
CREATE TEMP TABLE a AS SELECT * FROM public.rapport_periodique('2001-08-01', '2001-08-31', '00000000-0000-4000-b290-0000000000a1', 'direction');
SELECT is((SELECT valeur FROM a WHERE rang = 15), 40.00::numeric, 'tonnes retenues : ligne facturable');
SELECT is((SELECT valeur FROM a WHERE rang = 14), 38.00::numeric, 'tonnes provisoires disjointes');
SELECT is((SELECT valeur FROM a WHERE rang = 53), 1000::numeric, 'livraisons CBG');
SELECT is((SELECT valeur FROM a WHERE rang = 54), 980::numeric, 'volume accepte a la reception');
SELECT is((SELECT valeur FROM a WHERE rang = 55), 20::numeric, 'ecart livraison - reception');
SELECT is((SELECT valeur FROM a WHERE rang = 56), 120::numeric, 'distribution validee');
SELECT is((SELECT valeur || '|' || manquants FROM a WHERE rang = 57), '-15|1', 'ecart d''inventaire valide, inventaire a valider compte a part');
SELECT is((SELECT valeur FROM a WHERE indicateur = 'Factures CBG émises (TTC, USD)'), 1000.00::numeric, 'facturation CBG par devise');
SELECT is((SELECT remarque FROM a WHERE section = 'Neemba (loueur)'),
  'Factures Neemba non rattachées à un site (camions communs à tous les sites) : choisir tous les sites',
  'global avec filtre de site : Neemba non attribue a un site');
SELECT is((SELECT valeur FROM public.rapport_periodique('2001-08-01', '2001-08-31', NULL, 'direction') x
            WHERE x.indicateur = 'Écart des factures Neemba contrôlées (USD)'), 50.00::numeric, 'global tous sites : ecart Neemba');
SELECT ok((SELECT bool_and(remarque LIKE '%à l''heure du calcul%') FROM a WHERE indicateur LIKE 'Créances clients ouvertes%' AND valeur IS NOT NULL),
  'creances marquees instantanees');

-- 3. Erreurs
SELECT throws_ok($$SELECT * FROM public.rapport_periodique('2001-08-01', '2001-08-31', NULL, 'inconnue')$$, '22023', NULL, 'portee inconnue refusee');
SELECT throws_ok($$SELECT * FROM public.rapport_periodique('2001-01-01', '2002-06-30', NULL, 'exploitation')$$, '22023', NULL, 'periode de plus d''un an refusee');

-- 4. Rapports a produire, lecteur global, site A
CREATE TEMP TABLE p AS SELECT * FROM public.rapports_a_produire('2001-08-01', '2001-08-31', '00000000-0000-4000-b290-0000000000a1');
SELECT is((SELECT string_agg(etat || ':' || coalesce(reference, '-'), ',' ORDER BY periode_debut) FROM p WHERE famille = 'poste'),
  'genere:RAP-T290-00001,a_generer:-,en_cours:-', 'postes : fige, a figer, ouvert');
SELECT is((SELECT count(*)::integer FROM p WHERE famille = 'journalier'), 31, 'un rapport journalier par jour du site');
SELECT is((SELECT etat FROM p WHERE famille = 'journalier' AND periode_debut = '2001-08-04'), 'a_generer', 'jour avec rotation validee : a generer');
SELECT is((SELECT etat FROM p WHERE famille = 'journalier' AND periode_debut = '2001-08-03'), 'sans_donnees', 'jour sans rotation validee : sans donnees');
SELECT is((SELECT etat FROM p WHERE famille = 'mensuel'), 'a_generer', 'etat mensuel du mois echu : a generer');
SELECT is((SELECT etat FROM p WHERE famille = 'neemba'), 'reserve', 'Neemba avec un filtre de site : reserve au perimetre global');
SELECT is((SELECT etat FROM public.rapports_a_produire('2001-08-01', '2001-08-31') x WHERE x.famille = 'neemba'), 'a_generer',
  'Neemba tous sites, profil global : a generer');
RESET ROLE;

-- 5. Lecteur limite au site A
SELECT pg_temp.se_connecter('00000000-0000-4000-b290-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE s AS SELECT * FROM public.rapport_periodique('2001-08-01', '2001-08-31', NULL, 'direction');
SELECT is((SELECT count(*)::integer FROM s WHERE section = 'Neemba (loueur)' AND valeur IS NULL
            AND remarque LIKE 'Réservée aux comptes sans site%'), 1, 'lecteur de site : Neemba reserve, aucune valeur partielle');
SELECT is((SELECT valeur FROM s WHERE rang = 53), 1000::numeric, 'lecteur de site : carburant de son site');
SELECT throws_ok($$SELECT * FROM public.rapport_periodique('2001-08-01', '2001-08-31', '00000000-0000-4000-b290-0000000000a2', 'direction')$$,
  '42501', NULL, 'lecteur de site : autre site refuse');
SELECT is((SELECT count(*)::integer FROM public.rapports_a_produire('2001-08-01', '2001-08-31') x WHERE x.site_id = '00000000-0000-4000-b290-0000000000a2'), 0,
  'rapports a produire : sites hors perimetre absents');
RESET ROLE;

-- 6. Lecteur sans droit
SELECT pg_temp.se_connecter('00000000-0000-4000-b290-000000000003');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT bool_and(valeur IS NULL AND remarque = 'Non visible avec vos droits de lecture')
             FROM public.rapport_periodique('2001-08-01', '2001-08-31', NULL, 'direction') x WHERE x.rang BETWEEN 53 AND 57),
  'sans droit carburant : non visible, jamais 0');
SELECT ok((SELECT bool_and(etat = 'non_visible') FROM public.rapports_a_produire('2001-08-01', '2001-08-31', '00000000-0000-4000-b290-0000000000a1') x
            WHERE x.famille IN ('poste', 'journalier', 'mensuel')), 'sans droit : rapports a produire non visibles');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
