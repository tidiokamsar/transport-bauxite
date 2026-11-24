-- Test D-223 (migration 20261224090000) : indicateurs des tableaux de bord
-- par role. Periode vide (annee 2001, juin) : tout « sans donnees », jamais
-- 0 presente comme mesure ; jeu de test (aout 2001) : tonnage retenu et
-- provisoire disjoints, factures et encaissements par devise et par
-- perimetre de site, creances, ecart Neemba par ligne, droits masques.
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

SELECT plan(34);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b215-0000000000a1', 'Mine T215', 'mine'),
  ('00000000-0000-4000-b215-0000000000a2', 'Autre T215', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b215-000000000001', 'dg.t215@exemple.invalid'),
  ('00000000-0000-4000-b215-000000000002', 'site.t215@exemple.invalid'),
  ('00000000-0000-4000-b215-000000000003', 'sansdroit.t215@exemple.invalid'),
  ('00000000-0000-4000-b215-000000000004', 'dispatch.t215@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b215-000000000001', 'operations_manager', 'DG T215', 'active'),
  ('00000000-0000-4000-b215-000000000002', 'operations_manager', 'Site T215', 'active'),
  ('00000000-0000-4000-b215-000000000003', 'operations_manager', 'Sans droit T215', 'active'),
  ('00000000-0000-4000-b215-000000000004', 'operations_manager', 'Dispatch T215', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
UPDATE public.profiles SET site_id = '00000000-0000-4000-b215-0000000000a1' WHERE id = '00000000-0000-4000-b215-000000000002';
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'lecture'
  FROM unnest(ARRAY['00000000-0000-4000-b215-000000000001', '00000000-0000-4000-b215-000000000002']::uuid[]) u,
       unnest(ARRAY['trips', 'invoices', 'contracts', 'reports', 'vehicles', 'planning', 'maintenance', 'fuel']) m
UNION ALL
SELECT '00000000-0000-4000-b215-000000000003'::uuid, m, 'aucun'
  FROM unnest(ARRAY['trips', 'invoices', 'contracts', 'reports']) m
UNION ALL
SELECT '00000000-0000-4000-b215-000000000004'::uuid, m, n
  FROM (VALUES ('trips', 'lecture'), ('invoices', 'aucun'), ('contracts', 'aucun')) x(m, n)
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id, propriete) VALUES
  ('00000000-0000-4000-b215-0000000000b1', 'T215-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b215-0000000000a1', 'kogon'),
  ('00000000-0000-4000-b215-0000000000b2', 'T215-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-b215-0000000000a2', 'kogon');
-- R1 retenu (ligne facturable, 40 t) ; R2 provisoire (tonnage accepte 38 t) ; R3 autre site.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, accepted_tonnage) VALUES
  ('00000000-0000-4000-b215-000000000201', 'T215-R1', '2001-08-03', '00000000-0000-4000-b215-0000000000b1', '00000000-0000-4000-b215-0000000000a1', '00000000-0000-4000-b215-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-b215-000000000202', 'T215-R2', '2001-08-04', '00000000-0000-4000-b215-0000000000b1', '00000000-0000-4000-b215-0000000000a1', '00000000-0000-4000-b215-0000000000a2', 'ACCEPTED', 38),
  ('00000000-0000-4000-b215-000000000203', 'T215-R3', '2001-08-04', '00000000-0000-4000-b215-0000000000b2', '00000000-0000-4000-b215-0000000000a2', '00000000-0000-4000-b215-0000000000a1', 'DELIVERED', NULL);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b215-0000000000c1', 'TEST-T215', 'Transport T215', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30),
  ('00000000-0000-4000-b215-0000000000c2', 'TEST-T215-LOC', 'Location T215', 'location', 'Loueur', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut, site_depart_id, site_arrivee_id) VALUES
  ('00000000-0000-4000-b215-0000000000d1', '00000000-0000-4000-b215-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, 'cloturee', '00000000-0000-4000-b215-0000000000a1', NULL),
  ('00000000-0000-4000-b215-0000000000d2', '00000000-0000-4000-b215-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, 'cloturee', '00000000-0000-4000-b215-0000000000a2', NULL),
  ('00000000-0000-4000-b215-0000000000d3', '00000000-0000-4000-b215-0000000000c1', '2001-08-01', '2001-08-15', 'recu', 2, 'cloturee', '00000000-0000-4000-b215-0000000000a1', NULL),
  ('00000000-0000-4000-b215-0000000000d4', '00000000-0000-4000-b215-0000000000c1', '2001-08-16', '2001-08-31', 'recu', 2, 'cloturee', '00000000-0000-4000-b215-0000000000a1', NULL);
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-b215-0000000000d1', '00000000-0000-4000-b215-000000000201', 'T215-R1', '2001-08-03', '00000000-0000-4000-b215-0000000000b1', 40);
-- F1 site A : 1000 USD, echeance depassee, 400 encaisses ; F2 site B : 500 USD sans echeance.
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc) VALUES
  ('00000000-0000-4000-b215-0000000000f1', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000d1',
   'Transport aout 2001 A', 'USD', 0, 'emise', 'FT-T215-0001', now(), '2001-08-10', '2001-08-20', 1000, 1000),
  ('00000000-0000-4000-b215-0000000000f2', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000d2',
   'Transport aout 2001 B', 'USD', 0, 'emise', 'FT-T215-0002', now(), '2001-08-12', NULL, 500, 500);
INSERT INTO public.encaissements (facture_id, date_encaissement, montant, mode) VALUES
  ('00000000-0000-4000-b215-0000000000f1', '2001-08-15', 400, 'virement');
-- Avoirs (montants negatifs, comme creer_avoir) : AV1 emis -200 sur F1 ; AV2
-- brouillon -100 sur F1 (ignore) ; F4 site A 300 USD echue, soldee par AV3
-- emis -300 (ni creance ni retard). F3 site A en GNF : deuxieme devise.
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc) VALUES
  ('00000000-0000-4000-b215-0000000000f3', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000d3',
   'Transport aout 2001 A GNF', 'GNF', 0, 'emise', 'FT-T215-0003', now(), '2001-08-15', NULL, 5000000, 5000000),
  ('00000000-0000-4000-b215-0000000000f4', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000d4',
   'Complement aout 2001 A', 'USD', 0, 'emise', 'FT-T215-0004', now(), '2001-08-16', '2001-08-20', 300, 300);
INSERT INTO public.factures (id, type, contrat_id, facture_origine_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, montant_ht, montant_ttc, motif) VALUES
  ('00000000-0000-4000-b215-0000000000f5', 'avoir', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000f1',
   'Avoir sur FT-T215-0001', 'USD', 0, 'emise', 'AV-T215-0001', now(), '2001-08-25', -200, -200, 'Ecart de poids T215'),
  ('00000000-0000-4000-b215-0000000000f6', 'avoir', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000f1',
   'Avoir brouillon', 'USD', 0, 'brouillon', NULL, NULL, NULL, -100, -100, 'Brouillon T215'),
  ('00000000-0000-4000-b215-0000000000f7', 'avoir', '00000000-0000-4000-b215-0000000000c1', '00000000-0000-4000-b215-0000000000f4',
   'Avoir sur FT-T215-0004', 'USD', 0, 'emise', 'AV-T215-0002', now(), '2001-08-26', -300, -300, 'Annulation T215');
INSERT INTO public.encaissements (facture_id, date_encaissement, montant, mode) VALUES
  ('00000000-0000-4000-b215-0000000000f3', '2001-08-20', 1000000, 'virement');
-- Facture Neemba controlee : ligne de C1 (ecart 50), ligne sans engin (ecart 20).
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b215-000000000301', '00000000-0000-4000-b215-0000000000c2', 'T215-AOUT', '2001-09-02', '2001-08-01', '2001-08-31', 'USD', 1070, 'controlee'),
  ('00000000-0000-4000-b215-000000000302', '00000000-0000-4000-b215-0000000000c2', 'T215-SAISIE', '2001-09-03', '2001-08-01', '2001-08-31', 'USD', 10, 'saisie');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture, montant_attendu, ecart) VALUES
  ('00000000-0000-4000-b215-000000000301', '00000000-0000-4000-b215-0000000000b1', 'C1 aout', 1050, 1000, 50),
  ('00000000-0000-4000-b215-000000000301', NULL, 'Transport engin', 20, 0, 20);
-- Releve CBG du site A : un ecart non decide, un concordant.
INSERT INTO public.releves_cbg (id, reference, periode_debut, periode_fin, site_id, statut) VALUES
  ('00000000-0000-4000-b215-0000000000e1', 'REL-T215-1', '2001-08-01', '2001-08-31', '00000000-0000-4000-b215-0000000000a1', 'rapproche');
INSERT INTO public.ecarts_releve_cbg (releve_id, nature, detail) VALUES
  ('00000000-0000-4000-b215-0000000000e1', 'absent_sigtb', 'Ticket 1'),
  ('00000000-0000-4000-b215-0000000000e1', 'concordant', 'Ticket 2');

-- Lecteur global
SELECT pg_temp.se_connecter('00000000-0000-4000-b215-000000000001');
SET LOCAL ROLE authenticated;

-- 1. Periode vide
CREATE TEMP TABLE vide AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-06-01', '2001-06-30', '00000000-0000-4000-b215-0000000000a1');
SELECT ok((SELECT bool_and(valeur IS NULL AND fiabilite = 'sans_donnees' AND verite = 'absent') FROM vide
            WHERE code IN ('tonnes_retenues', 'tonnes_provisoires', 'part_retenue', 'rotations_terminees', 'temps_cycle',
                           'ecarts_releve_ouverts', 'factures_emises', 'encaissements', 'ecart_neemba')),
  'periode vide : indicateurs J1 et J2 sans donnees, jamais 0');
SELECT ok((SELECT bool_and(periode_debut = '2001-06-01' AND periode_fin = '2001-06-30' AND calcule_le IS NOT NULL AND source <> '') FROM vide),
  'chaque ligne porte periode, source et heure de calcul');
SELECT ok((SELECT count(*) > 0 FROM vide WHERE code = 'tonnes_livrees'), 'reprise des indicateurs de pilotage');
SELECT is((SELECT count(*)::integer FROM vide WHERE verite NOT IN ('officiel', 'valide', 'provisoire', 'calcule', 'absent')), 0,
  'niveau de verite dans la liste du lot T4');

-- 2. Jeu de test, lecteur global, site A
CREATE TEMP TABLE a AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31', '00000000-0000-4000-b215-0000000000a1');
SELECT is((SELECT concat_ws('|', valeur, verite, fiabilite) FROM a WHERE code = 'tonnes_retenues'), '40.00|valide|partielle',
  'tonnes retenues : ligne facturable seule, partielle (un voyage provisoire)');
SELECT is((SELECT concat_ws('|', valeur, verite) FROM a WHERE code = 'tonnes_provisoires'), '38.00|provisoire',
  'tonnes provisoires disjointes du retenu');
SELECT is((SELECT valeur FROM a WHERE code = 'part_retenue'), 50.0::numeric, 'part retenue : 1 sur 2');
SELECT is((SELECT valeur FROM a WHERE code = 'rotations_terminees'), 2::numeric, 'rotations terminees du site');
SELECT is((SELECT valeur FROM a WHERE code = 'ecarts_releve_ouverts'), 1::numeric, 'ecart du releve non decide, concordant exclu');
SELECT is((SELECT concat_ws('|', valeur, unite, verite) FROM a WHERE code = 'factures_emises_usd'), '1300.00|USD|officiel',
  'factures CBG du site, brut officiel');
SELECT is((SELECT valeur FROM a WHERE code = 'facturation_nette_usd'), 800.00::numeric,
  'net = brut + avoirs emis (negatifs), avoir brouillon ignore');
SELECT ok((SELECT detail LIKE 'dont avoirs émis : -500.00 USD (2 avoir(s))' FROM a WHERE code = 'facturation_nette_usd'), 'detail dont avoirs');
SELECT is((SELECT valeur FROM a WHERE code = 'factures_emises_gnf'), 5000000.00::numeric, 'deuxieme devise : ligne propre, jamais additionnee');
SELECT is((SELECT valeur FROM a WHERE code = 'facturation_nette_gnf'), 5000000.00::numeric, 'net GNF sans avoir');
SELECT is((SELECT valeur FROM a WHERE code = 'encaissements_usd'), 400.00::numeric, 'encaissement de la periode');
SELECT is((SELECT valeur FROM a WHERE code = 'encaissements_gnf'), 1000000.00::numeric, 'encaissement GNF');
SELECT is((SELECT valeur FROM a WHERE code = 'factures_en_retard'), 1::numeric, 'facture echue non soldee ; facture soldee par avoir non comptee');
SELECT is((SELECT valeur FROM a WHERE code = 'creances_ouvertes_usd'), 400.00::numeric, 'creance = TTC + avoirs emis - encaissements (comme v_creances)');
SELECT is((SELECT valeur FROM a WHERE code = 'creances_ouvertes_gnf'), 4000000.00::numeric, 'creance GNF');
SELECT ok((SELECT bool_and(valeur IS NULL) FROM a WHERE code LIKE 'cout_par_tonne%'), 'cout par tonne : aucun engin chiffre, jamais estime');
-- D-225 (contre-revue) : factures Neemba sans site (camions communs a tous
-- les sites, fait metier PR #225) : aucun indicateur Neemba par site.
SELECT ok((SELECT valeur IS NULL AND detail = 'Factures Neemba non rattachées à un site (camions communs à tous les sites)' FROM a WHERE code = 'ecart_neemba'),
  'ecart Neemba : non rattache a un site, jamais filtre par vehicles.site_id');
SELECT ok((SELECT valeur IS NULL AND fiabilite = 'sans_donnees' FROM a WHERE code = 'factures_neemba_a_controler'), 'factures Neemba a controler : sans objet par site, jamais 0');

-- 3. Lecteur global, tous sites : aucune somme entre sites perdue
CREATE TEMP TABLE g AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31');
SELECT is((SELECT valeur FROM g WHERE code = 'factures_emises_usd'), 1800.00::numeric, 'global : factures des deux sites');
SELECT is((SELECT valeur FROM g WHERE code = 'ecart_neemba_usd'), 70.00::numeric, 'global : ligne sans engin comptee');
SELECT is((SELECT valeur FROM g WHERE code = 'factures_neemba_a_controler'), 1::numeric, 'global : facture saisie comptee');

-- 4. Filtre engin : sans objet pour la facturation, jamais une valeur non filtree
CREATE TEMP TABLE e AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31', NULL, '00000000-0000-4000-b215-0000000000b1');
SELECT ok((SELECT valeur IS NULL AND detail = 'Filtre engin sans objet pour cet indicateur' FROM e WHERE code = 'factures_emises'),
  'filtre engin : facturation sans objet');
RESET ROLE;

-- 5. Lecteur limite au site A
SELECT pg_temp.se_connecter('00000000-0000-4000-b215-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE s AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31');
SELECT is((SELECT valeur FROM s WHERE code = 'factures_emises_usd'), 1300.00::numeric, 'lecteur de site : factures de son site seulement');
SELECT ok((SELECT valeur IS NULL AND detail = 'Factures Neemba réservées aux comptes sans site (camions communs à tous les sites)' FROM s WHERE code = 'ecart_neemba'),
  'lecteur de site : ecart Neemba reserve aux comptes sans site (D-225)');
SELECT ok((SELECT valeur IS NULL AND detail = 'Site hors de votre périmètre de lecture'
             FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31', '00000000-0000-4000-b215-0000000000a2') x
            WHERE x.code = 'factures_emises'), 'lecteur de site : autre site refuse');
SELECT ok((SELECT bool_and(valeur IS NULL AND detail = 'Site hors de votre périmètre de lecture')
             FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31', '00000000-0000-4000-b215-0000000000a2') x
            WHERE x.code IN ('tonnes_retenues', 'tonnes_provisoires', 'part_retenue', 'rotations_terminees', 'temps_cycle', 'ecarts_releve_ouverts')),
  'lecteur de site : production, operations et releve d''un autre site refuses');
RESET ROLE;

-- 5 bis. Lecteur sans droit de facturation (dispatch) : reconciliation non lisible
SELECT pg_temp.se_connecter('00000000-0000-4000-b215-000000000004');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE dsp AS SELECT * FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31', '00000000-0000-4000-b215-0000000000a1');
SELECT is((SELECT libelle FROM dsp WHERE code = 'tonnes_provisoires'), 'Tonnage livré (réconciliation non lisible avec vos droits)',
  'dispatch : tonnage livre nomme comme tel, jamais dit provisoire');
SELECT is((SELECT valeur FROM dsp WHERE code = 'tonnes_provisoires'), 38.00::numeric, 'dispatch : tonnage livre pese');
SELECT ok((SELECT bool_and(valeur IS NULL AND detail = 'Non visible avec vos droits de lecture') FROM dsp WHERE code IN ('tonnes_retenues', 'part_retenue')),
  'dispatch : retenu et part retenue non visibles');
RESET ROLE;

-- 6. Lecteur sans droit
SELECT pg_temp.se_connecter('00000000-0000-4000-b215-000000000003');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT bool_and(valeur IS NULL AND detail = 'Non visible avec vos droits de lecture')
             FROM public.tableau_de_bord_indicateurs('2001-08-01', '2001-08-31') x
            WHERE x.code IN ('tonnes_retenues', 'factures_emises', 'encaissements', 'ecart_neemba', 'cout_par_tonne', 'rotations_terminees')),
  'sans droit : non visible, jamais 0');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
