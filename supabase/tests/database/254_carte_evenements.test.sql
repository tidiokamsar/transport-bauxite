-- Tests (D-242, lot M9) : vue v_carte_immobilisations (migration
-- 20270112110000_carte_evenements). Position a l'heure de la declaration :
-- declaration d'origine d'abord, sinon derniere position GPS anterieure dans
-- la fenetre parametree, jamais posterieure ni aberrante ; immobilisations
-- ouvertes seulement ; perimetre maintenance et site ; position masquee hors
-- lecteurs D-151. Jeu isole (annee 2001), tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(17);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;
CREATE FUNCTION pg_temp.ligne(p_vehicle uuid) RETURNS public.v_carte_immobilisations
LANGUAGE sql AS $$ SELECT * FROM public.v_carte_immobilisations WHERE vehicle_id = p_vehicle $$;
GRANT EXECUTE ON FUNCTION pg_temp.ligne(uuid) TO authenticated;
CREATE FUNCTION pg_temp.nb() RETURNS int
LANGUAGE sql AS $$ SELECT count(*)::int FROM public.v_carte_immobilisations WHERE immatriculation LIKE 'TEST-D242-%' $$;
GRANT EXECUTE ON FUNCTION pg_temp.nb() TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d242-000000000001', 'admin.d242@exemple.invalid'),
  ('00000000-0000-4000-d242-000000000002', 'exploitation.d242@exemple.invalid'),
  ('00000000-0000-4000-d242-000000000003', 'maintenance.d242@exemple.invalid'),
  ('00000000-0000-4000-d242-000000000004', 'autre-site.d242@exemple.invalid'),
  ('00000000-0000-4000-d242-000000000005', 'sans-droit.d242@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d242-0000000000a1', 'Mine D242', 'mine'),
  ('00000000-0000-4000-d242-0000000000a2', 'Autre D242', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d242-000000000001', 'admin', 'Admin D242', 'active', NULL),
  ('00000000-0000-4000-d242-000000000002', 'operations_manager', 'Exploitation D242', 'active', '00000000-0000-4000-d242-0000000000a1'),
  ('00000000-0000-4000-d242-000000000003', 'maintenance_chief', 'Maintenance D242', 'active', '00000000-0000-4000-d242-0000000000a1'),
  ('00000000-0000-4000-d242-000000000004', 'operations_manager', 'Autre site D242', 'active', '00000000-0000-4000-d242-0000000000a2'),
  ('00000000-0000-4000-d242-000000000005', 'fleet_manager', 'Sans droit D242', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u::uuid, m, 'lecture' FROM unnest(ARRAY['00000000-0000-4000-d242-000000000002', '00000000-0000-4000-d242-000000000004']) u,
                                  unnest(ARRAY['maintenance', 'gps_tracking', 'trips']) m
UNION ALL SELECT '00000000-0000-4000-d242-000000000003'::uuid, 'maintenance', 'lecture'
UNION ALL SELECT '00000000-0000-4000-d242-000000000005'::uuid, 'maintenance', 'aucun'
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d242-0000000000b1', 'TEST-D242-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d242-0000000000a1'),
  ('00000000-0000-4000-d242-0000000000b2', 'TEST-D242-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d242-0000000000a1'),
  ('00000000-0000-4000-d242-0000000000b3', 'TEST-D242-C3', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d242-0000000000a1'),
  ('00000000-0000-4000-d242-0000000000b4', 'TEST-D242-C4', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d242-0000000000a1');
-- C1 : declaration d'origine avec position ; C2 : sans declaration, GPS avant ;
-- C3 : GPS hors fenetre ou posterieur seulement ; C4 : immobilisation cloturee.
INSERT INTO public.immobilisations (id, vehicle_id, debut, fin, cause, imputation, description, statut, declare_le) VALUES
  ('00000000-0000-4000-d242-0000000000c1', '00000000-0000-4000-d242-0000000000b1', '2001-03-12 09:45+00', NULL, 'panne', 'a_determiner', 'Panne D242', 'ouverte', '2001-03-12 10:00+00'),
  ('00000000-0000-4000-d242-0000000000c2', '00000000-0000-4000-d242-0000000000b2', '2001-03-12 09:45+00', NULL, 'panne', 'a_determiner', 'Panne D242', 'ouverte', '2001-03-12 10:00+00'),
  ('00000000-0000-4000-d242-0000000000c3', '00000000-0000-4000-d242-0000000000b3', '2001-03-12 09:45+00', NULL, 'accident', 'a_determiner', 'Accident D242', 'ouverte', '2001-03-12 10:00+00'),
  ('00000000-0000-4000-d242-0000000000c4', '00000000-0000-4000-d242-0000000000b4', '2001-03-12 09:45+00', '2001-03-12 11:00+00', 'panne', 'loueur', 'Cloturee D242', 'cloturee', '2001-03-12 10:00+00');
INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, site_id, capture_le, latitude, longitude, precision_m,
                                             position_capture_le, emetteur, client_id, statut, objet_type, objet_id) VALUES
  ('immobilisation_signalee', 'chauffeur', 'elevee', 'maintenance', '00000000-0000-4000-d242-0000000000b1', '00000000-0000-4000-d242-0000000000a1',
   '2001-03-12 09:58+00', 9.5, -13.5, 8, '2001-03-12 09:58+00', 'test:d242', 'd242-e1', 'qualifie', 'immobilisation', '00000000-0000-4000-d242-0000000000c1');
INSERT INTO public.positions_gps (vehicle_id, client_id, latitude, longitude, precision_m, capture_le, recu_le, source, qualite) VALUES
  ('00000000-0000-4000-d242-0000000000b1', gen_random_uuid(), 7.0, -8.0, 5, '2001-03-12 09:55+00', '2001-03-12 09:55+00', 'reprise', 'bonne'),
  ('00000000-0000-4000-d242-0000000000b2', gen_random_uuid(), 9.6, -13.6, 5, '2001-03-12 09:50+00', '2001-03-12 09:50+00', 'reprise', 'bonne'),
  ('00000000-0000-4000-d242-0000000000b2', gen_random_uuid(), 9.9, -13.9, 5, '2001-03-12 09:56+00', '2001-03-12 09:56+00', 'reprise', 'aberrante'),
  ('00000000-0000-4000-d242-0000000000b2', gen_random_uuid(), 9.7, -13.7, 5, '2001-03-12 10:30+00', '2001-03-12 10:30+00', 'reprise', 'bonne'),
  ('00000000-0000-4000-d242-0000000000b3', gen_random_uuid(), 9.8, -13.8, 5, '2001-03-12 08:00+00', '2001-03-12 08:00+00', 'reprise', 'bonne'),
  ('00000000-0000-4000-d242-0000000000b3', gen_random_uuid(), 9.8, -13.8, 5, '2001-03-12 10:05+00', '2001-03-12 10:05+00', 'reprise', 'bonne');

-- 1. Objet et droits -----------------------------------------------------------------------
SELECT has_view('public', 'v_carte_immobilisations', 'vue v_carte_immobilisations');
SELECT ok(NOT has_table_privilege('anon', 'public.v_carte_immobilisations', 'SELECT')
          AND has_table_privilege('authenticated', 'public.v_carte_immobilisations', 'SELECT'),
  'lecture : comptes connectes seulement');
SELECT ok((SELECT 'security_barrier=true' = ANY (reloptions) AND NOT coalesce('security_invoker=true' = ANY (reloptions), false)
             FROM pg_class WHERE oid = 'public.v_carte_immobilisations'::regclass),
  'vue security_barrier, perimetre explicite (pas de security_invoker vers une table fermee)');

-- 2. Administrateur ------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000001');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.nb(), 3, 'immobilisations ouvertes seulement (cloturee exclue)');
SELECT ok((SELECT position_source = 'declaration' AND latitude = 9.5 AND longitude = -13.5 AND position_capture_le = '2001-03-12 09:58+00'
             FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b1')),
  'C1 : position de la declaration d''origine, prioritaire sur le GPS');
SELECT ok((SELECT evenement_type = 'immobilisation_signalee' AND evenement_statut = 'qualifie'
             FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b1')),
  'C1 : declaration d''origine et son statut');
SELECT ok((SELECT position_source = 'gps' AND latitude = 9.6 AND position_capture_le = '2001-03-12 09:50+00' AND position_qualite = 'bonne'
             FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b2')),
  'C2 : derniere position GPS anterieure a la declaration (aberrante et posterieure ignorees)');
SELECT ok((SELECT position_source IS NULL AND latitude IS NULL AND longitude IS NULL AND position_capture_le IS NULL
             FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b3')),
  'C3 : GPS hors fenetre ou posterieur : aucune position (jamais inventee)');
RESET ROLE;

-- 3. Fenetre parametree --------------------------------------------------------------------
INSERT INTO public.settings (key, value) VALUES ('gps_carte_fenetre_declaration_minutes', '{"value": "5"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT latitude IS NULL FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b2')),
  'fenetre de 5 min : la position de 09:50 n''est plus retenue');
RESET ROLE;
INSERT INTO public.settings (key, value) VALUES ('gps_carte_fenetre_declaration_minutes', '{"value": "180"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT position_capture_le = '2001-03-12 08:00+00' FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b3')),
  'fenetre de 180 min : position anterieure de 08:00 retenue, jamais celle de 10:05');
RESET ROLE;
DELETE FROM public.settings WHERE key = 'gps_carte_fenetre_declaration_minutes';

-- 4. Exploitation du site (lecteur des positions) ------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000002');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.nb(), 3, 'exploitation du site : les trois immobilisations ouvertes');
SELECT ok((SELECT position_source = 'gps' AND latitude = 9.6 FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b2')),
  'exploitation : position GPS a la declaration visible (D-151)');
RESET ROLE;

-- 5. Maintenance (hors lecteurs des positions) ---------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000003');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.nb(), 3, 'maintenance : immobilisations lisibles');
SELECT is((SELECT count(*)::int FROM public.v_carte_immobilisations WHERE immatriculation LIKE 'TEST-D242-%' AND latitude IS NOT NULL), 0,
  'maintenance : aucune position (D-151)');
SELECT ok((SELECT position_masquee AND position_source IS NULL FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b1'))
          AND (SELECT NOT position_masquee FROM pg_temp.ligne('00000000-0000-4000-d242-0000000000b3')),
  'maintenance : position de la declaration signalee masquee, pas absente');
RESET ROLE;

-- 6. Hors perimetre ------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000004');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.nb(), 0, 'autre site : aucune immobilisation');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d242-000000000005');
SET LOCAL ROLE authenticated;
SELECT is(pg_temp.nb(), 0, 'sans droit maintenance : aucune immobilisation');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
