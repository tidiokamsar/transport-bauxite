-- Tests T1-09, T1-11 (D-192) : controle de la facture du loueur sur les
-- heures productives eligibles, ventile par version du contrat, avec
-- tolerance parametree. Jeu isole (annee 2001). Tout est annule.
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

SELECT plan(12);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b695-000000000001', 'contrats.t095@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b695-000000000001', 'contract_manager', 'Contrats T095', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES ('00000000-0000-4000-b695-0000000000a1', 'Mine T095', 'mine');
-- Version 0 : chargeuse a 100 / h ; avenant au 16 septembre : 120 / h.
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-b695-0000000000c1', 'TEST-T095-LOC', 'Location T095', 'location', 'Neemba', 'USD', '2001-01-01', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b695-0000000000e0', '00000000-0000-4000-b695-0000000000c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b695-0000000000e1', '00000000-0000-4000-b695-0000000000c1', 1, 'Avenant', '2001-09-16');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, categorie_materiel) VALUES
  ('00000000-0000-4000-b695-0000000000e0', 'Chargeuse a l''heure', 'heure', 100, 'Chargeuse'),
  ('00000000-0000-4000-b695-0000000000e1', 'Chargeuse a l''heure', 'heure', 120, 'Chargeuse');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status) VALUES
  ('00000000-0000-4000-b695-0000000000b1', 'TEST-T095-CHG1', 'Test', 10, 'loader', 'active'),
  ('00000000-0000-4000-b695-0000000000b2', 'TEST-T095-CHG2', 'Test', 10, 'loader', 'active');
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut, etat) VALUES
  ('00000000-0000-4000-b695-0000000000f1', 'FP-T095-1', 'pointage_engins', '2001-09-10', '00000000-0000-4000-b695-0000000000a1', 'saisie', 'validee'),
  ('00000000-0000-4000-b695-0000000000f2', 'FP-T095-2', 'pointage_engins', '2001-09-20', '00000000-0000-4000-b695-0000000000a1', 'saisie', 'validee');
-- Chargeuse 1 : 10 h de marche dont 8 productives le 10 (v0), 5 h dont 4 le 20 (v1).
-- Chargeuse 2 : 10 h de marche, heures productives non saisies.
INSERT INTO public.pointages_engins (fiche_id, vehicle_id, index_debut, index_fin, heures_productives) VALUES
  ('00000000-0000-4000-b695-0000000000f1', '00000000-0000-4000-b695-0000000000b1', 100, 110, 8),
  ('00000000-0000-4000-b695-0000000000f2', '00000000-0000-4000-b695-0000000000b1', 110, 115, 4),
  ('00000000-0000-4000-b695-0000000000f1', '00000000-0000-4000-b695-0000000000b2', 200, 210, NULL);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture)
VALUES ('00000000-0000-4000-b695-000000000101', '00000000-0000-4000-b695-0000000000c1', 'NB-T095', '2001-10-02', '2001-09-01', '2001-09-30', 'USD', 3300);
-- Chargeuse 1 facturee 15 h (heures de marche) ; chargeuse 2 facturee 10 h.
INSERT INTO public.factures_fournisseur_lignes
  (facture_id, vehicle_id, libelle, categorie_materiel, quantite_facturee, unite_facturee, taux_facture, montant_facture) VALUES
  ('00000000-0000-4000-b695-000000000101', '00000000-0000-4000-b695-0000000000b1', 'T095-CHG1', 'Chargeuse', 15, 'heure', 120, 1800),
  ('00000000-0000-4000-b695-000000000101', '00000000-0000-4000-b695-0000000000b2', 'T095-CHG2', 'Chargeuse', 10, 'heure', 150, 1500);

SELECT pg_temp.se_connecter('00000000-0000-4000-b695-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$ SELECT public.controler_facture_fournisseur('00000000-0000-4000-b695-000000000101') $$, 'controle execute');

SELECT is((SELECT quantite_attendue FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG1'), 12.00::numeric,
  'heures productives validees (8 + 4), pas les heures de marche (15)');
SELECT is((SELECT montant_attendu FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG1'), 1280.00::numeric,
  'ventilation par version : 8 h x 100 + 4 h x 120');
SELECT is((SELECT taux_attendu FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG1'), NULL::numeric,
  'tarif different selon la version : pas de taux unique affiche');
SELECT ok((SELECT constat LIKE '%Tarif ventile sur 2 versions%' FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG1'),
  'la ventilation est expliquee');
SELECT is((SELECT (quantite_attendue, montant_attendu, ecart)::text FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG2'),
  '(,,)', 'heures productives absentes : rien d''attendu, rien d''estime');
SELECT ok((SELECT constat LIKE '%sans heures productives : a completer%' FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG2'),
  'ligne a completer');
SELECT is((SELECT montant_reclame FROM public.factures_fournisseur WHERE id = '00000000-0000-4000-b695-000000000101'), 520.00::numeric,
  'sans tolerance : l''ecart de 520 (1800 - 1280) est reclame');

-- Tolerance : 50 % du montant attendu couvre l'ecart de 520 sur 1280 ; la
-- ligne reste affichee mais n'est plus reclamee.
RESET ROLE;
INSERT INTO public.settings (key, value) VALUES ('tolerance_controle_loueur_pct', '{"value": "50"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
UPDATE public.factures_fournisseur SET statut = 'saisie' WHERE id = '00000000-0000-4000-b695-000000000101';
SET LOCAL ROLE authenticated;
SELECT is(public.controler_facture_fournisseur('00000000-0000-4000-b695-000000000101'), 0::numeric,
  'ecart dans la tolerance parametree : non reclame');
RESET ROLE;
SELECT throws_ok($$ INSERT INTO public.settings (key, value) VALUES ('tolerance_controle_loueur_pct', '{"value": "2,5"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value $$, '22023', NULL, 'tolerance mal formee refusee par le serveur');

-- Version unique entree en vigueur en cours de periode, aucune activite avant :
-- la periode sans version compte pour 0 (revue du 2026-11-23).
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, statut, etat) VALUES
  ('00000000-0000-4000-b695-0000000000f3', 'FP-T095-3', 'pointage_engins', '2001-09-20', '00000000-0000-4000-b695-0000000000a1', 'saisie', 'validee');
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-b695-0000000000c2', 'TEST-T095-LOC2', 'Location T095 bis', 'location', 'Neemba', 'USD', '2001-09-10', 'actif');
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b695-0000000000e2', '00000000-0000-4000-b695-0000000000c2', 0, 'Initial', '2001-09-10');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, categorie_materiel) VALUES
  ('00000000-0000-4000-b695-0000000000e2', 'Chargeuse a l''heure', 'heure', 100, 'Chargeuse');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status) VALUES
  ('00000000-0000-4000-b695-0000000000b3', 'TEST-T095-CHG3', 'Test', 10, 'loader', 'active');
INSERT INTO public.pointages_engins (fiche_id, vehicle_id, index_debut, index_fin, heures_productives) VALUES
  ('00000000-0000-4000-b695-0000000000f3', '00000000-0000-4000-b695-0000000000b3', 300, 310, 10);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture)
VALUES ('00000000-0000-4000-b695-000000000102', '00000000-0000-4000-b695-0000000000c2', 'NB-T095-2', '2001-10-02', '2001-09-01', '2001-09-30', 'USD', 1000);
INSERT INTO public.factures_fournisseur_lignes
  (facture_id, vehicle_id, libelle, categorie_materiel, quantite_facturee, unite_facturee, taux_facture, montant_facture) VALUES
  ('00000000-0000-4000-b695-000000000102', '00000000-0000-4000-b695-0000000000b3', 'T095-CHG3', 'Chargeuse', 10, 'heure', 100, 1000);
SELECT pg_temp.se_connecter('00000000-0000-4000-b695-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$ SELECT public.controler_facture_fournisseur('00000000-0000-4000-b695-000000000102') $$, 'controle du second contrat');
SELECT is((SELECT montant_attendu FROM public.factures_fournisseur_lignes WHERE libelle = 'T095-CHG3'), 1000.00::numeric,
  'periode sans version et sans activite : 0 ; 10 h x 100 apres la date d''effet');

SELECT * FROM finish();
ROLLBACK;
