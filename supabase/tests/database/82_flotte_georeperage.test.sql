-- Tests (D-158) : referentiel geographique unique, reprise de geofence_zones,
-- ecriture par fonctions serveur et historique, evenements geographiques
-- (hysteresis, sans doublon, heure de capture), alertes D-068, lecture
-- D-151, trajets et arrets, etats de flotte (migration
-- 20261203100000_flotte_georeperage). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(40);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO authenticated;

-- Carre de ~220 m autour de (7.60, -8.40).
CREATE FUNCTION pg_temp.carre(p_lat double precision, p_lng double precision, p_d double precision) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object('type', 'Polygon', 'coordinates', jsonb_build_array(jsonb_build_array(
    jsonb_build_array(p_lng - p_d, p_lat - p_d), jsonb_build_array(p_lng + p_d, p_lat - p_d),
    jsonb_build_array(p_lng + p_d, p_lat + p_d), jsonb_build_array(p_lng - p_d, p_lat + p_d),
    jsonb_build_array(p_lng - p_d, p_lat - p_d))));
$$;
GRANT EXECUTE ON FUNCTION pg_temp.carre(double precision, double precision, double precision) TO authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d158-000000000001', 'exploitation.d158@exemple.invalid'),
  ('00000000-0000-4000-d158-000000000002', 'parc.d158@exemple.invalid'),
  ('00000000-0000-4000-d158-000000000003', 'admin.d158@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d158-0000000000a1', 'Mine S1 D158', 'mine'),
  ('00000000-0000-4000-d158-0000000000a2', 'Mine S2 D158', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d158-000000000001', 'operations_manager', 'Exploitation D158', 'active', '00000000-0000-4000-d158-0000000000a1'),
  ('00000000-0000-4000-d158-000000000002', 'fleet_manager', 'Parc D158', 'active', '00000000-0000-4000-d158-0000000000a1'),
  ('00000000-0000-4000-d158-000000000003', 'admin', 'Admin D158', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d158-000000000001', 'settings', 'ecriture'),
  ('00000000-0000-4000-d158-000000000001', 'gps_tracking', 'lecture'),
  ('00000000-0000-4000-d158-000000000002', 'settings', 'lecture'),
  ('00000000-0000-4000-d158-000000000002', 'trips', 'lecture'),
  ('00000000-0000-4000-d158-000000000002', 'gps_tracking', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d158-0000000000b1', 'TEST-D158-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d158-0000000000a1');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d158-0000000000e1', 'TEST-D158-TAB', 'telematic_unit', 'tablette', 'jeton-tablette-d158-0001', 'active', '00000000-0000-4000-d158-0000000000a1');

-- 1. Socle ---------------------------------------------------------------------------
SELECT ok((SELECT atttypid = 'extensions.geometry'::regtype FROM pg_attribute
            WHERE attrelid = 'public.infrastructures_site'::regclass AND attname = 'geom'), 'infrastructures_site.geom : extensions.geometry');
SELECT is((SELECT count(*)::int FROM information_schema.role_table_grants WHERE grantee IN ('anon', 'authenticated')
            AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE')
            AND table_name IN ('infrastructures_site', 'infrastructures_site_versions', 'evenements_geographiques', 'geo_curseurs',
                               'geofence_zones', 'geofence_violations', 'geofence_alerts')), 0,
  'aucune ecriture directe : referentiel, evenements, tables geofence non reprises');
SELECT ok(has_function_privilege('authenticated', 'public.enregistrer_zone_site(uuid, uuid, text, text, text, jsonb, jsonb, text)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.calculer_evenements_geographiques(uuid[])', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.geo_reprendre_geofence_zones()', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.trajets_camion(uuid, timestamptz, timestamptz)', 'EXECUTE'),
  'API : ecriture par fonction, calcul et reprise reserves au service');

-- 2. Reprise de geofence_zones -------------------------------------------------------
INSERT INTO public.geofence_zones (id, name, zone_type, geometry_type, center_lat, center_lng, radius_meters, alert_on_entry, is_active, site_id, max_speed_kmh) VALUES
  ('00000000-0000-4000-d158-0000000000c1', 'Cercle D158', 'restricted', 'circle', 7.7, -8.5, 100, true, true, '00000000-0000-4000-d158-0000000000a1', 30);
INSERT INTO public.geofence_zones (id, name, zone_type, geometry_type, polygon_coordinates, is_active, site_id) VALUES
  ('00000000-0000-4000-d158-0000000000c2', 'Polygone D158', 'parking', 'polygon', '[[7.71, -8.51], [7.71, -8.50], [7.72, -8.50]]', false, NULL),
  ('00000000-0000-4000-d158-0000000000c3', 'Papillon D158', 'parking', 'polygon', '[[7.71, -8.51], [7.72, -8.50], [7.71, -8.50], [7.72, -8.51]]', true, NULL);
SELECT is(public.geo_reprendre_geofence_zones(), '{"reprises": 2, "ecartees": 1}'::jsonb, 'reprise : cercle et polygone repris, papillon invalide ecarte');
SELECT is(public.geo_reprendre_geofence_zones() ->> 'reprises', '0', 'reprise rejouable sans doublon');
SELECT ok((SELECT type = 'zone_interdite' AND alerte_entree AND vitesse_max_kmh = 30 AND statut = 'en_service'
                  AND reprise ->> 'radius_meters' = '100'
                  AND abs(extensions.st_area(extensions.geography(geom)) - pi() * 100 * 100) < 0.03 * pi() * 100 * 100
             FROM public.infrastructures_site WHERE geofence_zone_id = '00000000-0000-4000-d158-0000000000c1'),
  'cercle repris : zone interdite, polygone geodesique, ligne d''origine conservee');
SELECT ok((SELECT type = 'zone_attente' AND statut = 'suspendue' AND site_id IS NULL
                  AND extensions.st_geometrytype(geom) = 'ST_Polygon'
                  AND (SELECT count(*) FROM public.infrastructures_site_versions v WHERE v.infrastructure_id = i.id AND v.action = 'reprise') = 1
             FROM public.infrastructures_site i WHERE geofence_zone_id = '00000000-0000-4000-d158-0000000000c2'),
  'polygone [lat, lng] repris (suspendu, sans site), version de reprise');

-- 3. Ecriture par fonctions serveur -------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a1', 'zone_attente', 'ZA-D158', 'Attente',
                    pg_temp.carre(7.6, -8.4, 0.001), '{}', NULL)$$, '42501', NULL, 'sans droit d''ecriture settings ni exploitation : refus');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a2', 'zone_attente', 'ZA2-D158', 'Attente S2',
                    pg_temp.carre(7.6, -8.4, 0.001), '{}', NULL)$$, '42501', NULL, 'site hors perimetre : refus');
SELECT throws_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a1', 'zone_attente', 'ZB-D158', 'Papillon',
                    '{"type":"Polygon","coordinates":[[[-8.41,7.61],[-8.40,7.62],[-8.40,7.61],[-8.41,7.62],[-8.41,7.61]]]}', '{}', NULL)$$,
  '22023', NULL, 'geometrie invalide refusee');
SELECT throws_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a1', 'zone_attente', 'ZC-D158', 'Sans forme',
                    NULL, '{}', NULL)$$, '23514', NULL, 'zone sans polygone refusee');
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a1', 'zone_interdite', 'ZI-D158', 'Zone interdite D158',
                    pg_temp.carre(7.6, -8.4, 0.001), jsonb_build_object('valide_du', now() - interval '2 hours'), 'Creation test')$$,
  'zone interdite creee par fonction');
SELECT lives_ok($$SELECT public.enregistrer_zone_site(NULL, '00000000-0000-4000-d158-0000000000a1', 'troncon', 'TR-D158', 'Troncon D158',
                    '{"type":"LineString","coordinates":[[-8.40,7.60],[-8.39,7.60]]}', '{}', NULL)$$, 'troncon (ligne) cree');
SELECT ok((SELECT alerte_entree AND NOT alerte_sortie AND categorie = 'zone' AND surface_m2 > 40000 AND en_vigueur
             FROM public.v_zones_site WHERE code = 'ZI-D158'), 'zone interdite : alerte d''entree par defaut, surface geodesique, en vigueur');
SELECT ok((SELECT categorie = 'voie' AND longueur_m BETWEEN 1000 AND 1200 FROM public.v_zones_site WHERE code = 'TR-D158'),
  'troncon : longueur geodesique (~1,1 km)');
SELECT throws_ok($$SELECT public.enregistrer_zone_site((SELECT id FROM public.infrastructures_site WHERE code = 'TR-D158'),
                    '00000000-0000-4000-d158-0000000000a1', NULL, NULL, 'Troncon renomme', '{"type":"LineString","coordinates":[[-8.40,7.60],[-8.39,7.60]]}', '{}', NULL)$$,
  '22023', NULL, 'modification sans motif refusee');
SELECT lives_ok($$SELECT public.enregistrer_zone_site((SELECT id FROM public.infrastructures_site WHERE code = 'TR-D158'),
                    '00000000-0000-4000-d158-0000000000a1', NULL, NULL, 'Troncon renomme', '{"type":"LineString","coordinates":[[-8.40,7.60],[-8.39,7.60]]}', '{}', 'Libelle')$$,
  'modification motivee');
SELECT lives_ok($$SELECT public.changer_statut_zone_site((SELECT id FROM public.infrastructures_site WHERE code = 'TR-D158'), 'archivee', 'Fin de chantier')$$,
  'archivage motive');
SELECT throws_ok($$SELECT public.enregistrer_zone_site((SELECT id FROM public.infrastructures_site WHERE code = 'TR-D158'),
                    '00000000-0000-4000-d158-0000000000a1', NULL, NULL, 'X', '{"type":"LineString","coordinates":[[-8.40,7.60],[-8.39,7.60]]}', '{}', 'Essai')$$,
  '22023', NULL, 'objet archive non modifiable');
RESET ROLE;
SELECT is((SELECT array_agg(v.action ORDER BY v.version)::text FROM public.infrastructures_site_versions v
             JOIN public.infrastructures_site i ON i.id = v.infrastructure_id WHERE i.code = 'TR-D158'),
  '{creation,modification,statut}', 'historique : creation, modification, statut');
SELECT ok((SELECT NOT actif AND statut = 'archivee' FROM public.infrastructures_site WHERE code = 'TR-D158'), 'archive : actif = false, aucune suppression');
SELECT throws_ok($$UPDATE public.infrastructures_site_versions SET motif = 'x'$$, '42501', NULL, 'historique immuable');

-- 4. Evenements geographiques --------------------------------------------------------
-- Dehors (90, 85), dedans (80 a 75, a l'arret), dehors (70 a 68) ; puis un
-- trou de 18 min ; un point isole dedans (50) entre deux dehors (49, 48).
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, precision_m, vitesse_kmh, capture_le, source, qualite)
SELECT '00000000-0000-4000-d158-0000000000e1', '00000000-0000-4000-d158-0000000000b1', gen_random_uuid(), x.lat, x.lng, 5, x.v,
       now() - make_interval(mins => x.m), 'tablette', 'bonne'
  FROM (VALUES (90, 7.590, -8.400, 30), (85, 7.595, -8.400, 30), (80, 7.600, -8.400, 0), (79, 7.600, -8.400, 0),
               (78, 7.600, -8.400, 0), (75, 7.600, -8.400, 0), (70, 7.605, -8.400, 30), (69, 7.610, -8.400, 30),
               (68, 7.615, -8.400, 30)) AS x(m, lat, lng, v);
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, precision_m, vitesse_kmh, capture_le, source, qualite)
SELECT '00000000-0000-4000-d158-0000000000e1', '00000000-0000-4000-d158-0000000000b1', gen_random_uuid(), x.lat, x.lng, 5, x.v,
       now() - make_interval(mins => x.m), 'tablette', x.q
  FROM (VALUES (65, 7.600, -8.400, 0, 'aberrante'), (50, 7.600, -8.400, 0, 'bonne'), (49, 7.620, -8.400, 30, 'bonne'),
               (48, 7.625, -8.400, 30, 'bonne')) AS x(m, lat, lng, v, q);
SELECT is((SELECT array_agg(e.type ORDER BY e.survenu_le)::text FROM public.evenements_geographiques e
             JOIN public.infrastructures_site z ON z.id = e.zone_id WHERE z.code = 'ZI-D158'),
  '{entree,sortie}', 'calcul a la reception : une entree, une sortie ; point isole sans evenement (hysteresis)');
SELECT ok((SELECT survenu_le = now() - interval '80 minutes' FROM public.evenements_geographiques e
             JOIN public.infrastructures_site z ON z.id = e.zone_id WHERE z.code = 'ZI-D158' AND e.type = 'entree'),
  'entree horodatee a la capture de la premiere position confirmante');
SELECT ok((SELECT entree_le = now() - interval '80 minutes' AND duree_presence_s = 600 AND incertitude_s = 300
             FROM public.evenements_geographiques e JOIN public.infrastructures_site z ON z.id = e.zone_id
            WHERE z.code = 'ZI-D158' AND e.type = 'sortie'), 'sortie : presence de 600 s, incertitude de 300 s');
SELECT is(public.calculer_evenements_geographiques(NULL), 0, 'recalcul : aucun doublon');
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, precision_m, vitesse_kmh, capture_le, source, qualite)
VALUES ('00000000-0000-4000-d158-0000000000e1', '00000000-0000-4000-d158-0000000000b1', gen_random_uuid(), 7.6, -8.4, 5, 0,
        now() - interval '76 minutes', 'tablette', 'bonne');
SELECT is((SELECT count(*)::int FROM public.evenements_geographiques e JOIN public.infrastructures_site z ON z.id = e.zone_id
            WHERE z.code = 'ZI-D158'), 2, 'position recue apres le traitement de sa periode : non rejouee');
SELECT throws_ok($$DELETE FROM public.evenements_geographiques$$, '42501', NULL, 'evenements immuables');

-- 5. Alertes (registre D-068) et lecture D-151 -------------------------------------
SELECT is((SELECT array_agg(c.regle)::text FROM public.v_alertes_candidates c WHERE c.reference_type = 'evenement_geo'
             AND c.vehicle_id = '00000000-0000-4000-d158-0000000000b1'), '{geo_entree_zone}',
  'alerte candidate : entree en zone interdite seulement (sortie sans regle)');
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000003');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.actualiser_alertes(true)$$, 'actualisation des alertes');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.alerts WHERE regle = 'geo_entree_zone' AND vehicle_id = '00000000-0000-4000-d158-0000000000b1'
             AND module = 'gps_tracking'), 1, 'alerte creee dans le registre');
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_evenements_geographiques) + (SELECT count(*)::int FROM public.alerts WHERE regle = 'geo_entree_zone')
          + (SELECT count(*)::int FROM public.trajet_positions('00000000-0000-4000-d158-0000000000b1', now() - interval '2 hours', now())), 0,
  'D-151 : parc sans lecture des evenements, de l''alerte ni du trajet');
RESET ROLE;

-- 6. Trajets et arrets ---------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_evenements_geographiques WHERE immatriculation = 'TEST-D158-C1' AND nature = 'indice_gps'), 2,
  'exploitation : evenements lisibles, nature indice GPS');
SELECT is((SELECT count(*)::int FROM public.trajet_positions('00000000-0000-4000-d158-0000000000b1', now() - interval '2 hours', now())), 13,
  'trajet : positions qualifiees seulement (aberrante exclue)');
SELECT is((SELECT array_agg(nb_positions ORDER BY segment)::text FROM public.trajets_camion('00000000-0000-4000-d158-0000000000b1', now() - interval '2 hours', now())),
  '{10,3}', 'deux segments : trou de 18 min, jamais d''interpolation');
SELECT ok((SELECT nature_distance = 'estimee_gps_non_facturable' AND distance_estimee_m BETWEEN 2700 AND 2900 AND nb_arrets = 1 AND duree_arrets_s = 300
             FROM public.trajets_camion('00000000-0000-4000-d158-0000000000b1', now() - interval '2 hours', now()) WHERE segment = 1),
  'segment 1 : distance PostGIS estimee non facturable, un arret de 300 s');
SELECT ok((SELECT duree_s = 300 AND latitude = 7.6 AND nb_positions = 5
             FROM public.arrets_camion('00000000-0000-4000-d158-0000000000b1', now() - interval '2 hours', now())),
  'arret : premiere position immobile, duree observee');
SELECT throws_ok($$SELECT * FROM public.trajet_positions('00000000-0000-4000-d158-0000000000b1', now() - interval '30 days', now())$$,
  '22023', NULL, 'periode au-dela du reglage refusee');

-- 7. Etats de flotte -----------------------------------------------------------------
SELECT ok((SELECT deplacement = 'inconnu' AND gps_communication = 'indisponible' AND etat_operationnel = 'disponible' AND positions_visibles
             FROM public.v_etats_flotte WHERE vehicle_id = '00000000-0000-4000-d158-0000000000b1'),
  'derniere position qualifiee trop ancienne, terminal communiquant : deplacement inconnu, GPS indisponible');
RESET ROLE;
UPDATE public.vehicles SET status = 'maintenance' WHERE id = '00000000-0000-4000-d158-0000000000b1';
INSERT INTO public.positions_gps (appareil_id, vehicle_id, client_id, latitude, longitude, precision_m, vitesse_kmh, capture_le, source, qualite)
VALUES ('00000000-0000-4000-d158-0000000000e1', '00000000-0000-4000-d158-0000000000b1', gen_random_uuid(), 7.63, -8.4, 5, 42,
        now() - interval '30 seconds', 'tablette', 'bonne');
SELECT pg_temp.se_connecter('00000000-0000-4000-d158-000000000001');
SET LOCAL ROLE authenticated;
SELECT ok((SELECT deplacement = 'mouvement' AND gps_communication = 'actif' AND etat_operationnel = 'indisponible'
                  AND ecart = 'immobilise_en_mouvement'
             FROM public.v_etats_flotte WHERE vehicle_id = '00000000-0000-4000-d158-0000000000b1'),
  'etat operationnel de la flotte (jamais du GPS) et ecart avec le deplacement');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
