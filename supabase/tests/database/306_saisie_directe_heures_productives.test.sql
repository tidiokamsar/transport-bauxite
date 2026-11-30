-- Test D-263 (migration 20270116090000) : un pointage direct ne peut jamais
-- rendre facturables toutes les heures moteur (correctif D-193 repris). Engin
-- facture a l'heure : pointage sans heures productives refuse a la saisie,
-- avant toute fiche ; heures productives superieures aux heures moteur
-- refusees ; heures productives saisies gardees telles quelles, jamais
-- deduites ; le controle de la facture Neemba attend les heures productives
-- (6 h), pas les heures moteur (8 h). Engin non facture a l'heure : heures
-- productives absentes restent absentes. Jeu isole (annee 2001), annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(15);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Jeu de donnees commun aux tests 300 a 309 ---------------------------------------------------------
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d263-000000000001', 'pompiste1.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000002', 'pompiste2.d263@exemple.invalid'),
  ('00000000-0000-4000-d263-000000000003', 'valideur.d263@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d263-0000000000a1', 'Mine D263', 'mine'),
  ('00000000-0000-4000-d263-0000000000a2', 'Port D263', 'port');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d263-000000000001', 'operations_manager', 'Pompiste Un D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000002', 'operations_manager', 'Pompiste Deux D263', 'active', NULL),
  ('00000000-0000-4000-d263-000000000003', 'operations_manager', 'Valideur D263', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d263-000000000001', '00000000-0000-4000-d263-000000000002',
                                          '00000000-0000-4000-d263-000000000003']::uuid[]) u,
                             unnest(ARRAY['fuel', 'maintenance', 'vehicles']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Postes de test seuls actifs (la deduction du poste par l'heure en depend).
UPDATE public.work_shifts SET is_active = false;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order, is_active) VALUES
  ('00000000-0000-4000-d263-0000000000e1', 'd263_jour', 'Jour D263', '06:00', '18:00', 92631, true),
  ('00000000-0000-4000-d263-0000000000e2', 'd263_nuit', 'Nuit D263', '18:00', '06:00', 92632, true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres) VALUES
  ('00000000-0000-4000-d263-0000000000c1', 'TEST-D263-C1', 'Cuve D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a1', 30000),
  ('00000000-0000-4000-d263-0000000000c2', 'TEST-D263-C2', 'Cuve port D263', 'cuve_fixe', '00000000-0000-4000-d263-0000000000a2', 30000);
-- Le camion est rattache au port : le site du plein vient de la cuve.
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d263-0000000000b1', 'TEST-D263-CAM1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d263-0000000000a2'),
  ('00000000-0000-4000-d263-0000000000b2', 'TEST-D263-CHG1', 'Test', 0, 'loader', 'active', NULL);


INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-d263-000000000003'::uuid, m, 'ecriture' FROM unnest(ARRAY['contracts', 'invoices']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-d263-000000000c10', 'TEST-D263-LOC', 'Location D263', 'location', 'Neemba', 'USD', '2001-01-01', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-d263-000000000d10', '00000000-0000-4000-d263-000000000c10', 0, 'Initial', '2001-01-01');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, contrat_id) VALUES
  ('00000000-0000-4000-d263-0000000000b3', 'TEST-D263-CHG-H', 'Test', 0, 'loader', 'active', '00000000-0000-4000-d263-000000000c10');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin) VALUES
  ('00000000-0000-4000-d263-000000000d10', 'Chargeuse D263 a l''heure', 'heure', 100, '00000000-0000-4000-d263-0000000000b3');
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture)
VALUES ('00000000-0000-4000-d263-000000000f10', '00000000-0000-4000-d263-000000000c10', 'NB-D263', '2001-07-02', '2001-06-01', '2001-06-30', 'USD', 800);
-- Neemba facture les 8 heures moteur.
INSERT INTO public.factures_fournisseur_lignes
  (facture_id, vehicle_id, libelle, quantite_facturee, unite_facturee, taux_facture, montant_facture) VALUES
  ('00000000-0000-4000-d263-000000000f10', '00000000-0000-4000-d263-0000000000b3', 'D263-CHG-H', 8, 'heure', 100, 800);

SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok(public.heures_productives_exigees('00000000-0000-4000-d263-0000000000b3', '2001-06-10'), 'engin facture a l''heure a la date du poste');
SELECT throws_like($$SELECT public.saisir_pointage_terrain('d263-hp-sans-001', '00000000-0000-4000-d263-0000000000b3', 100, 108, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')$$,
  'Heures productives requises%', 'engin a l''heure : pointage direct sans heures productives refuse a la saisie');
SELECT throws_like($$SELECT public.saisir_pointage_terrain('d263-hp-trop-001', '00000000-0000-4000-d263-0000000000b3', 100, 108, 8.5,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')$$,
  'Heures productives (8.5) superieures aux heures moteur (8)%', 'heures productives au-dela des heures moteur refusees');
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.fiches_terrain WHERE vehicle_id = '00000000-0000-4000-d263-0000000000b3'), 0,
  'aucune fiche creee par les pointages refuses');

SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.h', public.saisir_pointage_terrain('d263-hp-ok-0001', '00000000-0000-4000-d263-0000000000b3', 100, 108, 6,
  '[{"debut": "12:00", "fin": "13:00", "cause": "Attente des camions"}]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL,
  '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
SELECT set_config('t.n', public.saisir_pointage_terrain('d263-hp-libre-01', '00000000-0000-4000-d263-0000000000b2', 300, 308, NULL,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e1', '2001-06-10')::text, true);
SELECT set_config('t.z', public.saisir_pointage_terrain('d263-hp-zero-01', '00000000-0000-4000-d263-0000000000b3', 108, 112, 0,
  '[]'::jsonb, '00000000-0000-4000-d263-0000000000a1', NULL, '00000000-0000-4000-d263-0000000000e2', '2001-06-10')::text, true);
RESET ROLE;
SELECT is((SELECT donnees ->> 'heures_productives' FROM public.fiches_lignes_generiques WHERE id = (current_setting('t.h')::jsonb ->> 'ligne_id')::uuid),
  '6', 'heures productives gardees telles que saisies (6), distinctes des heures moteur (8)');
SELECT ok(NOT ((SELECT donnees FROM public.fiches_lignes_generiques WHERE id = (current_setting('t.n')::jsonb ->> 'ligne_id')::uuid) ? 'heures_productives'),
  'engin non facture a l''heure, heures productives non notees : absentes, jamais deduites des heures moteur');
SELECT ok(current_setting('t.z')::jsonb -> 'signalements' @> '[{"code": "heures_productives_nulles"}]',
  'zero heure productive pour des heures moteur : accepte, signale au valideur');

-- Avant validation : le controle Neemba n'attend rien (aucun pointage valide).
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.controler_facture_fournisseur('00000000-0000-4000-d263-000000000f10')$$, 'controle Neemba avant validation');
RESET ROLE;
SELECT is((SELECT coalesce(quantite_attendue, 0) FROM public.factures_fournisseur_lignes WHERE libelle = 'D263-CHG-H'), 0::numeric,
  'avant validation : aucune heure attendue, le pointage direct ne compte pas');

-- Validation : seules les heures productives deviennent attendues.
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(public.valider_fiche((current_setting('t.h')::jsonb ->> 'fiche_id')::uuid, 'Pointage verifie'), 'validee', 'pointage valide');
SELECT is(public.valider_fiche((current_setting('t.n')::jsonb ->> 'fiche_id')::uuid, 'Pointage verifie'), 'validee', 'pointage sans heures productives valide');
RESET ROLE;
SELECT ok((SELECT heures_productives = 6 AND heures_marche = 8 FROM public.pointages_engins
            WHERE fiche_id = (current_setting('t.h')::jsonb ->> 'fiche_id')::uuid),
  'pointage ecrit : 6 heures productives pour 8 heures moteur');
SELECT ok((SELECT heures_productives IS NULL AND heures_marche = 8 FROM public.pointages_engins
            WHERE fiche_id = (current_setting('t.n')::jsonb ->> 'fiche_id')::uuid),
  'pointage sans heures productives : NULL, jamais les 8 heures moteur');
UPDATE public.factures_fournisseur SET statut = 'saisie' WHERE id = '00000000-0000-4000-d263-000000000f10';
SELECT pg_temp.se_connecter('00000000-0000-4000-d263-000000000003');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.controler_facture_fournisseur('00000000-0000-4000-d263-000000000f10')$$, 'controle Neemba apres validation');
RESET ROLE;
SELECT is((SELECT (quantite_attendue, montant_attendu)::text FROM public.factures_fournisseur_lignes WHERE libelle = 'D263-CHG-H'),
  '(6.00,600.00)', 'facture Neemba : 6 heures productives attendues (600), jamais les 8 heures moteur facturees');

SELECT * FROM finish();
ROLLBACK;
