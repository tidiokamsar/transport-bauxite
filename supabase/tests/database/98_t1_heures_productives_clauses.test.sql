-- Test T1 restes (D-193) : heures productives exigees sur la FP des engins
-- factures a l'heure (T1-10, migration 20261210110000) ; clauses chiffrees a
-- la version de leur periode, refus sur avenant chevauchant (20261210100000) ;
-- dossier financier : repli explicite et clause d'une ligne (20261210090000) ;
-- colonnes heritees de trips commentees (T1-04, 20261210120000).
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

SELECT plan(31);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b698-000000000001', 'flotte.t098@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b698-000000000001', 'operations_manager', 'Flotte T098', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-b698-000000000001', m, 'ecriture' FROM unnest(ARRAY['maintenance', 'contracts', 'invoices', 'trips']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b698-0000000000a1', 'Mine T098', 'mine');
-- Contrats de location : L1 tarifs par engin (heure, puis km apres l'avenant
-- du 16 juin) ; L2 tarif general unique a l'heure ; L3 tarif par categorie
-- seulement ; L4 en brouillon (non signe) ; L5 deux tarifs generaux.
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-b698-0000000000c1', 'TEST-T098-L1', 'Location T098 L1', 'location', 'Loueur', 'USD', '2001-01-01', 'actif'),
  ('00000000-0000-4000-b698-0000000000c2', 'TEST-T098-L2', 'Location T098 L2', 'location', 'Loueur', 'USD', '2001-01-01', 'actif'),
  ('00000000-0000-4000-b698-0000000000c3', 'TEST-T098-L3', 'Location T098 L3', 'location', 'Loueur', 'USD', '2001-01-01', 'actif'),
  ('00000000-0000-4000-b698-0000000000c4', 'TEST-T098-L4', 'Location T098 L4', 'location', 'Loueur', 'USD', '2001-01-01', 'brouillon'),
  ('00000000-0000-4000-b698-0000000000c5', 'TEST-T098-CBG', 'Transport T098', 'client', 'CBG', 'USD', '2001-01-01', 'actif'),
  ('00000000-0000-4000-b698-0000000000c6', 'TEST-T098-CBG2', 'Transport T098 bis', 'client', 'CBG', 'USD', '2001-05-10', 'actif'),
  ('00000000-0000-4000-b698-0000000000c7', 'TEST-T098-L5', 'Location T098 L5', 'location', 'Loueur', 'USD', '2001-01-01', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b698-0000000000d1', '00000000-0000-4000-b698-0000000000c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b698-0000000000d2', '00000000-0000-4000-b698-0000000000c1', 1, 'Avenant km', '2001-06-16'),
  ('00000000-0000-4000-b698-0000000000d3', '00000000-0000-4000-b698-0000000000c2', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b698-0000000000d4', '00000000-0000-4000-b698-0000000000c3', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b698-0000000000d5', '00000000-0000-4000-b698-0000000000c4', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b698-0000000000d6', '00000000-0000-4000-b698-0000000000c5', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b698-0000000000d7', '00000000-0000-4000-b698-0000000000c5', 1, 'Avenant 1', '2001-06-16'),
  ('00000000-0000-4000-b698-0000000000d8', '00000000-0000-4000-b698-0000000000c6', 0, 'Initial', '2001-05-10'),
  ('00000000-0000-4000-b698-0000000000d9', '00000000-0000-4000-b698-0000000000c7', 0, 'Initial', '2001-01-01');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, contrat_id) VALUES
  ('00000000-0000-4000-b698-0000000000b1', 'T098-CHARG-1', 'Test', 0, 'loader', NULL),
  ('00000000-0000-4000-b698-0000000000b2', 'T098-CHARG-2', 'Test', 0, 'loader', '00000000-0000-4000-b698-0000000000c2'),
  ('00000000-0000-4000-b698-0000000000b3', 'T098-CHARG-3', 'Test', 0, 'loader', '00000000-0000-4000-b698-0000000000c3'),
  ('00000000-0000-4000-b698-0000000000b4', 'T098-CHARG-4', 'Test', 0, 'loader', NULL),
  ('00000000-0000-4000-b698-0000000000b5', 'T098-CHARG-5', 'Test', 0, 'loader', '00000000-0000-4000-b698-0000000000c2'),
  ('00000000-0000-4000-b698-0000000000b6', 'T098-CHARG-6', 'Test', 0, 'loader', '00000000-0000-4000-b698-0000000000c7');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin, categorie_materiel) VALUES
  ('00000000-0000-4000-b698-0000000000d1', 'Chargeuse 1 a l''heure', 'heure', 100, '00000000-0000-4000-b698-0000000000b1', NULL),
  ('00000000-0000-4000-b698-0000000000d2', 'Chargeuse 1 au km', 'km', 3, '00000000-0000-4000-b698-0000000000b1', NULL),
  ('00000000-0000-4000-b698-0000000000d3', 'Location generale a l''heure', 'heure', 90, NULL, NULL),
  ('00000000-0000-4000-b698-0000000000d4', 'Chargeuses a l''heure', 'heure', 80, NULL, 'chargeuse'),
  ('00000000-0000-4000-b698-0000000000d5', 'Chargeuse 4 a l''heure', 'heure', 70, '00000000-0000-4000-b698-0000000000b4', NULL),
  -- Engin 5 : contrat L2 (general a l'heure) mais tarif propre au km dans L2,
  -- et un tarif horaire dans L1 (autre contrat que le sien).
  ('00000000-0000-4000-b698-0000000000d3', 'Chargeuse 5 au km', 'km', 4, '00000000-0000-4000-b698-0000000000b5', NULL),
  ('00000000-0000-4000-b698-0000000000d1', 'Chargeuse 5 a l''heure (L1)', 'heure', 95, '00000000-0000-4000-b698-0000000000b5', NULL),
  ('00000000-0000-4000-b698-0000000000d9', 'Location generale A', 'heure', 60, NULL, NULL),
  ('00000000-0000-4000-b698-0000000000d9', 'Location generale B', 'heure', 65, NULL, NULL);

-- 1. Tarif applicable a l'engin a la date (D-033, version_contrat_applicable)
SELECT pg_temp.se_connecter('00000000-0000-4000-b698-000000000001');
SET LOCAL ROLE authenticated;
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b1', '2001-06-10'), true,
  'tarif propre a l''engin a l''heure : heures productives exigees');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b1', '2001-06-20'), false,
  'apres l''avenant (tarif au km) : facultatives, la date du pointage decide');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b2', '2001-06-10'), true,
  'contrat de l''engin a tarif general unique a l''heure : exigees');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b3', '2001-06-10'), false,
  'tarif par categorie seulement : non rattachable a l''engin, facultatives (jamais supposees)');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b4', '2001-06-10'), false,
  'contrat en brouillon : aucun tarif applicable');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b5', '2001-06-10'), false,
  'tarif propre a l''engin (km) prioritaire sur le tarif general horaire de son contrat ; tarif d''un autre contrat ignore');
SELECT is(public.heures_productives_exigees('00000000-0000-4000-b698-0000000000b6', '2001-06-10'), false,
  'contrat de l''engin a deux tarifs generaux : aucun choix, non exige');
RESET ROLE;

-- 2. Saisie de la FP (saisir_pointage_fiche) ---------------------------------
-- Fiches posees en fixture hors session (le cycle D-089 est couvert par le test 71).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, etat) VALUES
  ('00000000-0000-4000-b698-0000000000f1', 'FP-T098-1', 'pointage_engins', '2001-06-10', '00000000-0000-4000-b698-0000000000a1', 'retournee'),
  ('00000000-0000-4000-b698-0000000000f2', 'FP-T098-2', 'pointage_engins', '2001-06-20', '00000000-0000-4000-b698-0000000000a1', 'retournee');
SELECT pg_temp.se_connecter('00000000-0000-4000-b698-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_like($$SELECT public.saisir_pointage_fiche('00000000-0000-4000-b698-0000000000f1', '00000000-0000-4000-b698-0000000000b1', 100, 108)$$,
  'Heures productives requises%', 'engin a l''heure : pointage sans heures productives refuse a la saisie');
SELECT throws_like($$SELECT public.saisir_pointage_fiche('00000000-0000-4000-b698-0000000000f1', '00000000-0000-4000-b698-0000000000b1', 100, 108, 8.5)$$,
  'Heures productives (8.5) superieures aux heures moteur (8)%', 'heures productives superieures aux heures de marche : refus serveur');
SELECT lives_ok($$SELECT public.saisir_pointage_fiche('00000000-0000-4000-b698-0000000000f1', '00000000-0000-4000-b698-0000000000b1', 100, 108, 7)$$,
  'engin a l''heure : pointage avec heures productives accepte');
SELECT lives_ok($$SELECT public.saisir_pointage_fiche('00000000-0000-4000-b698-0000000000f2', '00000000-0000-4000-b698-0000000000b1', 108, 116)$$,
  'meme engin apres l''avenant au km : heures productives facultatives');
RESET ROLE;
SELECT ok(NOT has_function_privilege('authenticated', 'public.saisir_pointage(uuid, uuid, numeric, numeric, text, text, jsonb)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.saisir_pointage(uuid, uuid, numeric, numeric, text, text, jsonb)', 'EXECUTE'),
  'saisie heritee saisir_pointage (sans heures productives) fermee aux comptes : plus de contournement');

-- 3. FP au moteur generique : controle puis validation -----------------------
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, etat, vehicle_id) VALUES
  ('00000000-0000-4000-b698-0000000000f3', 'FP-T098-3', 'pointage_engins', '2001-06-11', '00000000-0000-4000-b698-0000000000a1', 'a_controler',
   '00000000-0000-4000-b698-0000000000b2');
INSERT INTO public.fiches_lignes_generiques (fiche_id, rang, donnees) VALUES
  ('00000000-0000-4000-b698-0000000000f3', 1, '{"index_debut": "200", "index_fin": "208"}');
SELECT pg_temp.se_connecter('00000000-0000-4000-b698-000000000001');
CREATE TEMP TABLE IF NOT EXISTS ecarts_fiche (code text, gravite text, libelle text, objet text, attendu text, constate text);
SELECT public.fiche_ecarts_pointage_engins('00000000-0000-4000-b698-0000000000f3');
SELECT is((SELECT string_agg(code || ':' || gravite, ',') FROM pg_temp.ecarts_fiche WHERE code LIKE 'heures_productives%'),
  'heures_productives_requises:alerte', 'controle de la FP : heures productives requises signalees en alerte');
SELECT throws_like($$SELECT public.fiche_ligne_pointage_engins(f, '{}'::jsonb) FROM public.fiches_terrain f WHERE f.id = '00000000-0000-4000-b698-0000000000f3'$$,
  'Heures productives requises%', 'validation de la FP : application refusee sans heures productives');
UPDATE public.fiches_lignes_generiques SET donnees = donnees || '{"heures_productives": "0"}'
 WHERE fiche_id = '00000000-0000-4000-b698-0000000000f3';
DELETE FROM pg_temp.ecarts_fiche;
SELECT public.fiche_ecarts_pointage_engins('00000000-0000-4000-b698-0000000000f3');
SELECT is((SELECT string_agg(code || ':' || gravite, ',') FROM pg_temp.ecarts_fiche WHERE code LIKE 'heures_productives%'),
  'heures_productives_nulles:alerte', 'zero heure productive pour 8 h moteur : signale');
UPDATE public.fiches_lignes_generiques SET donnees = donnees || '{"heures_productives": "6"}'
 WHERE fiche_id = '00000000-0000-4000-b698-0000000000f3';
DELETE FROM pg_temp.ecarts_fiche;
SELECT public.fiche_ecarts_pointage_engins('00000000-0000-4000-b698-0000000000f3');
SELECT is((SELECT count(*)::int FROM pg_temp.ecarts_fiche WHERE code LIKE 'heures_productives%'), 0,
  'heures productives saisies : plus d''ecart');
SELECT lives_ok($$SELECT public.fiche_ligne_pointage_engins(f, '{}'::jsonb) FROM public.fiches_terrain f WHERE f.id = '00000000-0000-4000-b698-0000000000f3'$$,
  'validation de la FP : pointage ecrit avec ses heures productives');

-- 4. Clauses chiffrees : un rapport par version, parcours complet -----------
INSERT INTO public.contrat_engagements (id, version_id, indicateur, libelle, seuil, unite, sens, periodicite) VALUES
  ('00000000-0000-4000-b698-0000000000e1', '00000000-0000-4000-b698-0000000000d6', 'disponibilite', 'Disponibilite', 90, '%', 'minimum', 'mois');
INSERT INTO public.contrat_clauses (id, version_id, type_clause, libelle, engagement_id, declenchement, base, valeur) VALUES
  ('00000000-0000-4000-b698-0000000000e2', '00000000-0000-4000-b698-0000000000d6', 'penalite', 'Penalite T098',
   '00000000-0000-4000-b698-0000000000e1', 'non_tenu', 'montant', 100);
-- Fixtures : mai remis (version 0) ; rapport remis a cheval (anterieur aux
-- gardes) ; brouillon a cheval ; rapport remis de juin du contrat CBG2.
INSERT INTO public.rapports_performance (id, contrat_id, periode_debut, periode_fin, contenu, statut, remis_le, remis_a)
SELECT x.id::uuid, x.contrat::uuid, x.debut::date, x.fin::date,
       '{"engagements": [{"engagement_id": "00000000-0000-4000-b698-0000000000e1", "conforme": false}]}', x.statut,
       CASE WHEN x.statut = 'remis' THEN x.fin::date + 5 END, CASE WHEN x.statut = 'remis' THEN 'CBG' END
  FROM (VALUES ('00000000-0000-4000-b698-0000000001a2', '00000000-0000-4000-b698-0000000000c5', '2001-05-01', '2001-05-31', 'remis'),
               ('00000000-0000-4000-b698-0000000001a1', '00000000-0000-4000-b698-0000000000c5', '2001-06-10', '2001-06-25', 'remis'),
               ('00000000-0000-4000-b698-0000000001a4', '00000000-0000-4000-b698-0000000000c5', '2001-06-05', '2001-06-20', 'brouillon'),
               ('00000000-0000-4000-b698-0000000001a5', '00000000-0000-4000-b698-0000000000c6', '2001-06-01', '2001-06-30', 'remis'))
       AS x(id, contrat, debut, fin, statut);
SELECT pg_temp.se_connecter('00000000-0000-4000-b698-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_rapport_performance('00000000-0000-4000-b698-0000000000c5', '2001-06-01', '2001-06-30')$$, '22023',
  'Periode du 01/06/2001 au 30/06/2001 a cheval sur version 1 au 16/06/2001 : un rapport par version, generer les periodes du 01/06/2001 au 15/06/2001, du 16/06/2001 au 30/06/2001',
  'mois de l''avenant : rapport refuse, message exact des periodes a generer');
CREATE TEMP TABLE j1 AS SELECT public.generer_rapport_performance('00000000-0000-4000-b698-0000000000c5', '2001-06-01', '2001-06-15') AS id;
SELECT lives_ok($$SELECT public.marquer_rapport_remis((SELECT id FROM j1), '2001-06-20', 'CBG')$$, 'premiere moitie (version 0) generee et remise');
SELECT is(public.calculer_clauses((SELECT id FROM j1)), 1, 'premiere moitie : la clause de la version 0 est calculee');
CREATE TEMP TABLE j2 AS SELECT public.generer_rapport_performance('00000000-0000-4000-b698-0000000000c5', '2001-06-16', '2001-06-30') AS id;
SELECT public.marquer_rapport_remis((SELECT id FROM j2), '2001-07-05', 'CBG');
SELECT is(public.calculer_clauses((SELECT id FROM j2)), 0, 'seconde moitie (version 1, sans clause) : la clause de la version 0 ne s''applique plus');
SELECT is(public.calculer_clauses('00000000-0000-4000-b698-0000000001a2'), 1, 'mai (version 0 seule) : clause calculee');
SELECT throws_like($$SELECT public.calculer_clauses('00000000-0000-4000-b698-0000000001a1')$$,
  'Rapport remis : Periode du 10/06/2001 au 25/06/2001 a cheval sur version 1 au 16/06/2001 : un rapport par version, generer les periodes du 10/06/2001 au 15/06/2001, du 16/06/2001 au 25/06/2001. Clauses non calculees%',
  'rapport remis a cheval (anterieur aux gardes) : calcul refuse, jamais suppose');
SELECT throws_like($$SELECT public.marquer_rapport_remis('00000000-0000-4000-b698-0000000001a4', '2001-06-25', 'CBG')$$,
  'Periode du 05/06/2001 au 20/06/2001 a cheval%', 'brouillon a cheval : remise refusee (se regenere avec une fin plus courte)');
SELECT throws_ok($$SELECT public.generer_rapport_performance('00000000-0000-4000-b698-0000000000c6', '2001-05-01', '2001-05-31')$$, '22023',
  'Periode du 01/05/2001 au 31/05/2001 a cheval sur version 0 au 10/05/2001 (aucune version avant, pas de rapport avant cette date) : un rapport par version, generer les periodes du 10/05/2001 au 31/05/2001',
  'contrat entrant en vigueur en cours de mois : premier rapport a partir de la date d''effet');
RESET ROLE;
SELECT throws_like($$SELECT public.controler_date_avenant('00000000-0000-4000-b698-0000000000c6', '2001-06-05')$$,
  'Rapport de performance remis jusqu''au 30/06/2001%', 'avenant a l''interieur d''un rapport remis : refuse');
SELECT lives_ok($$SELECT public.controler_date_avenant('00000000-0000-4000-b698-0000000000c6', '2001-07-01')$$,
  'avenant apres le dernier rapport remis : accepte');

-- 5. Dossier financier : repli explicite, clause d'une ligne -----------------
INSERT INTO public.factures (id, numero, type, contrat_id, objet, periode_debut, periode_fin, devise, taux_taxe_pct, montant_ht, montant_taxe,
                             montant_ttc, statut, date_emission) VALUES
  ('00000000-0000-4000-b698-0000000000f9', 'TEST-T098-FAC', 'facture', '00000000-0000-4000-b698-0000000000c5', 'Facture anterieure',
   '2001-07-01', '2001-07-31', 'USD', 0, 100, 0, 100, 'emise', '2001-07-05');
INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, calcul_clause_id) VALUES
  ('00000000-0000-4000-b698-0000000000f9', 1, 'Transport sans version', 1, 'forfait', 100, 100, NULL);
SELECT pg_temp.se_connecter('00000000-0000-4000-b698-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT (d -> 'contrat' -> 'versions_appliquees' -> 0 ->> 'numero') || ':' || left(d -> 'contrat' -> 'versions_appliquees' -> 0 ->> 'base', 6)
             FROM (SELECT public.dossier_financier('00000000-0000-4000-b698-0000000000f9') AS d) x),
  '1:repli ', 'aucune ligne versionnee : repli affiche comme tel (version a la date d''emission)');
SELECT is((SELECT (public.dossier_financier('00000000-0000-4000-b698-0000000000f9') -> 'contrat' ->> 'lignes_sans_version')::int), 1,
  'lignes sans version comptees');
RESET ROLE;
INSERT INTO public.facture_lignes (facture_id, ordre, libelle, quantite, unite, prix_unitaire, montant, calcul_clause_id)
SELECT '00000000-0000-4000-b698-0000000000f9', 900, 'Penalite T098', 1, 'forfait', -100, -100, k.id
  FROM public.calculs_clauses k WHERE k.clause_id = '00000000-0000-4000-b698-0000000000e2' AND k.rapport_id = '00000000-0000-4000-b698-0000000001a2';
SET LOCAL ROLE authenticated;
SELECT is((SELECT (l -> 'clause' ->> 'libelle') || ':' || (l -> 'contrat_version' ->> 'numero')
             FROM (SELECT public.dossier_financier('00000000-0000-4000-b698-0000000000f9') AS d) x, jsonb_array_elements(d -> 'lignes') l
            WHERE (l ->> 'ordre')::int = 900),
  'Penalite T098:0', 'ligne de clause : clause lue par son calcul et version de la clause');
RESET ROLE;

-- 6. Colonnes heritees de trips (T1-04) ----------------------------------------
SELECT is((SELECT count(*)::int FROM unnest(ARRAY['gross_weight', 'tare_weight', 'net_weight', 'load_weight', 'net_weight_reception', 'accepted_tonnage']) c
            WHERE col_description('public.trips'::regclass, (SELECT attnum FROM pg_attribute WHERE attrelid = 'public.trips'::regclass AND attname = c))
                  LIKE 'Heritee (P05-a, D-193)%v_tonnage_voyages%'), 6,
  'les six colonnes de poids heritees de trips designent la source unique v_tonnage_voyages');

SELECT * FROM finish();
ROLLBACK;
