-- Test D-226 (migration 20261225100000) : garde de site des ecritures
-- financieres. Un compte du site A est refuse (42501, « Piece hors de votre
-- perimetre ») sur toute piece du site B, sans rattachement ou inexistante,
-- sans que l'existence ni un montant soient reveles ; ses ecritures sur le
-- site A et celles d'un compte global sont inchangees. Factures Neemba :
-- camions communs a tous les sites (PR #225), ecritures reservees aux
-- profils globaux, meme pour un engin marque site A.
-- Jeu isole (octobre 2001), tout est annule.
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

SELECT plan(45);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b231-0000000000a1', 'Mine T231 A', 'mine'),
  ('00000000-0000-4000-b231-0000000000a2', 'Mine T231 B', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b231-000000000001', 'global.t231@exemple.invalid'),
  ('00000000-0000-4000-b231-000000000002', 'site-a.t231@exemple.invalid'),
  ('00000000-0000-4000-b231-000000000004', 'dg-a.t231@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b231-000000000001', 'accountant', 'Global T231', 'active', NULL),
  ('00000000-0000-4000-b231-000000000002', 'accountant', 'Site A T231', 'active', '00000000-0000-4000-b231-0000000000a1'),
  ('00000000-0000-4000-b231-000000000004', 'director', 'DG site A T231', 'active', '00000000-0000-4000-b231-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-b231-000000000001', 'invoices', 'ecriture'),
  ('00000000-0000-4000-b231-000000000001', 'contracts', 'ecriture'),
  ('00000000-0000-4000-b231-000000000002', 'invoices', 'ecriture'),
  ('00000000-0000-4000-b231-000000000002', 'contracts', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b231-0000000000c1', 'TEST-T231', 'Transport T231', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 10),
  ('00000000-0000-4000-b231-0000000000c2', 'TEST-T231-L', 'Location T231', 'location', 'Neemba', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, site_depart_id, statut) VALUES
  ('00000000-0000-4000-b231-0000000000d1', '00000000-0000-4000-b231-0000000000c1', '2001-09-01', '2001-09-30', 'recu', 2, '00000000-0000-4000-b231-0000000000a1', 'cloturee'),
  ('00000000-0000-4000-b231-0000000000d2', '00000000-0000-4000-b231-0000000000c1', '2001-09-01', '2001-09-30', 'recu', 2, '00000000-0000-4000-b231-0000000000a2', 'cloturee'),
  ('00000000-0000-4000-b231-0000000000d3', '00000000-0000-4000-b231-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, '00000000-0000-4000-b231-0000000000a1', 'cloturee'),
  ('00000000-0000-4000-b231-0000000000d4', '00000000-0000-4000-b231-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, '00000000-0000-4000-b231-0000000000a2', 'cloturee'),
  ('00000000-0000-4000-b231-0000000000d5', '00000000-0000-4000-b231-0000000000c1', '2001-07-01', '2001-07-31', 'recu', 2, '00000000-0000-4000-b231-0000000000a2', 'cloturee');
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, delai_paiement_jours, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc, prepare_par) VALUES
  ('00000000-0000-4000-b231-0000000000f1', '00000000-0000-4000-b231-0000000000c1', '00000000-0000-4000-b231-0000000000d1', 'T231 fA', 'USD', 0, 10, 'emise', 'FT-T231-A', now(), '2001-10-01', '2001-10-11', 1000, 1000, NULL),
  ('00000000-0000-4000-b231-0000000000f2', '00000000-0000-4000-b231-0000000000c1', '00000000-0000-4000-b231-0000000000d2', 'T231 fB', 'USD', 0, 10, 'emise', 'FT-T231-B', now(), '2001-10-02', '2001-10-12', 2000, 2000, NULL),
  ('00000000-0000-4000-b231-0000000000f3', '00000000-0000-4000-b231-0000000000c1', NULL, 'T231 f0', 'USD', 0, 10, 'emise', 'FT-T231-0', now(), '2001-10-03', '2001-10-13', 500, 500, NULL),
  ('00000000-0000-4000-b231-0000000000f5', '00000000-0000-4000-b231-0000000000c1', '00000000-0000-4000-b231-0000000000d3', 'T231 fA2', 'USD', 0, 10, 'a_signer', NULL, NULL, NULL, NULL, 50, 50, '00000000-0000-4000-b231-000000000001'),
  ('00000000-0000-4000-b231-0000000000f6', '00000000-0000-4000-b231-0000000000c1', '00000000-0000-4000-b231-0000000000d4', 'T231 fB2', 'USD', 0, 10, 'a_signer', NULL, NULL, NULL, NULL, 60, 60, '00000000-0000-4000-b231-000000000001');
INSERT INTO public.facture_lignes (facture_id, libelle, quantite, unite, prix_unitaire, montant) VALUES
  ('00000000-0000-4000-b231-0000000000f5', 'Transport A2', 1, 'forfait', 50, 50),
  ('00000000-0000-4000-b231-0000000000f6', 'Transport B2', 1, 'forfait', 60, 60);

INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b231-0000000000b1', 'T231-VA', 'Test', 30, 'tipper', '00000000-0000-4000-b231-0000000000a1'),
  ('00000000-0000-4000-b231-0000000000b2', 'T231-VB', 'Test', 30, 'tipper', '00000000-0000-4000-b231-0000000000a2');
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut, ecart_total, montant_reclame) VALUES
  ('00000000-0000-4000-b231-000000000101', '00000000-0000-4000-b231-0000000000c2', 'NEE-T231-A', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 100, 'controlee', 0, 0),
  ('00000000-0000-4000-b231-000000000102', '00000000-0000-4000-b231-0000000000c2', 'NEE-T231-B', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 200, 'notifiee', 20, 20);
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture) VALUES
  ('00000000-0000-4000-b231-000000000101', '00000000-0000-4000-b231-0000000000b1', 'VA', 100),
  ('00000000-0000-4000-b231-000000000102', '00000000-0000-4000-b231-0000000000b2', 'VB', 200);
INSERT INTO public.paiements_fournisseur (id, numero, facture_fournisseur_id, beneficiaire, devise, objet, montant_propose, propose_par) VALUES
  ('00000000-0000-4000-b231-000000000201', 'PF-T231-B', '00000000-0000-4000-b231-000000000102', 'Neemba', 'USD', 'T231', 180, '00000000-0000-4000-b231-000000000001');

-- Voyage du site B dans la reconciliation d5 (ligne a decider).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b231-000000000301', 'T231-B1', '2001-07-03', '00000000-0000-4000-b231-0000000000b2',
   '00000000-0000-4000-b231-0000000000a2', '00000000-0000-4000-b231-0000000000a2', 'ACCEPTED');
INSERT INTO public.reconciliation_lignes (id, reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-b231-000000000311', '00000000-0000-4000-b231-0000000000d5', '00000000-0000-4000-b231-000000000301', 'T231-B1', '2001-07-03',
   '00000000-0000-4000-b231-0000000000b2', 40);
UPDATE public.reconciliations SET statut = 'ouverte' WHERE id = '00000000-0000-4000-b231-0000000000d5';

-- 1. Compte du site A : refus sur les pieces du site B, sans site ou inexistantes.
SELECT pg_temp.se_connecter('00000000-0000-4000-b231-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.avancer_facture('00000000-0000-4000-b231-0000000000f6', 'annuler', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'avancer_facture : facture du site B refusee');
SELECT throws_ok($$SELECT public.creer_avoir('00000000-0000-4000-b231-0000000000f2', 10, 'T231')$$, '42501', 'Piece hors de votre perimetre', 'creer_avoir : facture du site B refusee');
SELECT throws_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b231-0000000000f2', '2001-10-20', 10, 'virement')$$, '42501', 'Piece hors de votre perimetre', 'encaissement : facture du site B refuse');
SELECT throws_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b231-0000000000f3', '2001-10-20', 10, 'virement')$$, '42501', 'Piece hors de votre perimetre', 'encaissement : facture sans site refuse');
SELECT throws_ok($$SELECT public.relancer('00000000-0000-4000-b231-0000000000f2', 'courrier', NULL)$$, '42501', 'Piece hors de votre perimetre', 'relance : facture du site B refusee');
SELECT throws_ok($$SELECT public.generer_facture('00000000-0000-4000-b231-0000000000d5', 0, 'T231')$$, '42501', 'Piece hors de votre perimetre', 'generer_facture : reconciliation du site B refusee');
SELECT throws_ok($$SELECT public.controler_facture_fournisseur('00000000-0000-4000-b231-000000000102')$$, '42501', 'Piece hors de votre perimetre', 'controle Neemba : facture du site B refuse');
SELECT throws_ok($$SELECT public.notifier_ecart_fournisseur('00000000-0000-4000-b231-000000000102', '2001-10-20', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'notification Neemba : facture du site B refusee');
SELECT throws_ok($$SELECT public.enregistrer_regularisation('00000000-0000-4000-b231-000000000102', '2001-10-20', 5, 'avoir')$$, '42501', 'Piece hors de votre perimetre', 'regularisation Neemba : facture du site B refusee');
SELECT throws_ok($$SELECT public.proposer_paiement(10, 'T231', '00000000-0000-4000-b231-000000000102', NULL)$$, '42501', 'Piece hors de votre perimetre', 'proposition de paiement : facture Neemba du site B refusee');
SELECT throws_ok($$SELECT public.decider_paiement('00000000-0000-4000-b231-000000000201', true, 'T231')$$, '42501', 'Piece hors de votre perimetre', 'decision de paiement : site B refusee');
SELECT throws_ok($$SELECT public.controler_paiement('00000000-0000-4000-b231-000000000201', true, NULL)$$, '42501', 'Piece hors de votre perimetre', 'controle de paiement : site B refuse');
SELECT throws_ok($$SELECT public.enregistrer_execution_paiement('00000000-0000-4000-b231-000000000201', '2001-10-20', 'virement', 10, 'T231')$$, '42501', 'Piece hors de votre perimetre', 'execution de paiement : site B refusee');
SELECT throws_ok($$SELECT public.annuler_paiement('00000000-0000-4000-b231-000000000201', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'annulation de paiement : site B refusee');
SELECT throws_ok($$SELECT public.decider_clause(gen_random_uuid(), true, 'T231', '00000000-0000-4000-b231-0000000000f2', NULL)$$, '42501', 'Piece hors de votre perimetre', 'clause : facture du site B refusee');
SELECT throws_ok($$SELECT public.decider_clause(gen_random_uuid(), true, 'T231', NULL, 0)$$, '42501', 'Piece hors de votre perimetre', 'clause sans facture (piece sans site) : profil global seulement');
SELECT throws_ok($$SELECT public.avancer_facture(gen_random_uuid(), 'annuler', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'facture inexistante : meme refus, existence non revelee');
SELECT throws_ok($$SELECT public.actualiser_reconciliation('00000000-0000-4000-b231-0000000000d5')$$, '42501', 'Piece hors de votre perimetre', 'W1 : actualisation d''une reconciliation du site B refusee');
SELECT throws_ok($$SELECT public.cloturer_reconciliation('00000000-0000-4000-b231-0000000000d5')$$, '42501', 'Piece hors de votre perimetre', 'W1 : cloture d''une reconciliation du site B refusee');
SELECT throws_ok($$SELECT public.decider_ligne_reconciliation('00000000-0000-4000-b231-000000000311', 'exclue', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'W2 : decision sur une ligne du site B refusee');
SELECT throws_ok($$SELECT public.decider_ligne_reconciliation(gen_random_uuid(), 'exclue', 'T231')$$, '42501', 'Piece hors de votre perimetre', 'W2 : ligne inexistante, meme refus');
SELECT throws_ok($$SELECT public.cloturer_rotations_facture('00000000-0000-4000-b231-0000000000f2')$$, '42501', 'Piece hors de votre perimetre', 'rotations : facture du site B, ni numero ni etat reveles');
SELECT throws_ok($$SELECT public.cloturer_rotations_facture(gen_random_uuid())$$, '42501', 'Piece hors de votre perimetre', 'rotations : facture inexistante, meme refus (pas de P0002)');
SELECT throws_ok($$SELECT public.controler_facture_fournisseur('00000000-0000-4000-b231-000000000101')$$, '42501', 'Piece hors de votre perimetre', 'Neemba : facture d''un engin marque site A refusee aussi (profils globaux)');
SELECT throws_ok($$SELECT public.saisir_facture_fournisseur('00000000-0000-4000-b231-0000000000c2', 'NEE-T231-N', '2001-10-05', '2001-09-01', '2001-09-30', 10,
    '[{"vehicle_id": "00000000-0000-4000-b231-0000000000b1", "libelle": "VA", "montant_facture": 10}]'::jsonb)$$,
  '42501', 'Piece hors de votre perimetre', 'W3 : saisie Neemba reservee aux profils globaux, meme pour un engin marque site A');
SELECT throws_ok($$SELECT public.imputer_depense('facture_loueur', '00000000-0000-4000-b231-000000000102', gen_random_uuid())$$, '42501', 'Piece hors de votre perimetre',
  'N3 : imputation d''une facture Neemba reservee aux profils globaux');
SELECT throws_ok($$SELECT public.imputer_depense('facture_loueur', gen_random_uuid(), gen_random_uuid())$$, '42501', 'Piece hors de votre perimetre',
  'N3 : facture Neemba inexistante, meme refus (aucun oracle)');
SELECT throws_ok($$SELECT public.enregistrer_cout(p_date := '2001-10-20', p_description := 'T231', p_montant := 10, p_devise := 'USD',
    p_piece_source := 'facture_loueur', p_piece_id := '00000000-0000-4000-b231-000000000101')$$, '42501', 'Piece hors de votre perimetre',
  'N4 : cout rattache a une facture Neemba reserve aux profils globaux');
SELECT throws_ok($$SELECT public.enregistrer_cout(p_date := '2001-10-20', p_description := 'T231', p_montant := 10, p_devise := 'USD',
    p_piece_source := 'facture_loueur', p_piece_id := gen_random_uuid())$$, '42501', 'Piece hors de votre perimetre',
  'N4 : facture Neemba inexistante, meme refus (aucun oracle d''existence)');
-- Aucune ecriture ne s'est faite sur le site B.
RESET ROLE;
SELECT is((SELECT count(*)::integer FROM public.encaissements WHERE facture_id IN ('00000000-0000-4000-b231-0000000000f2', '00000000-0000-4000-b231-0000000000f3')), 0, 'aucun encaissement ecrit hors perimetre');
SELECT is((SELECT statut FROM public.factures WHERE id = '00000000-0000-4000-b231-0000000000f6'), 'a_signer', 'facture du site B inchangee');
SELECT is((SELECT statut FROM public.reconciliations WHERE id = '00000000-0000-4000-b231-0000000000d5'), 'ouverte', 'reconciliation du site B inchangee');

-- 2. Director du site A : signature hors site refusee, sur son site acceptee.
SELECT pg_temp.se_connecter('00000000-0000-4000-b231-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.avancer_facture('00000000-0000-4000-b231-0000000000f6', 'signer')$$, '42501', 'Piece hors de votre perimetre', 'signature : facture du site B refusee au director du site A');
SELECT is(public.avancer_facture('00000000-0000-4000-b231-0000000000f5', 'signer'), 'signee', 'signature : facture du site A');
RESET ROLE;

-- 3. Compte du site A sur son site : inchange.
SELECT pg_temp.se_connecter('00000000-0000-4000-b231-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(public.avancer_facture('00000000-0000-4000-b231-0000000000f5', 'emettre', NULL, '2001-10-25'), 'emise', 'emission : facture du site A');
SELECT lives_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b231-0000000000f1', '2001-10-20', 100, 'virement')$$, 'encaissement : facture du site A');
SELECT lives_ok($$SELECT public.creer_avoir('00000000-0000-4000-b231-0000000000f1', 10, 'T231 avoir A')$$, 'avoir : facture du site A');
SELECT lives_ok($$SELECT public.relancer('00000000-0000-4000-b231-0000000000f1', 'courrier', NULL)$$, 'relance : facture du site A');
RESET ROLE;

-- 4. Compte global : inchange, y compris les messages d'avant.
SELECT pg_temp.se_connecter('00000000-0000-4000-b231-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b231-0000000000f2', '2001-10-20', 10, 'virement')$$, 'global : encaissement sur le site B');
SELECT lives_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b231-0000000000f3', '2001-10-20', 10, 'virement')$$, 'global : encaissement sur une facture sans site');
SELECT throws_ok($$SELECT public.avancer_facture(gen_random_uuid(), 'annuler', 'T231')$$, 'P0002', 'Facture introuvable', 'global : facture inexistante, message d''avant');
SELECT throws_ok($$SELECT public.decider_ligne_reconciliation(gen_random_uuid(), 'exclue', 'T231')$$, 'P0002', 'Ligne introuvable', 'global : ligne inexistante, message d''avant');
RESET ROLE;

-- 5. Structure.
SELECT is((SELECT count(*)::integer FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'public'
            WHERE p.prosecdef AND p.prosrc LIKE '%exiger_perimetre_piece(%'
              AND p.proname IN ('avancer_facture', 'creer_avoir', 'enregistrer_encaissement', 'relancer', 'generer_facture',
                                'actualiser_reconciliation', 'cloturer_reconciliation', 'decider_ligne_reconciliation', 'cloturer_rotations_facture',
                                'saisir_facture_fournisseur', 'imputer_depense', 'enregistrer_cout',
                                'controler_facture_fournisseur', 'notifier_ecart_fournisseur', 'enregistrer_regularisation', 'proposer_paiement',
                                'decider_paiement', 'controler_paiement', 'enregistrer_execution_paiement', 'annuler_paiement', 'decider_clause')), 21,
  'garde de site dans les vingt et une fonctions d''ecriture financiere');
SELECT is(has_function_privilege('authenticated', 'public.exiger_perimetre_piece(boolean)', 'execute'), false, 'garde interne, non executable par les comptes');
SELECT is((SELECT count(*)::integer FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'public'
            WHERE p.proname IN ('reconciliation_id_site_permise', 'paiement_id_site_permis') AND p.prosecdef AND p.provolatile = 's'
              AND p.proconfig @> ARRAY['search_path=""']), 2, 'aides de garde SECURITY DEFINER STABLE, search_path vide');

SELECT * FROM finish();
ROLLBACK;
