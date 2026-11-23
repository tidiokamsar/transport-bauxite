-- Test T3-03 (KD-06) : la cloture (CLOSED) d'un voyage accepte exige la
-- facture emise qui porte sa ligne ; rejet motive ; cloture groupee humaine,
-- un evenement par voyage, sans doublon ; proposition dans Mes validations.
-- Jeu isole (annee 2001). Tout est annule.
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

SELECT plan(18);

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b111-000000000001', 'contrats.t111@exemple.invalid'),
  ('00000000-0000-4000-b111-000000000002', 'exploitation.t111@exemple.invalid'),
  ('00000000-0000-4000-b111-000000000003', 'contrats.site1.t111@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b111-000000000001', 'contract_manager', 'Contrats T111', 'active'),
  ('00000000-0000-4000-b111-000000000002', 'operations_manager', 'Exploitation T111', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b111-0000000000a1', 'Mine T111', 'mine'),
  ('00000000-0000-4000-b111-0000000000a2', 'Stock T111', 'depot'),
  ('00000000-0000-4000-b111-0000000000a3', 'Mine T111 S2', 'mine'),
  ('00000000-0000-4000-b111-0000000000a4', 'Stock T111 S2', 'depot');
-- Contract manager affecte au seul site 1 (mine a1).
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b111-000000000003', 'contract_manager', 'Contrats site 1 T111', 'active', '00000000-0000-4000-b111-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type)
SELECT ('00000000-0000-4000-b111-0000000000b' || i)::uuid, 'TEST-T111-' || i, 'Test', 60, 'tipper' FROM generate_series(1, 6) i;
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat)
SELECT ('00000000-0000-4000-b111-00000000010' || i)::uuid, 'T111-' || i, '2001-05-03', ('00000000-0000-4000-b111-0000000000b' || i)::uuid,
       '00000000-0000-4000-b111-0000000000a1', '00000000-0000-4000-b111-0000000000a2', e
  FROM (VALUES (1, 'ACCEPTED'), (2, 'ACCEPTED'), (3, 'REJECTED'), (4, 'ACCEPTED')) AS x(i, e);
-- Perimetre : voyage 5 au site 1, voyage 6 au site 2, sur une seconde facture.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b111-000000000105', 'T111-5', '2001-05-04', '00000000-0000-4000-b111-0000000000b5',
   '00000000-0000-4000-b111-0000000000a1', '00000000-0000-4000-b111-0000000000a2', 'ACCEPTED'),
  ('00000000-0000-4000-b111-000000000106', 'T111-6', '2001-05-04', '00000000-0000-4000-b111-0000000000b6',
   '00000000-0000-4000-b111-0000000000a3', '00000000-0000-4000-b111-0000000000a4', 'ACCEPTED');
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b111-0000000000c1', 'TEST-T111', 'Transport T111', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut) VALUES
  ('00000000-0000-4000-b111-0000000000d1', '00000000-0000-4000-b111-0000000000c1', '2001-05-01', '2001-05-31', 'recu', 2, 'cloturee');
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base)
SELECT '00000000-0000-4000-b111-0000000000d1', ('00000000-0000-4000-b111-00000000010' || i)::uuid, 'T111-' || i, '2001-05-03',
       ('00000000-0000-4000-b111-0000000000b' || i)::uuid, 40
  FROM (VALUES (1), (2), (4)) AS x(i);
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, statut, numero) VALUES
  ('00000000-0000-4000-b111-0000000000f1', '00000000-0000-4000-b111-0000000000c1', '00000000-0000-4000-b111-0000000000d1',
   'Transport mai 2001', 'USD', 0, 'brouillon', NULL);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut) VALUES
  ('00000000-0000-4000-b111-0000000000d2', '00000000-0000-4000-b111-0000000000c1', '2001-05-04', '2001-05-04', 'recu', 2, 'cloturee');
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base)
SELECT '00000000-0000-4000-b111-0000000000d2', ('00000000-0000-4000-b111-00000000010' || i)::uuid, 'T111-' || i, '2001-05-04',
       ('00000000-0000-4000-b111-0000000000b' || i)::uuid, 40
  FROM (VALUES (5), (6)) AS x(i);
INSERT INTO public.factures (id, contrat_id, reconciliation_id, objet, devise, taux_taxe_pct, statut, numero, emise_le, date_emission) VALUES
  ('00000000-0000-4000-b111-0000000000f2', '00000000-0000-4000-b111-0000000000c1', '00000000-0000-4000-b111-0000000000d2',
   'Transport 4 mai 2001', 'USD', 0, 'emise', 'FT-T111-0002', now(), '2001-06-01');

SET LOCAL ROLE authenticated;
SELECT pg_temp.se_connecter('00000000-0000-4000-b111-000000000002');
SELECT throws_like($$ SELECT public.avancer_voyage('00000000-0000-4000-b111-000000000101', 'CLOSED', now(), NULL, '{}'::jsonb) $$,
  'Cloture refusee : facture non emise%', 'voyage accepte, facture en brouillon : cloture refusee (facture non emise)');
SELECT throws_ok($$ SELECT public.avancer_voyage('00000000-0000-4000-b111-000000000103', 'CLOSED', now(), NULL, '{}'::jsonb) $$,
  '22023', 'Cloture d''un voyage rejete : motif obligatoire', 'voyage rejete sans motif : refus');
SELECT lives_ok($$ SELECT public.avancer_voyage('00000000-0000-4000-b111-000000000103', 'CLOSED', now(), 'Rejet confirme par CBG', '{}'::jsonb) $$,
  'voyage rejete clos avec motif');
SELECT throws_ok($$ SELECT public.cloturer_rotations_facture('00000000-0000-4000-b111-0000000000f1') $$,
  '42501', NULL, 'cloture groupee : droit d''ecriture sur la facturation requis');
SELECT pg_temp.se_connecter('00000000-0000-4000-b111-000000000001');
SELECT throws_ok($$ SELECT public.cloturer_rotations_facture('00000000-0000-4000-b111-0000000000f1') $$,
  '22023', NULL, 'cloture groupee refusee tant que la facture n''est pas emise');
SELECT is((SELECT count(*)::int FROM public.mes_validations() WHERE objet = 'Rotations à clôturer (facture émise)' AND objet_id = '00000000-0000-4000-b111-0000000000f1'), 0,
  'aucune proposition de cloture avant l''emission');

RESET ROLE;
UPDATE public.factures SET statut = 'emise', numero = 'FT-T111-0001', emise_le = now(), date_emission = '2001-06-01'
 WHERE id = '00000000-0000-4000-b111-0000000000f1';
SET LOCAL ROLE authenticated;

SELECT is((SELECT detail FROM public.mes_validations() WHERE objet = 'Rotations à clôturer (facture émise)' AND reference = 'FT-T111-0001'),
  '3 voyage(s) accepté(s) à clôturer', 'facture emise : cloture proposee au contract manager');
SELECT pg_temp.se_connecter('00000000-0000-4000-b111-000000000002');
SELECT lives_ok($$ SELECT public.avancer_voyage('00000000-0000-4000-b111-000000000104', 'CLOSED', now(), NULL, '{}'::jsonb) $$,
  'facture emise : cloture unitaire acceptee');
SELECT is((SELECT donnees ->> 'facture' FROM public.trip_events
            WHERE trip_id = '00000000-0000-4000-b111-000000000104' AND etat_apres = 'CLOSED'),
  '00000000-0000-4000-b111-0000000000f1', 'evenement de cloture : facture tracee');
SELECT pg_temp.se_connecter('00000000-0000-4000-b111-000000000001');
SELECT is(public.cloturer_rotations_facture('00000000-0000-4000-b111-0000000000f1', NULL), 2,
  'cloture groupee : les deux voyages encore acceptes');
SELECT is((SELECT count(*)::int FROM public.trips WHERE id IN ('00000000-0000-4000-b111-000000000101', '00000000-0000-4000-b111-000000000102')
            AND etat = 'CLOSED'), 2, 'voyages clos');
SELECT is((SELECT count(*)::int FROM public.trip_events
            WHERE trip_id IN ('00000000-0000-4000-b111-000000000101', '00000000-0000-4000-b111-000000000102')
              AND etat_avant = 'ACCEPTED' AND etat_apres = 'CLOSED' AND auteur = '00000000-0000-4000-b111-000000000001'
              AND donnees ->> 'facture' = '00000000-0000-4000-b111-0000000000f1' AND (donnees ->> 'cloture_groupee')::boolean), 2,
  'un evenement journalise par voyage, facture et auteur traces');
SELECT is(public.cloturer_rotations_facture('00000000-0000-4000-b111-0000000000f1', NULL), 0, 'second passage : aucun doublon');
SELECT is((SELECT count(*)::int FROM public.mes_validations() WHERE objet = 'Rotations à clôturer (facture émise)' AND reference = 'FT-T111-0001'), 0,
  'plus de proposition apres cloture');
SELECT is((SELECT statut_administratif FROM public.v_rotations_statut WHERE trip_id = '00000000-0000-4000-b111-000000000101'),
  'cloturee', 'statut administratif : cloturee');
-- Perimetre de site : le contract manager du site 1 ne clot que le voyage du site 1.
SELECT pg_temp.se_connecter('00000000-0000-4000-b111-000000000003');
SELECT is(public.cloturer_rotations_facture('00000000-0000-4000-b111-0000000000f2', NULL), 1,
  'perimetre : un seul voyage clos par le contract manager du site 1');
RESET ROLE;
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-b111-000000000105'), 'CLOSED', 'voyage du site 1 clos');
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-b111-000000000106'), 'ACCEPTED', 'voyage du site 2 reste accepte');

SELECT * FROM finish();
ROLLBACK;
