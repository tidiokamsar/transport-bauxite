-- Tests R0 du recentrage : lecture des pieces de leur domaine pour les roles
-- contrats et finance (D-276, migration 20270116100000_r0_lecture_engins_contrats) :
-- engins, factures du loueur et bons de commande a payer, immobilisations.
-- La matrice D-275 retire le module des engins au charge de contrats et au
-- comptable ; la politique lecture_contrats_finance leur rend la lecture des
-- lignes d'engins de leur perimetre, sans module ni ecriture.
-- Jeu isole (comptes et engins du test). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(17);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-0000000321a1', 'Site R0 engins A (test)', 'mine'),
  ('00000000-0000-4000-9000-0000000321a2', 'Site R0 engins B (test)', 'mine');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-0000000321b1', 'TEST-R0-ENG-A', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-0000000321a1'),
  ('00000000-0000-4000-9000-0000000321b2', 'TEST-R0-ENG-B', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-9000-0000000321a2');

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-0000000321c1', 'contrats.r0.engins@exemple.invalid'),
  ('00000000-0000-4000-9000-0000000321c2', 'compta.r0.engins@exemple.invalid'),
  ('00000000-0000-4000-9000-0000000321c3', 'chauffeur.r0.engins@exemple.invalid'),
  ('00000000-0000-4000-9000-0000000321c4', 'compta.global.r0.engins@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-0000000321c1', 'contract_manager', 'Contrats R0 (test)', 'active', '00000000-0000-4000-9000-0000000321a1'),
  ('00000000-0000-4000-9000-0000000321c2', 'accountant', 'Comptable R0 (test)', 'active', '00000000-0000-4000-9000-0000000321a1'),
  ('00000000-0000-4000-9000-0000000321c3', 'driver', 'Chauffeur R0 (test)', 'active', '00000000-0000-4000-9000-0000000321a1'),
  ('00000000-0000-4000-9000-0000000321c4', 'accountant', 'Comptable global R0 (test)', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;

-- 1. La politique existe, en lecture seule.
SELECT is((SELECT cmd FROM pg_policies WHERE schemaname = 'public' AND tablename = 'vehicles'
            AND policyname = 'lecture_contrats_finance'), 'SELECT',
          'vehicles : politique lecture_contrats_finance en lecture seule');

-- 2-5. Charge de contrats : pas de module Flotte, lecture de l'engin de son
--      site, pas de l'engin d'un autre site, aucune ecriture.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c1');
SET LOCAL ROLE authenticated;
SELECT is(public.has_module_view('vehicles'), false, 'charge de contrats : module des engins toujours retire (D-275)');
SELECT is((SELECT count(*)::int FROM public.vehicles WHERE id = '00000000-0000-4000-9000-0000000321b1'), 1,
          'charge de contrats : lit l''engin de son site');
SELECT is((SELECT count(*)::int FROM public.vehicles WHERE id = '00000000-0000-4000-9000-0000000321b2'), 0,
          'charge de contrats : ne lit pas l''engin d''un autre site');
UPDATE public.vehicles SET capacity_tonnes = 41 WHERE id = '00000000-0000-4000-9000-0000000321b1';
RESET ROLE;
SELECT is((SELECT capacity_tonnes FROM public.vehicles WHERE id = '00000000-0000-4000-9000-0000000321b1'), 40::numeric,
          'charge de contrats : aucune ecriture sur l''engin (mise a jour sans effet)');

-- 6-7. Comptable : lecture de l'engin de son site, pas du module.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c2');
SET LOCAL ROLE authenticated;
SELECT is(public.has_module_view('vehicles'), false, 'comptable : module des engins retire (D-275)');
SELECT is((SELECT count(*)::int FROM public.vehicles WHERE id = '00000000-0000-4000-9000-0000000321b1'), 1,
          'comptable : lit l''engin de son site (couts, factures)');
RESET ROLE;

-- 8. Chauffeur (ni engins, ni contrats, ni factures, ni couts) : rien.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c3');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.vehicles WHERE id = '00000000-0000-4000-9000-0000000321b1'), 0,
          'chauffeur : aucune lecture des engins');
RESET ROLE;

-- 9-10. Releves du charge de contrats, sans droit individuel.
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.releves_compteur (id, vehicle_id, moment, valeur_km, releve_le, source, saisi_par) VALUES
  ('00000000-0000-4000-9000-0000000321d1', '00000000-0000-4000-9000-0000000321b1', 'autre', 1000,
   '2001-03-01 06:00+00', 'fiche', '00000000-0000-4000-9000-0000000321c1');
SELECT is((SELECT count(*)::int FROM public.droits_utilisateur WHERE utilisateur = '00000000-0000-4000-9000-0000000321c1'), 0,
          'charge de contrats : aucun droit individuel');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c1');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.releves_compteur WHERE id = '00000000-0000-4000-9000-0000000321d1'), 1,
          'charge de contrats : voit le releve de l''engin de son site');
RESET ROLE;

-- 11-17. Pieces de paiement (comptable) et immobilisations (charge de contrats).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut) VALUES
  ('00000000-0000-4000-9000-0000000321e1', 'TEST-R0-LOC', 'Location R0 (test)', 'location', 'Loueur', 'USD', '2001-01-01', 'actif');
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-9000-0000000321e2', '00000000-0000-4000-9000-0000000321e1', 'TEST-R0-F1', '2001-04-02', '2001-03-01', '2001-03-31', 'USD', 1000, 'conforme');
INSERT INTO public.suppliers (id, supplier_number, supplier_type, company_name) VALUES
  ('00000000-0000-4000-9000-0000000321e3', 'TEST-R0-FOUR', 'parts', 'Fournisseur R0 (test)');
INSERT INTO public.warehouses (id, name, code, warehouse_type, site_id) VALUES
  ('00000000-0000-4000-9000-0000000321e4', 'Magasin R0 A (test)', 'TEST-R0-MAG-A', 'main', '00000000-0000-4000-9000-0000000321a1'),
  ('00000000-0000-4000-9000-0000000321e5', 'Magasin R0 B (test)', 'TEST-R0-MAG-B', 'main', '00000000-0000-4000-9000-0000000321a2');
INSERT INTO public.purchase_orders (id, po_number, po_date, supplier_id, warehouse_id, status, tax_amount) VALUES
  ('00000000-0000-4000-9000-0000000321e6', 'TEST-R0-BC-A', '2001-04-01', '00000000-0000-4000-9000-0000000321e3', '00000000-0000-4000-9000-0000000321e4', 'received', 0),
  ('00000000-0000-4000-9000-0000000321e7', 'TEST-R0-BC-B', '2001-04-01', '00000000-0000-4000-9000-0000000321e3', '00000000-0000-4000-9000-0000000321e5', 'received', 0);
INSERT INTO public.immobilisations (id, vehicle_id, debut, cause, imputation, description) VALUES
  ('00000000-0000-4000-9000-0000000321e8', '00000000-0000-4000-9000-0000000321b1', '2001-03-02 08:00+00', 'panne', 'loueur', 'Panne R0 (test)');

-- Une facture du loueur n'a pas de site (D-225) : seul un profil global la lit.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c4');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.factures_fournisseur WHERE id = '00000000-0000-4000-9000-0000000321e2'), 1,
          'comptable global : lit la facture du loueur a payer (module factures)');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c2');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.factures_fournisseur WHERE id = '00000000-0000-4000-9000-0000000321e2'), 0,
          'comptable affecte a un site : ne lit pas la facture du loueur (perimetre_site restrictive, D-225)');
SELECT is((SELECT count(*)::int FROM public.purchase_orders WHERE id = '00000000-0000-4000-9000-0000000321e6'), 1,
          'comptable : lit le bon de commande a payer du depot de son site');
SELECT is((SELECT count(*)::int FROM public.purchase_orders WHERE id = '00000000-0000-4000-9000-0000000321e7'), 0,
          'comptable : ne lit pas le bon de commande d''un depot d''un autre site');
SELECT is((SELECT count(*)::int FROM public.immobilisations WHERE id = '00000000-0000-4000-9000-0000000321e8'), 0,
          'comptable : ne lit pas les immobilisations (ni maintenance, ni contrats)');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c1');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.immobilisations WHERE id = '00000000-0000-4000-9000-0000000321e8'), 1,
          'charge de contrats : lit l''immobilisation de l''engin de son site (controle du loueur)');
RESET ROLE;

SELECT pg_temp.se_connecter('00000000-0000-4000-9000-0000000321c3');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.factures_fournisseur WHERE id = '00000000-0000-4000-9000-0000000321e2'), 0,
          'chauffeur : aucune lecture des factures du loueur');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
