-- Test D-224 (migration 20261224100000) : etat_creances compte les avoirs
-- EMIS avec leur signe (negatif, comme creer_avoir et v_creances) ; un avoir
-- en brouillon n'a aucun effet ; deux devises restent separees ; le solde
-- concorde avec v_creances.reste. Jeu isole (annee 2001), tout est annule.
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

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b216-000000000001', 'finance.t216@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b216-000000000001', 'accountant', 'Finance T216', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = NULL;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-b216-000000000001', 'invoices', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;

INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b216-0000000000c1', 'TEST-T216', 'Transport T216', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
-- F1 USD 1000 echue : avoir emis -200, avoir brouillon -100, encaissement 800 -> soldee.
-- F2 USD 1000 echue : avoir emis -200, encaissement 300 -> reste 500, en retard.
-- F3 GNF 5 000 000 sans echeance : avoir brouillon -1 000 000 ignore -> reste 5 000 000, en cours.
INSERT INTO public.factures (id, contrat_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, date_echeance, montant_ht, montant_ttc) VALUES
  ('00000000-0000-4000-b216-0000000000f1', '00000000-0000-4000-b216-0000000000c1', 'T216 F1', 'USD', 0, 'emise', 'FT-T216-0001', now(), '2001-09-01', '2001-09-30', 1000, 1000),
  ('00000000-0000-4000-b216-0000000000f2', '00000000-0000-4000-b216-0000000000c1', 'T216 F2', 'USD', 0, 'emise', 'FT-T216-0002', now(), '2001-09-02', '2001-09-30', 1000, 1000),
  ('00000000-0000-4000-b216-0000000000f3', '00000000-0000-4000-b216-0000000000c1', 'T216 F3', 'GNF', 0, 'emise', 'FT-T216-0003', now(), '2001-09-03', NULL, 5000000, 5000000);
INSERT INTO public.factures (id, type, contrat_id, facture_origine_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission, montant_ht, montant_ttc, motif) VALUES
  ('00000000-0000-4000-b216-0000000000a1', 'avoir', '00000000-0000-4000-b216-0000000000c1', '00000000-0000-4000-b216-0000000000f1', 'Avoir F1', 'USD', 0, 'emise', 'AV-T216-0001', now(), '2001-09-10', -200, -200, 'T216'),
  ('00000000-0000-4000-b216-0000000000a2', 'avoir', '00000000-0000-4000-b216-0000000000c1', '00000000-0000-4000-b216-0000000000f1', 'Avoir F1 brouillon', 'USD', 0, 'brouillon', NULL, NULL, NULL, -100, -100, 'T216'),
  ('00000000-0000-4000-b216-0000000000a3', 'avoir', '00000000-0000-4000-b216-0000000000c1', '00000000-0000-4000-b216-0000000000f2', 'Avoir F2', 'USD', 0, 'emise', 'AV-T216-0002', now(), '2001-09-11', -200, -200, 'T216'),
  ('00000000-0000-4000-b216-0000000000a4', 'avoir', '00000000-0000-4000-b216-0000000000c1', '00000000-0000-4000-b216-0000000000f3', 'Avoir F3 brouillon', 'GNF', 0, 'brouillon', NULL, NULL, NULL, -1000000, -1000000, 'T216');
INSERT INTO public.encaissements (facture_id, date_encaissement, montant, mode) VALUES
  ('00000000-0000-4000-b216-0000000000f1', '2001-09-20', 800, 'virement'),
  ('00000000-0000-4000-b216-0000000000f2', '2001-09-20', 300, 'virement');

SELECT pg_temp.se_connecter('00000000-0000-4000-b216-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c AS SELECT * FROM public.etat_creances('2001-09-01', '2001-09-30');

SELECT is((SELECT count(*)::integer FROM c), 3, 'les factures seules, jamais les avoirs');
SELECT is((SELECT avoirs FROM c WHERE numero = 'FT-T216-0001'), -200::numeric, 'avoir emis negatif ; brouillon ignore');
SELECT is((SELECT solde FROM c WHERE numero = 'FT-T216-0001'), 0::numeric, 'F1 : 1000 - 200 - 800 = 0');
SELECT is((SELECT statut_recouvrement FROM c WHERE numero = 'FT-T216-0001'), 'soldee', 'F1 soldee, jamais en retard');
SELECT is((SELECT solde FROM c WHERE numero = 'FT-T216-0002'), 500::numeric, 'F2 : 1000 - 200 - 300 = 500');
SELECT is((SELECT statut_recouvrement FROM c WHERE numero = 'FT-T216-0002'), 'en_retard', 'F2 echue en retard');
SELECT is((SELECT concat_ws('|', avoirs, solde, statut_recouvrement) FROM c WHERE numero = 'FT-T216-0003'), '0|5000000.00|en_cours',
  'F3 GNF : avoir brouillon sans effet');
SELECT is((SELECT count(DISTINCT devise)::integer FROM c WHERE solde > 0), 2, 'deux devises distinctes');
SELECT is((SELECT sum(solde) FROM c WHERE devise = 'USD'), 500::numeric, 'solde USD sans melange de devise');
SELECT is((SELECT count(*)::integer FROM c x JOIN public.v_creances v ON v.id = x.facture_id WHERE x.solde IS DISTINCT FROM round(v.reste, 2)), 0,
  'solde identique a v_creances.reste pour chaque facture');

-- Consommateurs : command_center lit le solde corrige.
SELECT is((SELECT valeur FROM public.command_center('2001-09-01', '2001-09-30') x WHERE x.code = 'factures_en_retard'), 1::numeric,
  'command_center : une seule facture en retard (F1 soldee par l''avoir)');
SELECT is((SELECT valeur FROM public.command_center('2001-09-01', '2001-09-30') x WHERE x.code = 'creances_solde_usd'), 500.00::numeric,
  'command_center : creance USD corrigee');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
