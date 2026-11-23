-- Tests T1-08 (D-192) : chaque voyage est facture au tarif de la version du
-- contrat en vigueur a sa date. Jeu isole sur l'annee 2001. Tout est annule.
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

SELECT plan(9);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b694-000000000001', 'contrats.t094@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b694-000000000001', 'contract_manager', 'Contrats T094', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b694-0000000000a1', 'Mine T094', 'mine'),
  ('00000000-0000-4000-b694-0000000000a2', 'Stock T094', 'depot');

-- Contrat A : version 0 au 1er janvier (5 / t), avenant au 15 mars (6 / t).
-- Contrat B : une seule version (7 / t).
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b694-0000000000c1', 'TEST-T094-A', 'Transport T094 A', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30),
  ('00000000-0000-4000-b694-0000000000c2', 'TEST-T094-B', 'Transport T094 B', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-b694-0000000000e0', '00000000-0000-4000-b694-0000000000c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-b694-0000000000e1', '00000000-0000-4000-b694-0000000000c1', 1, 'Avenant prix', '2001-03-15'),
  ('00000000-0000-4000-b694-0000000000e2', '00000000-0000-4000-b694-0000000000c2', 0, 'Initial', '2001-01-01');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix) VALUES
  ('00000000-0000-4000-b694-0000000000e0', 'Transport mine - stock', 'tonne', 5),
  ('00000000-0000-4000-b694-0000000000e1', 'Transport mine - stock', 'tonne', 6),
  ('00000000-0000-4000-b694-0000000000e2', 'Transport mine - stock', 'tonne', 7);

INSERT INTO public.trips (id, reference, planned_date, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-b694-000000000101', 'T094-1', '2001-03-05', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b694-000000000102', 'T094-2', '2001-03-10', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b694-000000000103', 'T094-3', '2001-03-20', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b694-000000000201', 'T094-B1', '2001-03-05', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b694-000000000202', 'T094-B2', '2001-03-10', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-b694-000000000203', 'T094-B3', '2001-03-20', '00000000-0000-4000-b694-0000000000a1', '00000000-0000-4000-b694-0000000000a2', 'DELIVERED');

INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut,
  tonnage_facturable, voyages_facturables) VALUES
  ('00000000-0000-4000-b694-0000000000d1', '00000000-0000-4000-b694-0000000000c1', '2001-03-01', '2001-03-31', 'recu', 2, 'cloturee', 126, 3),
  ('00000000-0000-4000-b694-0000000000d2', '00000000-0000-4000-b694-0000000000c2', '2001-03-01', '2001-03-31', 'recu', 2, 'cloturee', 126, 3);
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, tonnage_base) VALUES
  ('00000000-0000-4000-b694-0000000000d1', '00000000-0000-4000-b694-000000000101', 'T094-1', '2001-03-05', 40),
  ('00000000-0000-4000-b694-0000000000d1', '00000000-0000-4000-b694-000000000102', 'T094-2', '2001-03-10', 44),
  ('00000000-0000-4000-b694-0000000000d1', '00000000-0000-4000-b694-000000000103', 'T094-3', '2001-03-20', 42),
  ('00000000-0000-4000-b694-0000000000d2', '00000000-0000-4000-b694-000000000201', 'T094-B1', '2001-03-05', 40),
  ('00000000-0000-4000-b694-0000000000d2', '00000000-0000-4000-b694-000000000202', 'T094-B2', '2001-03-10', 44),
  ('00000000-0000-4000-b694-0000000000d2', '00000000-0000-4000-b694-000000000203', 'T094-B3', '2001-03-20', 42);

SELECT is(public.version_contrat_applicable('00000000-0000-4000-b694-0000000000c1', '2001-03-14'),
  '00000000-0000-4000-b694-0000000000e0'::uuid, 'veille de l''avenant : version initiale');
SELECT is(public.version_contrat_applicable('00000000-0000-4000-b694-0000000000c1', '2001-03-15'),
  '00000000-0000-4000-b694-0000000000e1'::uuid, 'jour de l''avenant : nouvelle version');
SELECT is(public.version_contrat_applicable('00000000-0000-4000-b694-0000000000c1', '2000-12-31'),
  NULL::uuid, 'avant toute version : aucune');

SELECT pg_temp.se_connecter('00000000-0000-4000-b694-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE f094 AS SELECT
  public.generer_facture('00000000-0000-4000-b694-0000000000d1', 0, NULL) AS fa,
  public.generer_facture('00000000-0000-4000-b694-0000000000d2', 0, NULL) AS fb;

SELECT is((SELECT count(*)::int FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f094)), 2,
  'avenant en cours de periode : deux lignes');
SELECT is((SELECT quantite FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f094)
            AND contrat_version_id = '00000000-0000-4000-b694-0000000000e0'), 84::numeric,
  'voyages anterieurs a l''avenant : 40 + 44 t a la version initiale');
SELECT is((SELECT montant FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f094)
            AND contrat_version_id = '00000000-0000-4000-b694-0000000000e1'), 252.00::numeric,
  'voyage posterieur : 42 t a 6 (version de l''avenant)');
SELECT is((SELECT sum(montant) FROM public.facture_lignes WHERE facture_id = (SELECT fa FROM f094)), 672.00::numeric,
  'total : 84 x 5 + 42 x 6');
SELECT is((SELECT (count(*), max(libelle), sum(montant))::text FROM public.facture_lignes WHERE facture_id = (SELECT fb FROM f094)),
  '(1,"Transport mine - stock (3 voyages)",882.00)',
  'sans avenant : une ligne, libelle et montant inchanges par rapport a l''ancienne regle');

-- Un voyage date avant toute version du contrat : refus, jamais de prix suppose.
RESET ROLE;
UPDATE public.reconciliation_lignes SET date_voyage = '2000-12-20'
 WHERE reconciliation_id = '00000000-0000-4000-b694-0000000000d1' AND reference = 'T094-1';
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.generer_facture('00000000-0000-4000-b694-0000000000d1', 0, NULL) $$,
  '22023', NULL, 'voyage sans version en vigueur a sa date : facture refusee');

SELECT * FROM finish();
ROLLBACK;
