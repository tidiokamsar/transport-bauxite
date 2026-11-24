-- Test D-225 (migration 20261225090000) : perimetre site des pieces
-- financieres en lecture. Lecteur global : tout ; lecteur du site A : ni
-- factures, ni avoirs, ni encaissements, ni relances, ni lignes Neemba, ni
-- creances du site B, ni des pieces sans rattachement (table, v_creances,
-- etat_creances, command_center, tracabilite_indicateur) ; lecteur sans
-- droit : rien ; ecritures (encaissement, avoir, signature par le director,
-- emission) inchangees pour un role habilite de son site ; documents de
-- facture et d'avoir bornes (migration 20261225091000) ; generer_document
-- et ouvrir_reconciliation refusent hors perimetre ; est_facture_client ;
-- contre-revue : document_permis (pieces jointes, stockage, PDF), oracle de
-- generer_document, site des bons a payer, documents financiers sans site.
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

SELECT plan(83);

-- Sites, comptes, droits.
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b230-0000000000a1', 'Mine T230 A', 'mine'),
  ('00000000-0000-4000-b230-0000000000a2', 'Mine T230 B', 'mine');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b230-000000000001', 'global.t230@exemple.invalid'),
  ('00000000-0000-4000-b230-000000000002', 'site-a.t230@exemple.invalid'),
  ('00000000-0000-4000-b230-000000000003', 'sans-droit.t230@exemple.invalid'),
  ('00000000-0000-4000-b230-000000000004', 'dg-a.t230@exemple.invalid'),
  ('00000000-0000-4000-b230-000000000005', 'global-ecriture.t230@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b230-000000000001', 'accountant', 'Global T230', 'active', NULL),
  ('00000000-0000-4000-b230-000000000002', 'accountant', 'Site A T230', 'active', '00000000-0000-4000-b230-0000000000a1'),
  ('00000000-0000-4000-b230-000000000003', 'accountant', 'Sans droit T230', 'active', '00000000-0000-4000-b230-0000000000a1'),
  ('00000000-0000-4000-b230-000000000004', 'director', 'DG site A T230', 'active', '00000000-0000-4000-b230-0000000000a1'),
  ('00000000-0000-4000-b230-000000000005', 'accountant', 'Global ecriture T230', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-b230-000000000001', 'invoices', 'lecture'),
  ('00000000-0000-4000-b230-000000000001', 'contracts', 'lecture'),
  ('00000000-0000-4000-b230-000000000002', 'invoices', 'ecriture'),
  ('00000000-0000-4000-b230-000000000002', 'contracts', 'lecture'),
  ('00000000-0000-4000-b230-000000000003', 'invoices', 'aucun'),
  ('00000000-0000-4000-b230-000000000003', 'contracts', 'aucun'),
  ('00000000-0000-4000-b230-000000000005', 'invoices', 'ecriture'),
  ('00000000-0000-4000-b230-000000000001', 'maintenance', 'lecture'),
  ('00000000-0000-4000-b230-000000000002', 'maintenance', 'ecriture'),
  ('00000000-0000-4000-b230-000000000002', 'vehicles', 'lecture'),
  ('00000000-0000-4000-b230-000000000001', 'vehicles', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

-- Factures CBG : fA (site A), fB (site B), f0 (sans reconciliation),
-- fX (reconciliation sans site), avoirs emis avA / avB, fA2 a signer (site A).
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b230-0000000000c1', 'TEST-T230', 'Transport T230', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 10),
  ('00000000-0000-4000-b230-0000000000c2', 'TEST-T230-L', 'Location T230', 'location', 'Neemba', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, site_depart_id, statut) VALUES
  ('00000000-0000-4000-b230-0000000000d1', '00000000-0000-4000-b230-0000000000c1', '2001-09-01', '2001-09-30', 'recu', 2, '00000000-0000-4000-b230-0000000000a1', 'cloturee'),
  ('00000000-0000-4000-b230-0000000000d2', '00000000-0000-4000-b230-0000000000c1', '2001-09-01', '2001-09-30', 'recu', 2, '00000000-0000-4000-b230-0000000000a2', 'cloturee'),
  ('00000000-0000-4000-b230-0000000000d3', '00000000-0000-4000-b230-0000000000c1', '2001-08-01', '2001-08-31', 'recu', 2, '00000000-0000-4000-b230-0000000000a1', 'cloturee'),
  ('00000000-0000-4000-b230-0000000000d4', '00000000-0000-4000-b230-0000000000c1', '2001-07-01', '2001-07-31', 'recu', 2, NULL, 'cloturee');
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, delai_paiement_jours, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc, prepare_par) VALUES
  ('00000000-0000-4000-b230-0000000000f1', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000d1', 'T230 fA', 'USD', 0, 10, 'emise', 'FT-T230-A', now(), '2001-10-01', '2001-10-11', 1000, 1000, NULL),
  ('00000000-0000-4000-b230-0000000000f2', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000d2', 'T230 fB', 'USD', 0, 10, 'emise', 'FT-T230-B', now(), '2001-10-02', '2001-10-12', 2000, 2000, NULL),
  ('00000000-0000-4000-b230-0000000000f3', '00000000-0000-4000-b230-0000000000c1', NULL, 'T230 f0', 'USD', 0, 10, 'emise', 'FT-T230-0', now(), '2001-10-03', '2001-10-13', 500, 500, NULL),
  ('00000000-0000-4000-b230-0000000000f4', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000d4', 'T230 fX', 'USD', 0, 10, 'emise', 'FT-T230-X', now(), '2001-10-04', '2001-10-14', 300, 300, NULL),
  ('00000000-0000-4000-b230-0000000000f5', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000d3', 'T230 fA2', 'USD', 0, 10, 'a_signer', NULL, NULL, NULL, NULL, 50, 50, '00000000-0000-4000-b230-000000000001');
INSERT INTO public.factures (id, type, contrat_id, facture_origine_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, montant_ht, montant_ttc, motif) VALUES
  ('00000000-0000-4000-b230-0000000000e1', 'avoir', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000f1', 'Avoir fA', 'USD', 0, 'emise', 'AV-T230-A', now(), '2001-10-05', -100, -100, 'T230'),
  ('00000000-0000-4000-b230-0000000000e2', 'avoir', '00000000-0000-4000-b230-0000000000c1', '00000000-0000-4000-b230-0000000000f2', 'Avoir fB', 'USD', 0, 'emise', 'AV-T230-B', now(), '2001-10-06', -200, -200, 'T230');
INSERT INTO public.facture_lignes (facture_id, libelle, quantite, unite, prix_unitaire, montant) VALUES
  ('00000000-0000-4000-b230-0000000000f1', 'Transport A', 1, 'forfait', 1000, 1000),
  ('00000000-0000-4000-b230-0000000000f2', 'Transport B', 1, 'forfait', 2000, 2000),
  ('00000000-0000-4000-b230-0000000000f5', 'Transport A2', 1, 'forfait', 50, 50);
INSERT INTO public.factures_journal (facture_id, action, motif) VALUES
  ('00000000-0000-4000-b230-0000000000f2', 'emettre', 'T230 journal B');
INSERT INTO public.encaissements (facture_id, date_encaissement, montant, mode) VALUES
  ('00000000-0000-4000-b230-0000000000f1', '2001-10-15', 100, 'virement'),
  ('00000000-0000-4000-b230-0000000000f2', '2001-10-15', 200, 'virement');
INSERT INTO public.relances (facture_id, niveau, canal) VALUES
  ('00000000-0000-4000-b230-0000000000f2', 1, 'courrier');

-- Neemba : engins marques A et B, un engin sans site ; factures nA (vA),
-- nB (vB), nM (vA et vB), nS (ligne sans engin).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b230-0000000000b1', 'T230-VA', 'Test', 30, 'tipper', '00000000-0000-4000-b230-0000000000a1'),
  ('00000000-0000-4000-b230-0000000000b2', 'T230-VB', 'Test', 30, 'tipper', '00000000-0000-4000-b230-0000000000a2'),
  ('00000000-0000-4000-b230-0000000000b3', 'T230-V0', 'Test', 30, 'tipper', NULL);
INSERT INTO public.factures_fournisseur (id, contrat_id, numero_fournisseur, date_facture, periode_debut, periode_fin, devise, montant_ht_facture, statut) VALUES
  ('00000000-0000-4000-b230-000000000101', '00000000-0000-4000-b230-0000000000c2', 'NEE-T230-A', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 100, 'controlee'),
  ('00000000-0000-4000-b230-000000000102', '00000000-0000-4000-b230-0000000000c2', 'NEE-T230-B', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 200, 'controlee'),
  ('00000000-0000-4000-b230-000000000103', '00000000-0000-4000-b230-0000000000c2', 'NEE-T230-M', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 300, 'saisie'),
  ('00000000-0000-4000-b230-000000000104', '00000000-0000-4000-b230-0000000000c2', 'NEE-T230-S', '2001-10-05', '2001-09-01', '2001-09-30', 'USD', 40, 'saisie');
INSERT INTO public.factures_fournisseur_lignes (facture_id, vehicle_id, libelle, montant_facture) VALUES
  ('00000000-0000-4000-b230-000000000101', '00000000-0000-4000-b230-0000000000b1', 'VA', 100),
  ('00000000-0000-4000-b230-000000000102', '00000000-0000-4000-b230-0000000000b2', 'VB', 200),
  ('00000000-0000-4000-b230-000000000103', '00000000-0000-4000-b230-0000000000b1', 'VA mixte', 150),
  ('00000000-0000-4000-b230-000000000103', '00000000-0000-4000-b230-0000000000b2', 'VB mixte', 150),
  ('00000000-0000-4000-b230-000000000104', NULL, 'Sans engin', 20),
  ('00000000-0000-4000-b230-000000000104', '00000000-0000-4000-b230-0000000000b3', 'Engin sans site', 20);
INSERT INTO public.regularisations_fournisseur (facture_id, date_regularisation, montant, mode) VALUES
  ('00000000-0000-4000-b230-000000000102', '2001-10-20', 10, 'avoir');
INSERT INTO public.paiements_fournisseur (numero, facture_fournisseur_id, beneficiaire, devise, objet, montant_propose) VALUES
  ('PF-T230-B', '00000000-0000-4000-b230-000000000102', 'Neemba', 'USD', 'T230', 190),
  ('PF-T230-A', '00000000-0000-4000-b230-000000000101', 'Neemba', 'USD', 'T230', 100),
  ('PF-T230-M', '00000000-0000-4000-b230-000000000103', 'Neemba', 'USD', 'T230', 50);

-- 1. Lecteur global : tout.
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.factures WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), 7, 'global : 7 factures et avoirs, rattaches ou non');
SELECT is((SELECT count(*)::integer FROM public.reconciliations WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), 4, 'global : 4 reconciliations, dont une sans site');
SELECT is((SELECT count(*)::integer FROM public.encaissements e JOIN public.factures f ON f.id = e.facture_id WHERE f.contrat_id = '00000000-0000-4000-b230-0000000000c1'), 2, 'global : 2 encaissements');
SELECT is((SELECT count(*)::integer FROM public.factures_fournisseur WHERE contrat_id = '00000000-0000-4000-b230-0000000000c2'), 4, 'global : 4 factures Neemba');
SELECT is((SELECT count(*)::integer FROM public.factures_fournisseur_lignes l JOIN public.factures_fournisseur f ON f.id = l.facture_id WHERE f.contrat_id = '00000000-0000-4000-b230-0000000000c2'), 6, 'global : 6 lignes Neemba, y compris sans engin');
SELECT is((SELECT count(*)::integer FROM public.paiements_fournisseur WHERE numero LIKE 'PF-T230-%'), 3, 'global : 3 paiements fournisseur');
SELECT is((SELECT count(*)::integer FROM public.v_creances WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), 4, 'global : v_creances, 4 factures emises');
SELECT is((SELECT count(*)::integer FROM public.etat_creances('2001-10-01', '2001-10-31') WHERE contrat_reference = 'TEST-T230'), 4, 'global : etat_creances, 4 factures');
SELECT is((SELECT valeur FROM public.command_center('2001-10-01', '2001-10-31') WHERE code = 'creances_solde_usd'), 3200.00::numeric,
  'global : command_center, creances USD 800 + 1600 + 500 + 300');
RESET ROLE;

-- 2. Lecteur du site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT array_agg(numero ORDER BY numero) FROM public.factures WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1' AND numero IS NOT NULL),
  ARRAY['AV-T230-A', 'FT-T230-A']::text[], 'site A : sa facture et son avoir emis seulement');
SELECT is((SELECT count(*)::integer FROM public.factures WHERE id = '00000000-0000-4000-b230-0000000000f5'), 1, 'site A : sa facture a signer');
SELECT is((SELECT count(*)::integer FROM public.factures WHERE id IN ('00000000-0000-4000-b230-0000000000f2', '00000000-0000-4000-b230-0000000000e2')), 0, 'site A : ni la facture ni l''avoir du site B');
SELECT is((SELECT count(*)::integer FROM public.factures WHERE id = '00000000-0000-4000-b230-0000000000f3'), 0, 'site A : facture sans reconciliation invisible');
SELECT is((SELECT count(*)::integer FROM public.factures WHERE id = '00000000-0000-4000-b230-0000000000f4'), 0, 'site A : facture d''une reconciliation sans site invisible');
SELECT is((SELECT count(*)::integer FROM public.reconciliations WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), 2, 'site A : ses 2 reconciliations');
SELECT is((SELECT count(*)::integer FROM public.facture_lignes WHERE facture_id = '00000000-0000-4000-b230-0000000000f2'), 0, 'site A : aucune ligne de la facture B');
SELECT is((SELECT count(*)::integer FROM public.facture_lignes WHERE facture_id = '00000000-0000-4000-b230-0000000000f1'), 1, 'site A : ligne de sa facture');
SELECT is((SELECT count(*)::integer FROM public.factures_journal WHERE facture_id = '00000000-0000-4000-b230-0000000000f2'), 0, 'site A : journal de la facture B invisible');
SELECT is((SELECT array_agg(montant) FROM public.encaissements WHERE facture_id IN ('00000000-0000-4000-b230-0000000000f1', '00000000-0000-4000-b230-0000000000f2')),
  ARRAY[100]::numeric[], 'site A : encaissement de sa facture seulement');
SELECT is((SELECT count(*)::integer FROM public.relances WHERE facture_id = '00000000-0000-4000-b230-0000000000f2'), 0, 'site A : relance de la facture B invisible');
-- Factures Neemba : camions communs a tous les sites (fait metier, PR #225),
-- aucun rattachement fiable : reservees aux profils globaux, meme quand un
-- engin porte le site A dans vehicles.site_id.
SELECT is((SELECT count(*)::integer FROM public.factures_fournisseur WHERE contrat_id = '00000000-0000-4000-b230-0000000000c2'), 0,
  'site A : aucune facture Neemba (profils globaux seulement), meme avec un engin marque site A');
SELECT is((SELECT count(*)::integer FROM public.factures_fournisseur_lignes l WHERE l.facture_id IN
    ('00000000-0000-4000-b230-000000000101', '00000000-0000-4000-b230-000000000102', '00000000-0000-4000-b230-000000000103', '00000000-0000-4000-b230-000000000104')),
  0, 'site A : aucune ligne Neemba, vehicles.site_id n''est pas un rattachement');
SELECT is((SELECT count(*)::integer FROM public.regularisations_fournisseur WHERE facture_id = '00000000-0000-4000-b230-000000000102'), 0, 'site A : regularisation Neemba invisible');
SELECT is((SELECT count(*)::integer FROM public.paiements_fournisseur WHERE numero LIKE 'PF-T230-%'), 0, 'site A : aucun paiement sur facture Neemba');
SELECT is((SELECT array_agg(numero) FROM public.v_creances WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), ARRAY['FT-T230-A']::text[], 'site A : v_creances, sa creance seulement');
SELECT is((SELECT array_agg(numero) FROM public.etat_creances('2001-10-01', '2001-10-31') WHERE contrat_reference = 'TEST-T230'), ARRAY['FT-T230-A']::text[],
  'site A : etat_creances sans site, sa creance seulement');
SELECT is((SELECT solde FROM public.etat_creances('2001-10-01', '2001-10-31') WHERE numero = 'FT-T230-A'), 800.00::numeric, 'site A : solde 1000 - 100 - 100');
SELECT is((SELECT count(*)::integer FROM public.etat_creances('2001-10-01', '2001-10-31', '00000000-0000-4000-b230-0000000000a2')), 0, 'site A : etat_creances du site B vide');
SELECT is((SELECT valeur FROM public.command_center('2001-10-01', '2001-10-31') WHERE code = 'creances_solde_usd'), 800.00::numeric, 'site A : command_center, creances du site A seulement');
SELECT is((SELECT valeur FROM public.command_center('2001-10-01', '2001-10-31') WHERE code = 'factures_en_retard'), 1::numeric, 'site A : une facture en retard (la sienne)');
SELECT is((SELECT array_agg(reference) FROM public.tracabilite_indicateur('creances_solde', '2001-10-01', '2001-10-31') WHERE reference LIKE 'FT-T230-%'),
  ARRAY['FT-T230-A']::text[], 'site A : tracabilite des creances, sa facture seulement');
RESET ROLE;

-- 3. Lecteur sans droit (site A, modules a aucun).
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.factures WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1'), 0, 'sans droit : aucune facture');
SELECT is((SELECT count(*)::integer FROM public.encaissements), 0, 'sans droit : aucun encaissement');
SELECT is((SELECT count(*)::integer FROM public.factures_fournisseur), 0, 'sans droit : aucune facture Neemba');
SELECT is((SELECT count(*)::integer FROM public.etat_creances('2001-10-01', '2001-10-31')), 0, 'sans droit : etat_creances vide');
SELECT is((SELECT valeur FROM public.command_center('2001-10-01', '2001-10-31') WHERE code = 'creances_solde'), NULL::numeric, 'sans droit : creances masquees, jamais 0');
RESET ROLE;

-- 4. Ecritures inchangees pour les roles habilites du site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.enregistrer_encaissement('00000000-0000-4000-b230-0000000000f1', '2001-10-20', 50, 'virement')$$, 'site A : encaissement sur sa facture');
SELECT is((SELECT sum(montant) FROM public.encaissements WHERE facture_id = '00000000-0000-4000-b230-0000000000f1'), 150::numeric, 'site A : encaissement lisible');
SELECT lives_ok($$SELECT public.creer_avoir('00000000-0000-4000-b230-0000000000f1', 20, 'T230 avoir saisi')$$, 'site A : avoir sur sa facture');
SELECT is((SELECT count(*)::integer FROM public.factures WHERE facture_origine_id = '00000000-0000-4000-b230-0000000000f1' AND statut = 'brouillon'), 1, 'site A : avoir en brouillon lisible');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000004');
SET LOCAL ROLE authenticated;
SELECT is(public.avancer_facture('00000000-0000-4000-b230-0000000000f5', 'signer'), 'signee', 'director du site A : signature de la facture du site A');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(public.avancer_facture('00000000-0000-4000-b230-0000000000f5', 'emettre', NULL, '2001-10-25'), 'emise', 'site A : emission de la facture signee');
SELECT is((SELECT count(*)::integer FROM public.etat_creances('2001-10-01', '2001-10-31') WHERE contrat_reference = 'TEST-T230'), 2, 'site A : la facture emise rejoint ses creances');
SELECT is((SELECT count(*)::integer FROM public.factures_journal WHERE facture_id = '00000000-0000-4000-b230-0000000000f5'), 2, 'site A : journal de signature et d''emission lisible');
RESET ROLE;

-- 5. Documents de facture et d'avoir (I1), ouverture de reconciliation (I2),
-- oracle est_facture_client (M1).
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000005');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE t230_doc AS
SELECT public.generer_document('FACT-CBG', NULL, 'facture', '00000000-0000-4000-b230-0000000000e2') AS j;
RESET ROLE;
SELECT is((SELECT site_id FROM public.documents WHERE reference_type = 'facture' AND reference_id = '00000000-0000-4000-b230-0000000000e2'),
  '00000000-0000-4000-b230-0000000000a2'::uuid, 'document de l''avoir B : site de la reconciliation de la facture d''origine');
-- Document d'avoir sans site (comme avant la correction) : la restrictive le borne quand meme.
CREATE TEMP TABLE t230_doc_ancien AS
SELECT public.document_emettre(d.modele_code, d.modele_version, d.donnees || jsonb_build_object('t230', 'ancien'), NULL::uuid, NULL::uuid,
         'facture', '00000000-0000-4000-b230-0000000000e1'::uuid, NULL::date, NULL::date, 'T230 document ancien sans site') AS j
  FROM public.documents d WHERE d.reference_id = '00000000-0000-4000-b230-0000000000e2';
SELECT is((SELECT site_id FROM public.documents WHERE reference_id = '00000000-0000-4000-b230-0000000000e1' AND reference_type = 'facture'), NULL::uuid,
  'jeu : document de l''avoir A sans site (situation d''avant la correction)');
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.documents WHERE reference_type = 'facture' AND reference_id = '00000000-0000-4000-b230-0000000000e2'), 0,
  'site A : document de l''avoir du site B invisible');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE reference_type = 'facture' AND reference_id = '00000000-0000-4000-b230-0000000000e1'), 0,
  'site A : document financier sans site (meme de son avoir) reserve aux profils globaux');
SELECT throws_ok($$SELECT public.generer_document('FACT-CBG', NULL, 'facture', '00000000-0000-4000-b230-0000000000f2')$$, '42501', 'Source hors de votre perimetre de site',
  'site A : generer_document refuse la facture du site B');
SELECT throws_ok($$SELECT public.generer_document('FACT-CBG', NULL, 'facture', '00000000-0000-4000-b230-0000000000f3')$$, '42501', 'Source hors de votre perimetre de site',
  'site A : generer_document refuse une facture sans site (meme message, existence non revelee)');
SELECT throws_ok($$SELECT public.ouvrir_reconciliation('00000000-0000-4000-b230-0000000000c1', '2001-05-01', '2001-05-31', 'recu', 2)$$, '42501', NULL,
  'site A : ouverture sans site refusee');
SELECT throws_ok($$SELECT public.ouvrir_reconciliation('00000000-0000-4000-b230-0000000000c1', '2001-05-01', '2001-05-31', 'recu', 2, '00000000-0000-4000-b230-0000000000a2')$$,
  '42501', 'Site hors de votre perimetre', 'site A : ouverture sur le site B refusee');
SELECT lives_ok($$SELECT public.ouvrir_reconciliation('00000000-0000-4000-b230-0000000000c1', '2001-05-01', '2001-05-31', 'recu', 2, '00000000-0000-4000-b230-0000000000a1')$$,
  'site A : ouverture sur son site acceptee');
SELECT is((SELECT count(*)::integer FROM public.reconciliations WHERE contrat_id = '00000000-0000-4000-b230-0000000000c1' AND periode_debut = '2001-05-01'), 1,
  'site A : la reconciliation ouverte reste lisible');
SELECT is(public.est_facture_client('00000000-0000-4000-b230-0000000000f2'), NULL::boolean, 'site A : est_facture_client muet sur la facture B');
SELECT is(public.est_facture_client('00000000-0000-4000-b230-0000000000f1'), true, 'site A : est_facture_client sur sa facture');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000005');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.ouvrir_reconciliation('00000000-0000-4000-b230-0000000000c1', '2001-04-01', '2001-04-30', 'recu', 2)$$,
  'global : ouverture sans site toujours permise');
RESET ROLE;

-- 6. Contre-revue : chemins de document_permis (B1), oracle de
-- generer_document (I-a), documents financiers sans site (I-b).
-- Jeu : document de l'avoir B sans site, piece jointe sur ce document,
-- etat Neemba « tous sites ».
CREATE TEMP TABLE t230_doc_b_null AS
SELECT ((public.document_emettre(d.modele_code, d.modele_version, d.donnees || jsonb_build_object('t230', 'ancien-b'), NULL::uuid, NULL::uuid,
         'facture', '00000000-0000-4000-b230-0000000000e2'::uuid, NULL::date, NULL::date, 'T230 document B sans site')) ->> 'id')::uuid AS id
  FROM public.documents d WHERE d.reference_id = '00000000-0000-4000-b230-0000000000e2' AND d.site_id IS NOT NULL;
INSERT INTO public.pieces_jointes (objet_type, objet_id, module, chemin, nom, type_mime, taille, depose_par)
SELECT 'document', id, 'invoices', 'document/' || id || '/t230.pdf', 't230.pdf', 'application/pdf', 10, '00000000-0000-4000-b230-000000000005'
  FROM t230_doc_b_null;
CREATE TEMP TABLE t230_etat AS
SELECT ((public.document_emettre(m.code, m.version, jsonb_build_object('t230', 'etat-neemba'), NULL::uuid, NULL::uuid,
         NULL::text, NULL::uuid, '2001-09-01'::date, '2001-09-30'::date, 'T230 etat tous sites')) ->> 'id')::uuid AS id
  FROM public.documents_modeles m WHERE m.code = 'ETAT-NEEMBA' AND m.actif ORDER BY m.version DESC LIMIT 1;
CREATE TEMP TABLE t230_pay AS SELECT id, numero FROM public.paiements_fournisseur WHERE numero LIKE 'PF-T230-%';
CREATE TEMP TABLE t230_sections AS
SELECT sections FROM public.documents_modeles WHERE code = 'ORDRE-PAIE' AND actif ORDER BY version DESC LIMIT 1;
GRANT SELECT ON t230_doc_b_null, t230_etat, t230_pay TO authenticated;

SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(public.document_permis((SELECT id FROM t230_doc_b_null)), false, 'B1 site A : document_permis faux pour le document sans site de l''avoir B');
CREATE TEMP TABLE t230_doc_a AS
SELECT ((public.generer_document('FACT-CBG', NULL, 'facture', '00000000-0000-4000-b230-0000000000f1')) ->> 'id')::uuid AS id;
SELECT is(public.document_permis((SELECT id FROM t230_doc_a)), true, 'B1 site A : document_permis vrai pour le document de sa facture (site A)');
SELECT is((SELECT count(*)::integer FROM public.pieces_jointes WHERE objet_id = (SELECT id FROM t230_doc_b_null)), 0, 'B1 site A : piece jointe du document B invisible');
SELECT is(public.piece_stockage_lecture_permis((SELECT 'document/' || id || '/t230.pdf' FROM t230_doc_b_null)), false, 'B1 site A : stockage de la piece refuse');
SELECT throws_ok(format('SELECT public.document_pdf_contenu(%L)', (SELECT id FROM t230_doc_b_null)), 'P0002', 'Document introuvable', 'B1 site A : contenu PDF refuse');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id = (SELECT id FROM t230_doc_b_null)), 0, 'site A : document B sans site invisible en lecture');
SELECT throws_ok($$SELECT public.generer_document('FACT-CBG', NULL, 'facture', '00000000-0000-4000-b230-0000000000e2')$$, '42501', 'Source hors de votre perimetre de site',
  'I-a site A : document deja emis d''une piece B, refus 42501 sans numero de document');
SELECT throws_ok($$SELECT public.generer_document('FACT-CBG', NULL, 'facture', gen_random_uuid())$$, '42501', 'Source hors de votre perimetre de site',
  'I-a site A : facture inexistante, meme refus');
SELECT throws_ok($$SELECT public.generer_document('ORDRE-PAIE', NULL, 'paiement_fournisseur', (SELECT id FROM t230_pay WHERE numero = 'PF-T230-B'))$$,
  '42501', NULL, 'I-a site A : bon a payer du site B, refus 42501');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id = (SELECT id FROM t230_etat)), 0, 'I-b site A : etat Neemba tous sites invisible');
SELECT is(public.document_permis((SELECT id FROM t230_etat)), false, 'I-b site A : document_permis faux pour l''etat Neemba tous sites');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id IN ((SELECT id FROM t230_etat), (SELECT id FROM t230_doc_b_null))), 2,
  'global : etat Neemba tous sites et document sans site visibles');
SELECT is(public.document_permis((SELECT id FROM t230_doc_b_null)), true, 'global : document_permis vrai');
RESET ROLE;
SELECT is((SELECT o_site FROM public.ordre_paiement_donnees((SELECT id FROM t230_pay WHERE numero = 'PF-T230-B'), (SELECT sections FROM t230_sections))),
  NULL::uuid, 'I-b : bon a payer d''une facture Neemba sans site (camions communs a tous les sites : profils globaux)');
SELECT is((SELECT o_site FROM public.ordre_paiement_donnees((SELECT id FROM t230_pay WHERE numero = 'PF-T230-M'), (SELECT sections FROM t230_sections))),
  NULL::uuid, 'I-b : facture Neemba d''engins de deux sites, bon a payer sans site');

-- 7. Deuxieme contre-revue : etat Neemba (N1) et couts par engin (N2).
UPDATE public.vehicles SET propriete = 'loue', contrat_id = '00000000-0000-4000-b230-0000000000c2'
 WHERE id = '00000000-0000-4000-b230-0000000000b1';
CREATE TEMP TABLE t230_etat_a AS
SELECT ((public.document_emettre(m.code, m.version, jsonb_build_object('t230', 'etat-neemba-a'), '00000000-0000-4000-b230-0000000000a1'::uuid, NULL::uuid,
         NULL::text, NULL::uuid, '2001-08-01'::date, '2001-08-31'::date, 'T230 etat site A')) ->> 'id')::uuid AS id
  FROM public.documents_modeles m WHERE m.code = 'ETAT-NEEMBA' AND m.actif ORDER BY m.version DESC LIMIT 1;
GRANT SELECT ON t230_etat_a TO authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.generer_document_periode('ETAT-NEEMBA', '00000000-0000-4000-b230-0000000000a1', '2001-09-01', '2001-09-30')$$, '42501',
  'Etat Neemba reserve aux comptes sans site (factures Neemba communes a tous les sites)', 'N1 site A : etat Neemba de son site refuse (factures communes)');
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id = (SELECT id FROM t230_etat_a)), 0, 'N1 site A : etat Neemba deja genere au site A invisible');
SELECT is(public.document_permis((SELECT id FROM t230_etat_a)), false, 'N1 site A : document_permis faux pour l''etat Neemba du site A');
CREATE TEMP TABLE t230_couts_a AS SELECT * FROM public.couts_engin('2001-09-01', '2001-09-30') WHERE vehicle_id = '00000000-0000-4000-b230-0000000000b1';
SELECT ok((SELECT count(*) > 0 FROM t230_couts_a WHERE raison LIKE '%reservees aux comptes sans site%'), 'N2 site A : motif « reservees aux comptes sans site »');
SELECT is((SELECT count(*)::integer FROM t230_couts_a WHERE raison LIKE '%reservees aux comptes sans site%' AND (montant IS NOT NULL OR statut <> 'non_calculable')), 0,
  'N2 site A : jamais 0 ni sans_objet, toujours non calculable');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b230-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::integer FROM public.documents WHERE id = (SELECT id FROM t230_etat_a)), 1, 'N1 global : etat Neemba du site A visible');
SELECT is((SELECT count(*)::integer FROM public.couts_engin('2001-09-01', '2001-09-30') WHERE vehicle_id = '00000000-0000-4000-b230-0000000000b1'
             AND raison LIKE '%reservees aux comptes sans site%'), 0, 'N2 global : couts calcules sans ce motif');
RESET ROLE;

-- 8. Structure : politiques restrictives sur les dix tables.
SELECT is((SELECT count(*)::integer FROM pg_policies WHERE schemaname = 'public' AND policyname = 'perimetre_site' AND permissive = 'RESTRICTIVE' AND cmd = 'SELECT'
            AND tablename IN ('reconciliations', 'factures', 'facture_lignes', 'factures_journal', 'encaissements', 'relances',
                              'factures_fournisseur', 'factures_fournisseur_lignes', 'regularisations_fournisseur', 'paiements_fournisseur')), 10,
  'politique restrictive perimetre_site sur les dix tables financieres');
SELECT is((SELECT count(*)::integer FROM pg_policies WHERE schemaname = 'public' AND tablename = 'documents' AND policyname = 'perimetre_site_finance'
            AND permissive = 'RESTRICTIVE' AND cmd = 'SELECT'), 1, 'politique restrictive perimetre_site_finance sur documents');
SELECT is((SELECT count(*)::integer FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'public'
            WHERE p.proname IN ('reconciliation_site_permise', 'facture_site_permise', 'facture_fournisseur_site_permise', 'paiement_fournisseur_site_permis')
              AND p.prosecdef AND p.provolatile = 's' AND p.proconfig @> ARRAY['search_path=""']), 4,
  'quatre fonctions d''aide SECURITY DEFINER, STABLE, search_path vide');
SELECT is((SELECT count(*)::integer FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace AND n.nspname = 'public'
            WHERE p.proname IN ('reconciliation_site_permise', 'facture_site_permise', 'facture_fournisseur_site_permise', 'paiement_fournisseur_site_permis')
              AND has_function_privilege('anon', p.oid, 'execute')), 0, 'fonctions d''aide non executables par anon');

SELECT * FROM finish();
ROLLBACK;
