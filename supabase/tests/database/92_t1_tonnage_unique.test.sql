-- Tests T1-01, T1-02 (D-192) : une seule formule de tonnage. La realisation
-- de la planification, l'indicateur de pilotage et v_tonnage_voyages donnent
-- le meme tonnage ; priorite des sources ; jamais 0 sans poids. Jeu isole sur
-- l'annee 2001 (aucune donnee reelle n'y existe). Tout est annule.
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

SELECT plan(10);

INSERT INTO auth.users (id, email) VALUES ('00000000-0000-4000-b692-000000000001', 'admin.t092@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status) VALUES
  ('00000000-0000-4000-b692-000000000001', 'admin', 'Admin T092', 'active')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status;
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b692-0000000000a1', 'Mine T092', 'mine'),
  ('00000000-0000-4000-b692-0000000000a2', 'Depot T092', 'depot');
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type) VALUES
  ('00000000-0000-4000-b692-0000000000b1', 'TEST-T092', 'Test', 60, 'tipper');

SELECT pg_temp.se_connecter(NULL);
-- T1 : ticket CBG (net 44) et pesee d'arrivee (37) : le ticket prime.
-- T2 : pesee d'arrivee seule (39).
-- T3 : livre sans aucun poids.
-- T4 : en route (non livre, ne compte pas).
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, net_weight_reception) VALUES
  ('00000000-0000-4000-b692-000000000101', 'T092-1', '2001-03-05', '00000000-0000-4000-b692-0000000000b1', '00000000-0000-4000-b692-0000000000a1', '00000000-0000-4000-b692-0000000000a2', 'DELIVERED', 37),
  ('00000000-0000-4000-b692-000000000102', 'T092-2', '2001-03-05', '00000000-0000-4000-b692-0000000000b1', '00000000-0000-4000-b692-0000000000a1', '00000000-0000-4000-b692-0000000000a2', 'DELIVERED', 39),
  ('00000000-0000-4000-b692-000000000103', 'T092-3', '2001-03-05', '00000000-0000-4000-b692-0000000000b1', '00000000-0000-4000-b692-0000000000a1', '00000000-0000-4000-b692-0000000000a2', 'DELIVERED', NULL),
  ('00000000-0000-4000-b692-000000000104', 'T092-4', '2001-03-05', '00000000-0000-4000-b692-0000000000b1', '00000000-0000-4000-b692-0000000000a1', '00000000-0000-4000-b692-0000000000a2', 'IN_TRANSIT', NULL);
INSERT INTO public.tickets_pesee_cbg (trip_id, site_id, ticket, brut, tare, mesure_le, saisi_par) VALUES
  ('00000000-0000-4000-b692-000000000101', '00000000-0000-4000-b692-0000000000a2', 'TICKET-T092-1', 62, 18, '2001-03-05 10:00+00', '00000000-0000-4000-b692-000000000001');
INSERT INTO public.objectifs_production (date_plan, site_id, version, tonnes_cible) VALUES
  ('2001-03-05', '00000000-0000-4000-b692-0000000000a1', 1, 100);

SELECT pg_temp.se_connecter('00000000-0000-4000-b692-000000000001');
SET LOCAL ROLE authenticated;

SELECT is((SELECT tonnes FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000101')), 44::numeric,
  'ticket CBG : brut 62 - tare 18 = 44, prime sur la pesee d''arrivee');
SELECT is((SELECT niveau FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000101')), 'provisoire',
  'ticket non reconcilie : niveau provisoire');
SELECT is((SELECT tonnes FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000102')), 39::numeric,
  'pesee d''arrivee seule : comptee');
SELECT is((SELECT tonnes FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000103')), NULL::numeric,
  'sans poids : NULL, jamais 0');
SELECT is((SELECT niveau FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000103')), 'sans_poids',
  'sans poids : niveau explicite');
SELECT is((SELECT count(*)::int FROM public.tonnage_retenu_voyage('00000000-0000-4000-b692-000000000104')), 0,
  'voyage non livre : hors tonnage');

SELECT is((SELECT tonnes_livrees FROM public.v_realisation_objectifs WHERE site_id = '00000000-0000-4000-b692-0000000000a1' AND date_plan = '2001-03-05'),
  83.00::numeric, 'realisation de l''objectif = 44 + 39');
SELECT is((SELECT voyages_sans_poids FROM public.v_realisation_objectifs WHERE site_id = '00000000-0000-4000-b692-0000000000a1' AND date_plan = '2001-03-05'),
  1::bigint, 'un voyage livre sans poids');
SELECT is((SELECT valeur FROM public.indicateurs_pilotage('2001-03-05', '2001-03-05', '00000000-0000-4000-b692-0000000000a1') WHERE code = 'tonnes_livrees'),
  83.00::numeric, 'indicateur de pilotage = meme tonnage que la planification');
SELECT is((SELECT sum(coalesce(tonnes_retenues, tonnes_provisoires)) FROM public.v_tonnage_voyages
            WHERE departure_site_id = '00000000-0000-4000-b692-0000000000a1' AND jour = '2001-03-05'),
  83::numeric, 'v_tonnage_voyages = meme tonnage');

SELECT * FROM finish();
ROLLBACK;
