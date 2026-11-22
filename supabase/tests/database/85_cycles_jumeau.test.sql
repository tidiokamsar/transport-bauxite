-- Tests (D-162) : reconstitution des phases d'une rotation (etats du voyage,
-- evenements geographiques, arrivee declaree, ticket CBG), natures
-- distinguees, phase sans source inconnue, masquage D-151, indicateurs par
-- dimension avec fiabilite, files d'attente, perimetre de site et droits
-- (migration 20261205100000_jumeau_cycles). Periode vide en production
-- (annee 2001). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(29);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d162-000000000001', 'exploitation.d162@exemple.invalid'),
  ('00000000-0000-4000-d162-000000000002', 'parc.d162@exemple.invalid'),
  ('00000000-0000-4000-d162-000000000003', 'autre-site.d162@exemple.invalid'),
  ('00000000-0000-4000-d162-000000000004', 'sans-droit.d162@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d162-0000000000a1', 'Mine D162', 'mine'),
  ('00000000-0000-4000-d162-0000000000a2', 'Depot D162', 'mine'),
  ('00000000-0000-4000-d162-0000000000a3', 'Autre D162', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d162-000000000001', 'operations_manager', 'Exploitation D162', 'active', '00000000-0000-4000-d162-0000000000a1'),
  ('00000000-0000-4000-d162-000000000002', 'fleet_manager', 'Parc D162', 'active', NULL),
  ('00000000-0000-4000-d162-000000000003', 'fleet_manager', 'Autre site D162', 'active', '00000000-0000-4000-d162-0000000000a3'),
  ('00000000-0000-4000-d162-000000000004', 'fleet_manager', 'Sans droit D162', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d162-000000000001', 'trips', 'lecture'),
  ('00000000-0000-4000-d162-000000000001', 'gps_tracking', 'lecture'),
  ('00000000-0000-4000-d162-000000000002', 'trips', 'lecture'),
  ('00000000-0000-4000-d162-000000000002', 'gps_tracking', 'lecture'),
  ('00000000-0000-4000-d162-000000000003', 'trips', 'lecture'),
  ('00000000-0000-4000-d162-000000000004', 'trips', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d162-0000000000b1', 'TEST-D162-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d162-0000000000a1'),
  ('00000000-0000-4000-d162-0000000000b2', 'TEST-D162-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d162-0000000000a1');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d162-0000000000e1', 'TEST-D162-TAB', 'telematic_unit', 'tablette', 'jeton-tablette-d162-0001', 'active', '00000000-0000-4000-d162-0000000000a1');
INSERT INTO public.infrastructures_site (id, site_id, type, code, libelle, geom) VALUES
  ('00000000-0000-4000-d162-0000000000c1', '00000000-0000-4000-d162-0000000000a1', 'zone_attente', 'ZA-D162', 'Attente D162',
   extensions.st_setsrid(extensions.st_geomfromgeojson('{"type":"Polygon","coordinates":[[[-8.31,7.89],[-8.29,7.89],[-8.29,7.91],[-8.31,7.91],[-8.31,7.89]]]}'), 4326)),
  ('00000000-0000-4000-d162-0000000000c2', '00000000-0000-4000-d162-0000000000a1', 'point_chargement', 'PC-D162', 'Chargement D162', NULL),
  ('00000000-0000-4000-d162-0000000000c3', '00000000-0000-4000-d162-0000000000a2', 'depot_reception', 'DR-D162', 'Reception D162', NULL);

-- Rotation 1 (camion C1) : cycle complet, etats declares (charge valide),
-- indices GPS au chargement et au retour, ticket CBG.
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat) VALUES
  ('00000000-0000-4000-d162-000000000101', 'TCYC-D162-1', '2001-03-10', '00000000-0000-4000-d162-0000000000b1',
   '00000000-0000-4000-d162-0000000000a1', '00000000-0000-4000-d162-0000000000a2', 'DELIVERED'),
  ('00000000-0000-4000-d162-000000000102', 'TCYC-D162-2', '2001-03-10', '00000000-0000-4000-d162-0000000000b2',
   '00000000-0000-4000-d162-0000000000a1', '00000000-0000-4000-d162-0000000000a2', 'IN_TRANSIT');
INSERT INTO public.trip_events (trip_id, etat_avant, etat_apres, survenu_le, origine) VALUES
  ('00000000-0000-4000-d162-000000000101', 'PLANNED', 'ASSIGNED', '2001-03-10 07:50+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'ASSIGNED', 'AT_LOADING', '2001-03-10 08:10+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'AT_LOADING', 'LOADING', '2001-03-10 08:40+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'LOADING', 'LOADED', '2001-03-10 09:00+00', 'valide'),
  ('00000000-0000-4000-d162-000000000101', 'LOADED', 'IN_TRANSIT', '2001-03-10 09:05+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'IN_TRANSIT', 'AT_DESTINATION', '2001-03-10 10:00+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'AT_DESTINATION', 'UNLOADING', '2001-03-10 10:20+00', 'declare'),
  ('00000000-0000-4000-d162-000000000101', 'UNLOADING', 'DELIVERED', '2001-03-10 10:40+00', 'declare'),
  ('00000000-0000-4000-d162-000000000102', 'ASSIGNED', 'AT_LOADING', '2001-03-10 13:00+00', 'declare'),
  ('00000000-0000-4000-d162-000000000102', 'AT_LOADING', 'LOADING', '2001-03-10 13:30+00', 'declare'),
  ('00000000-0000-4000-d162-000000000102', 'LOADING', 'LOADED', '2001-03-10 13:50+00', 'declare'),
  ('00000000-0000-4000-d162-000000000102', 'LOADED', 'IN_TRANSIT', '2001-03-10 13:55+00', 'declare');
INSERT INTO public.tickets_pesee_cbg (trip_id, site_id, ticket, brut, tare, mesure_le) VALUES
  ('00000000-0000-4000-d162-000000000101', '00000000-0000-4000-d162-0000000000a2', 'TK-D162-1', 50, 15, '2001-03-10 10:15+00');
-- Retour a vide : trois positions qualifiees espacees de 5 min (~2,22 km),
-- puis un trou de 25 min non franchi.
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, precision_m, vitesse_kmh, capture_le, source, qualite)
SELECT '00000000-0000-4000-d162-0000000000e1', '00000000-0000-4000-d162-0000000000b1', gen_random_uuid(), x.lat, -8.40, 5, 40,
       x.t::timestamptz, 'tablette', 'bonne'
  FROM (VALUES (7.60, '2001-03-10 10:45+00'), (7.61, '2001-03-10 10:50+00'), (7.62, '2001-03-10 10:55+00'),
               (7.70, '2001-03-10 11:20+00')) AS x(lat, t);
INSERT INTO public.evenements_geographiques (vehicle_id, zone_id, type, survenu_le, latitude, longitude, positions_confirmation, entree_le) VALUES
  ('00000000-0000-4000-d162-0000000000b1', '00000000-0000-4000-d162-0000000000c1', 'entree', '2001-03-10 08:25+00', 7.9, -8.3, 2, NULL),
  ('00000000-0000-4000-d162-0000000000b1', '00000000-0000-4000-d162-0000000000c2', 'entree', '2001-03-10 08:35+00', 7.9, -8.3, 2, NULL),
  ('00000000-0000-4000-d162-0000000000b1', '00000000-0000-4000-d162-0000000000c1', 'sortie', '2001-03-10 08:36+00', 7.9, -8.3, 2, '2001-03-10 08:25+00'),
  ('00000000-0000-4000-d162-0000000000b1', '00000000-0000-4000-d162-0000000000c1', 'entree', '2001-03-10 11:50+00', 7.9, -8.3, 2, NULL);
-- Rotation 2 (camion C2) : arrivee au chargement declaree par la tablette,
-- rien apres le depart en transport.
INSERT INTO public.evenements_operationnels (type, source, gravite, module, vehicle_id, trip_id, site_id, capture_le, emetteur, statut) VALUES
  ('arrivee_declaree', 'chauffeur', 'information', 'trips', '00000000-0000-4000-d162-0000000000b2', '00000000-0000-4000-d162-000000000102',
   '00000000-0000-4000-d162-0000000000a1', '2001-03-10 13:20+00', 'systeme', 'non_requise');

-- 1. API ------------------------------------------------------------------------------
SELECT ok(has_function_privilege('authenticated', 'public.cycles_rotations(date, date, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.indicateurs_cycles(date, date, text, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.cycle_phases(uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.files_attente(timestamptz, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.catalogue_indicateurs_cycles()', 'EXECUTE'),
  'API : lectures executables par les comptes');
SELECT ok(NOT has_function_privilege('authenticated', 'public.cycle_bornes(date, date, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.cycle_mesures(date, date, uuid, boolean)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.cycles_rotations(date, date, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.files_attente(timestamptz, uuid)', 'EXECUTE'),
  'API : calcul interne non expose, rien pour anon');
SELECT is((SELECT count(*)::int FROM public.catalogue_indicateurs_cycles() WHERE definition <> '' AND formule <> '' AND source <> '' AND unite <> ''), 11,
  'catalogue : 11 indicateurs avec definition, formule, source et unite');

-- 2. Reconstitution (lecteur des positions) -----------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d162-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE r1 ON COMMIT DROP AS
  SELECT * FROM public.cycles_rotations('2001-03-01', '2001-03-31') WHERE reference = 'TCYC-D162-1';
SELECT ok((SELECT bornes -> 'arrivee_chargement' ->> 'nature' = 'observee_gps'
                  AND (bornes -> 'arrivee_chargement' ->> 'le')::timestamptz = '2001-03-10 08:25+00'
                  AND bornes -> 'depart' ->> 'nature' = 'declaree' AND bornes -> 'fin_chargement' ->> 'nature' = 'validee'
             FROM r1), 'bornes : arrivee au chargement observee GPS, depart declare, charge valide');
SELECT ok((SELECT approche_s = 900 AND approche_nature = 'calculee' AND attente_chargement_s = 900 AND chargement_s = 1200
             FROM r1), 'approche 15 min, attente 15 min, chargement 20 min (sources melangees : calculee)');
SELECT ok((SELECT transport_s = 3600 AND attente_dechargement_s = 1200 AND attente_dechargement_nature = 'declaree'
                  AND dechargement_s = 1200 AND affectation_s = 1200 FROM r1),
  'transport 60 min, attente a destination et dechargement 20 min declares, affectation 20 min');
SELECT ok((SELECT bornes -> 'pesee' ->> 'nature' = 'ticket_cbg' AND (bornes -> 'pesee' ->> 'le')::timestamptz = '2001-03-10 10:15+00' FROM r1),
  'pesee : heure du ticket CBG');
SELECT ok((SELECT retour_s = 4200 AND rotation_s = 9000 AND rotation_nature = 'declaree' AND cycle_s = 13200 AND cycle_nature = 'calculee' FROM r1),
  'retour 70 min observe, rotation 150 min declaree, cycle 220 min');
SELECT ok((SELECT point_chargement = 'PC-D162 · Chargement D162' AND positions_visibles FROM r1),
  'point de chargement : dernier point de chargement observe');
SELECT ok((SELECT km_vide BETWEEN 2.1 AND 2.3 AND NOT km_vide_complet AND km_vide_nature = 'estimee_gps_non_facturable' FROM r1),
  'km a vide estimes (~2,22 km), trou non franchi signale, non facturable');
SELECT ok((SELECT bornes -> 'arrivee_chargement' ->> 'nature' = 'declaree' AND approche_s = 1200 AND approche_nature = 'declaree'
                  AND attente_chargement_s = 600 AND transport_s IS NULL AND transport_nature = 'inconnue' AND point_chargement IS NULL
             FROM public.cycles_rotations('2001-03-01', '2001-03-31') WHERE reference = 'TCYC-D162-2'),
  'rotation 2 : arrivee declaree par la tablette ; transport sans source = inconnue, jamais estimee');
SELECT is((SELECT array_agg(phase || ':' || statut ORDER BY ordre)::text FROM public.cycle_phases('00000000-0000-4000-d162-000000000101')),
  '{affectation:mesuree,depart:instant,approche_chargement:mesuree,attente_chargement:mesuree,chargement:mesuree,transport_charge:mesuree,attente_destination:mesuree,pesee:instant,dechargement:mesuree,retour:mesuree}',
  'cycle_phases : dix phases dans l''ordre du cycle');
SELECT ok((SELECT nature = 'ticket_cbg' AND duree_s IS NULL FROM public.cycle_phases('00000000-0000-4000-d162-000000000101') WHERE phase = 'pesee'),
  'cycle_phases : la pesee est un instant (ticket CBG)');
RESET ROLE;

-- 3. Masquage D-151 (lit les voyages, pas les positions) ----------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d162-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT NOT positions_visibles AND bornes -> 'arrivee_chargement' ->> 'nature' = 'masquee'
                  AND bornes -> 'arrivee_chargement' ->> 'le' IS NULL AND approche_s IS NULL AND approche_nature = 'masquee'
                  AND retour_s IS NULL AND cycle_s IS NULL AND point_chargement IS NULL
             FROM public.cycles_rotations('2001-03-01', '2001-03-31') WHERE reference = 'TCYC-D162-1'),
  'D-151 : bornes GPS, durees dependantes et point de chargement masques');
SELECT ok((SELECT transport_s = 3600 AND rotation_s = 9000 FROM public.cycles_rotations('2001-03-01', '2001-03-31') WHERE reference = 'TCYC-D162-1'),
  'D-151 : durees declarees visibles');
SELECT is((SELECT statut FROM public.cycle_phases('00000000-0000-4000-d162-000000000101') WHERE phase = 'retour'), 'masquee',
  'D-151 : phase de retour masquee dans le detail');

-- 4. Indicateurs (agregats conserves, D-151) ----------------------------------------
CREATE TEMP TABLE ig ON COMMIT DROP AS SELECT * FROM public.indicateurs_cycles('2001-03-01', '2001-03-31', 'global');
SELECT ok((SELECT rotations = 2 AND couvertes = 2 AND moyenne = 20.0 AND fiabilite_pct = 100.0 FROM ig WHERE indicateur = 'chargement'),
  'chargement : 2 rotations couvertes, moyenne 20 min, fiabilite 100 %');
SELECT ok((SELECT couvertes = 1 AND fiabilite_pct = 50.0 AND moyenne = 60.0 FROM ig WHERE indicateur = 'transport'),
  'transport : une rotation sur deux couverte, fiabilite 50 %');
SELECT ok((SELECT couvertes = 2 AND couvertes_calculees = 1 AND couvertes_declarees = 1 AND couvertes_gps = 0 AND moyenne = 17.5 FROM ig WHERE indicateur = 'approche'),
  'approche : repartition par nature, moyenne 17,5 min (agregat conserve pour un lecteur sans GPS)');
SELECT ok((SELECT couvertes = 1 AND unite = 'km' AND definition IS NOT NULL AND formule IS NOT NULL AND calcule_le IS NOT NULL
                  AND periode_debut = '2001-03-01' FROM ig WHERE indicateur = 'km_vide'),
  'km a vide : unite, definition, formule, periode et heure de calcul');
SELECT is((SELECT count(DISTINCT cle)::int FROM public.indicateurs_cycles('2001-03-01', '2001-03-31', 'camion') WHERE indicateur = 'chargement'), 2,
  'dimension camion : une ligne par camion');
SELECT is((SELECT array_agg(libelle ORDER BY libelle)::text FROM public.indicateurs_cycles('2001-03-01', '2001-03-31', 'point_chargement') WHERE indicateur = 'chargement'),
  '{"Inconnu (aucune entree GPS observee)","PC-D162 · Chargement D162"}', 'dimension point de chargement : inconnu affiche');
SELECT throws_ok($$SELECT * FROM public.indicateurs_cycles('2001-03-01', '2001-03-31', 'xyz')$$, '22023', NULL, 'dimension inconnue refusee');
SELECT throws_ok($$SELECT * FROM public.cycles_rotations('2001-03-31', '2001-03-01')$$, '22023', NULL, 'periode inversee refusee');

-- 5. Files d'attente ----------------------------------------------------------------
SELECT ok((SELECT presents = 1 AND presents_sans_position_recente = 1 AND camions IS NULL AND saturation_pct IS NULL AND capacite IS NULL
             FROM public.files_attente('2001-03-10 08:30+00') WHERE zone_code = 'ZA-D162'),
  'file : 1 camion en attente, sans position recente, liste masquee hors D-151, capacite inconnue');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d162-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT presents = 1 AND jsonb_array_length(camions) = 1 AND camions -> 0 ->> 'immatriculation' = 'TEST-D162-C1'
             FROM public.files_attente('2001-03-10 08:30+00') WHERE zone_code = 'ZA-D162')
          AND (SELECT presents = 0 FROM public.files_attente('2001-03-10 08:30+00') WHERE zone_code = 'PC-D162')
          AND (SELECT presents = 0 FROM public.files_attente('2001-03-10 08:40+00') WHERE zone_code = 'ZA-D162'),
  'file : liste des camions pour le lecteur des positions ; sortie observee = plus present');
SELECT is((SELECT count(*)::int FROM public.files_attente('2001-03-10 08:30+00') WHERE zone_code = 'DR-D162'), 0,
  'file : zone d''un site hors perimetre absente');
RESET ROLE;

-- 6. Perimetre et droits ------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d162-000000000003');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.cycles_rotations('2001-03-01', '2001-03-31') WHERE reference LIKE 'TCYC-D162-%'), 0,
  'perimetre : rotations d''un autre site invisibles');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d162-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT * FROM public.cycles_rotations('2001-03-01', '2001-03-31')$$, '42501', NULL, 'sans droit trips : refus');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
