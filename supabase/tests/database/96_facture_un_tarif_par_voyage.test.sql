-- Test D-192 : un seul tarif par voyage dans la facture CBG (tarif de l'engin,
-- sinon tarif general unique ; plusieurs tarifs generaux : refus). Jeu isole
-- (annee 2001). Tout est annule.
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

SELECT plan(7);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b696-000000000001', 'contrats.t096@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b696-000000000001', 'contract_manager', 'Contrats T096', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b696-0000000000a1', 'Mine T096', 'mine'),
  ('00000000-0000-4000-b696-0000000000a2', 'Stock T096', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b696-0000000000b1', 'TEST-T096-1', 'Test', 60, 'tipper'),
  ('00000000-0000-4000-b696-0000000000b2', 'TEST-T096-2', 'Test', 60, 'tipper');
-- Contrat A : tarif general 5 / t et tarif propre a l'engin 1 : 8 / t.
-- Contrat B : deux tarifs generaux a la tonne (ambigu).
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b696-0000000000c1', 'TEST-T096-A', 'Transport T096 A', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30),
  ('00000000-0000-4000-b696-0000000000c2', 'TEST-T096-B', 'Transport T096 B', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b696-0000000000e1', '00000000-0000-4000-b696-0000000000c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b696-0000000000e2', '00000000-0000-4000-b696-0000000000c2', 0, 'Initial', '2001-01-01');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin, ordre) VALUES
  ('00000000-0000-4000-b696-0000000000e1', 'Transport general', 'tonne', 5, NULL, 1),
  ('00000000-0000-4000-b696-0000000000e1', 'Transport engin 1', 'tonne', 8, '00000000-0000-4000-b696-0000000000b1', 2),
  ('00000000-0000-4000-b696-0000000000e2', 'Transport route 1', 'tonne', 5, NULL, 1),
  ('00000000-0000-4000-b696-0000000000e2', 'Transport route 2', 'tonne', 6, NULL, 2);
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b696-000000000101', 'T096-1', '2001-03-05', '00000000-0000-4000-b696-0000000000b1', '00000000-0000-4000-b696-0000000000a1', '00000000-0000-4000-b696-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b696-000000000102', 'T096-2', '2001-03-06', '00000000-0000-4000-b696-0000000000b2', '00000000-0000-4000-b696-0000000000a1', '00000000-0000-4000-b696-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b696-000000000201', 'T096-B1', '2001-03-05', '00000000-0000-4000-b696-0000000000b2', '00000000-0000-4000-b696-0000000000a1', '00000000-0000-4000-b696-0000000000a2', 'DELIVERED');
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut,
  tonnage_facturable, voyages_facturables) VALUES
  ('00000000-0000-4000-b696-0000000000d1', '00000000-0000-4000-b696-0000000000c1', '2001-03-01', '2001-03-31', 'recu', 2, 'cloturee', 84, 2),
  ('00000000-0000-4000-b696-0000000000d2', '00000000-0000-4000-b696-0000000000c2', '2001-03-01', '2001-03-31', 'recu', 2, 'cloturee', 40, 1);
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-b696-0000000000d1', '00000000-0000-4000-b696-000000000101', 'T096-1', '2001-03-05', '00000000-0000-4000-b696-0000000000b1', 40),
  ('00000000-0000-4000-b696-0000000000d1', '00000000-0000-4000-b696-000000000102', 'T096-2', '2001-03-06', '00000000-0000-4000-b696-0000000000b2', 44),
  ('00000000-0000-4000-b696-0000000000d2', '00000000-0000-4000-b696-000000000201', 'T096-B1', '2001-03-05', '00000000-0000-4000-b696-0000000000b2', 40);

SELECT pg_temp.se_connecter('00000000-0000-4000-b696-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE f096 AS SELECT public.generer_facture('00000000-0000-4000-b696-0000000000d1', 0, NULL) AS fa;

SELECT is((SELECT count(*)::int FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f096)), 2,
  'deux tarifs dans la version : une ligne par tarif applique');
SELECT is((SELECT sum(quantite) FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f096)), 84::numeric,
  'le tonnage n''est facture qu''une fois (40 + 44), pas deux');
SELECT is((SELECT montant FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f096) AND libelle LIKE 'Transport engin 1 - TEST-T096-1%'),
  320.00::numeric, 'engin 1 : son tarif propre (40 x 8)');
SELECT is((SELECT montant FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f096) AND libelle LIKE 'Transport general%'),
  220.00::numeric, 'autre engin : tarif general (44 x 5)');
SELECT throws_ok($$ SELECT public.generer_facture('00000000-0000-4000-b696-0000000000d2', 0, NULL) $$,
  '22023', 'Version 0 du contrat : plusieurs tarifs generaux a la tonne, choix impossible sans regle',
  'plusieurs tarifs generaux a la tonne : facture refusee');

-- Contrat B corrige : plus de tarif general, seulement un tarif propre a un
-- autre engin ; le voyage de l'engin 2 n'a aucun tarif : refus.
RESET ROLE;
DELETE FROM public.contrat_tarifs WHERE version_id = '00000000-0000-4000-b696-0000000000e2';
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin) VALUES
  ('00000000-0000-4000-b696-0000000000e2', 'Transport engin 1', 'tonne', 8, '00000000-0000-4000-b696-0000000000b1');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.generer_facture('00000000-0000-4000-b696-0000000000d2', 0, NULL) $$,
  '22023', '1 voyage(s) sans tarif a la tonne applicable (ni tarif de l''engin, ni tarif general de la version)',
  'voyage sans tarif applicable : facture refusee');

-- Deux tarifs a la tonne pour le meme engin : refus.
RESET ROLE;
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin) VALUES
  ('00000000-0000-4000-b696-0000000000e2', 'Transport engin 2 a', 'tonne', 7, '00000000-0000-4000-b696-0000000000b2'),
  ('00000000-0000-4000-b696-0000000000e2', 'Transport engin 2 b', 'tonne', 9, '00000000-0000-4000-b696-0000000000b2');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.generer_facture('00000000-0000-4000-b696-0000000000d2', 0, NULL) $$,
  '22023', 'Version 0 (TEST-T096-2) du contrat : plusieurs tarifs a la tonne pour le meme engin, choix impossible sans regle',
  'deux tarifs pour le meme engin : facture refusee');

SELECT * FROM finish();
ROLLBACK;
