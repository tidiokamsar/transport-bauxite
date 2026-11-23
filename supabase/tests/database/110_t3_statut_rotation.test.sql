-- Test T3-01 (KD-06) : statut administratif calcule de chaque voyage
-- (v_rotations_statut), un cas par statut, pieces manquantes, aucun voyage
-- sans statut. Jeu isole (annee 2001), lu par un administrateur connecte
-- (vue security_invoker). Tout est annule.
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

SELECT plan(13);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b110-000000000001', 'admin.t110@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b110-000000000001', 'admin', 'Admin T110', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b110-0000000000a1', 'Mine T110', 'mine'),
  ('00000000-0000-4000-b110-0000000000a2', 'Stock T110', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type)
SELECT ('00000000-0000-4000-b110-0000000000b' || i)::uuid, 'TEST-T110-' || i, 'Test', 60, 'tipper' FROM generate_series(1, 9) i;
-- Tare validee de l'engin 6 avant son voyage : figee sur le voyage a l'insertion.
INSERT INTO public.tare_references (vehicle_id, tare_tonnes, motif, statut, valide_par, valide_le)
VALUES ('00000000-0000-4000-b110-0000000000b6', 20, 'Tare de test T110', 'validee', '00000000-0000-4000-b110-000000000001', '2001-01-01 00:00+00');

INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat)
SELECT ('00000000-0000-4000-b110-00000000010' || i)::uuid, 'T110-' || i, '2001-04-02', ('00000000-0000-4000-b110-0000000000b' || i)::uuid,
       '00000000-0000-4000-b110-0000000000a1', '00000000-0000-4000-b110-0000000000a2', e
  FROM (VALUES (1, 'PLANNED'), (2, 'IN_TRANSIT'), (3, 'INTERRUPTED'), (4, 'DELIVERED'), (5, 'DELIVERED'),
               (6, 'DELIVERED'), (7, 'ACCEPTED'), (8, 'CLOSED'), (9, 'REJECTED')) AS x(i, e);

-- Voyage 5 : FR saisie, soumise, non validee.
INSERT INTO public.fiches_terrain (id, numero, type, date_fiche, site_id, vehicle_id, etat) VALUES
  ('00000000-0000-4000-b110-000000000205', 'FR-T110-5', 'rotations', '2001-04-02', '00000000-0000-4000-b110-0000000000a1',
   '00000000-0000-4000-b110-0000000000b5', 'a_controler'),
  ('00000000-0000-4000-b110-000000000206', 'FR-T110-6', 'rotations', '2001-04-02', '00000000-0000-4000-b110-0000000000a1',
   '00000000-0000-4000-b110-0000000000b6', 'validee');
-- Voyage 6 : toutes les pieces et une ligne de reconciliation facturable.
INSERT INTO public.tickets_pesee_cbg (trip_id, ticket, brut, tare, mesure_le)
VALUES ('00000000-0000-4000-b110-000000000106', 'TK-T110-6', 60, 20, '2001-04-02 10:00+00');
INSERT INTO public.distances_voyage (trip_id, version, validee_charge_km)
VALUES ('00000000-0000-4000-b110-000000000106', 1, 12);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-b110-0000000000c1', 'TEST-T110', 'Transport T110', 'client', 'CBG', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut) VALUES
  ('00000000-0000-4000-b110-0000000000d1', '00000000-0000-4000-b110-0000000000c1', '2001-04-01', '2001-04-30', 'recu', 2, 'ouverte');
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base) VALUES
  ('00000000-0000-4000-b110-0000000000d1', '00000000-0000-4000-b110-000000000106', 'T110-6', '2001-04-02', '00000000-0000-4000-b110-0000000000b6', 40);

SELECT pg_temp.se_connecter('00000000-0000-4000-b110-000000000001');
SET LOCAL ROLE authenticated;

CREATE TEMP TABLE s110 AS
SELECT trip_id, statut_administratif, pieces_manquantes, controles_ouverts FROM public.v_rotations_statut
 WHERE reference LIKE 'T110-%';

SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000101'), 'ouverte', 'PLANNED : ouverte');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000102'), 'en_cours', 'IN_TRANSIT : en cours');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000103'), 'interrompue', 'INTERRUPTED : interrompue');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000104'), 'incomplete', 'DELIVERED sans FR : incomplete');
SELECT ok((SELECT 'FR non validée' = ANY (pieces_manquantes) AND 'Ticket CBG absent' = ANY (pieces_manquantes)
             FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000104'), 'pieces manquantes : FR et ticket');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000105'), 'a_controler',
  'DELIVERED avec FR saisie non validee : a controler');
SELECT ok((SELECT 'FR saisie à valider' = ANY (controles_ouverts) FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000105'),
  'controle ouvert : FR a valider');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000106'), 'rapprochee',
  'DELIVERED complet avec ligne facturable : rapprochee');
SELECT is((SELECT cardinality(pieces_manquantes) FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000106'), 0,
  'voyage rapproche : aucune piece manquante');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000107'), 'validee', 'ACCEPTED : validee');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000108'), 'cloturee', 'CLOSED : cloturee');
SELECT is((SELECT statut_administratif FROM s110 WHERE trip_id = '00000000-0000-4000-b110-000000000109'), 'a_controler',
  'REJECTED : a controler (cloture motivee)');
SELECT is((SELECT count(*)::int FROM s110 WHERE statut_administratif IS NULL), 0, 'aucun voyage sans statut');

SELECT * FROM finish();
ROLLBACK;
