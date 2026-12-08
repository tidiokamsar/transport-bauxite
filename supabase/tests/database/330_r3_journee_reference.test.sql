-- Tests R3 du recentrage (D-280) : JOURNEE DE REFERENCE du shift A (kit
-- 06_JOURNEE_DE_REFERENCE.md), rejouee sur le jeu de donnees etiquete
-- (dec0de00). Scenario joue par etapes dans une transaction pgTAP, par les
-- fonctions serveur et les transitions du cycle (aucune ecriture directe
-- d'etat). Etapes citerne 9 et 14 jouees (R4) ; tablette partagee (13) et
-- GPS (verifications 9-11) dependent des lots R5-R6, non jouees ici.
-- Couvertures ailleurs : tarif fige = tests 94/96, tare de reference =
-- tests dedies D-095, ticket CBG unitaire = test 62, synchronisation = R6.
-- Jeu isole ; fuseau UTC (Conakry) ; tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
SET LOCAL TimeZone = 'UTC';

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;
CREATE FUNCTION pg_temp.fiche_pp(p_driver text, p_autres jsonb) RETURNS jsonb
LANGUAGE sql AS $$
  SELECT jsonb_build_object(
    'driver_id', p_driver, 'date_poste', current_date, 'shift_id', '00000000-0000-4000-9000-000000330e01',
    'effectue_le', now() - interval '2 hours',
    'epi_casque', true, 'epi_chaussures', true, 'epi_haute_visibilite', true, 'epi_radio', true,
    'alcoolemie', 'realise_negatif', 'alcoolemie_resultat', '0,00', 'stupefiants', 'non_requis',
    'fatigue', false, 'somnolence', false, 'vigilance_alteree', false, 'medicaments_vigilance', false,
    'decision', 'apte') || p_autres;
$$;

CREATE FUNCTION pg_temp.jouer(p_trip uuid, p_etats text[], p_minutes integer[]) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  FOR i IN 1 .. array_length(p_etats, 1) LOOP
    PERFORM public.avancer_voyage(p_trip, p_etats[i], now() - make_interval(mins => p_minutes[i]), NULL,
      CASE WHEN p_etats[i] = 'WEIGHED_OUT' THEN jsonb_build_object('brut', 42.8, 'tare', 12.0)
           ELSE '{}'::jsonb END);
  END LOOP;
END;
$$;
CREATE FUNCTION pg_temp.soumettre_fiche(p_numero text) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE v_id uuid := (SELECT id FROM public.fiches_terrain WHERE numero = p_numero);
BEGIN
  PERFORM public.terminer_saisie_fiche(v_id, 'Fiche complete');
  PERFORM public.soumettre_fiche_controle(v_id);
  PERFORM public.controler_fiche(v_id);
  RETURN (SELECT etat FROM public.fiches_terrain WHERE id = v_id);
END;
$$;

SELECT plan(53);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

-- ============================ JEU DE DONNEES ============================
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000330a01', 'Mine dec0de00 (test)', 'mine'),
  ('00000000-0000-4000-9000-000000330a02', 'Depot CBG dec0de00 (test)', 'depot');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000330e01', 'jr_shift_a', 'Shift A dec0de00', '06:00', '18:00', 330),
  ('00000000-0000-4000-9000-000000330e02', 'jr_shift_b', 'Shift B dec0de00', '18:00', '23:59', 331),
  ('00000000-0000-4000-9000-000000330e03', 'jr_shift_c', 'Shift C dec0de00 (traversant)', '00:00', '06:00', 332);
-- 20 bennes, 2 chargeuses, 1 pelle, 1 citerne (identifiants : dernier segment = 000000330b01 etc.).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id)
SELECT ('00000000-0000-4000-9000-' || '000000330b' || lpad(g::text, 2, '0'))::uuid,
       'DEC0-' || lpad(g::text, 2, '0'), 'Benne dec0de00', 40, 'tipper', 'active',
       '00000000-0000-4000-9000-000000330a01'
  FROM generate_series(1, 20) g;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id)
SELECT ('00000000-0000-4000-9000-' || '000000330c' || lpad(g::text, 2, '0'))::uuid,
       'DEC0-L' || lpad(g::text, 2, '0'), 'Chargeuse dec0de00', 0, 'loader', 'active',
       '00000000-0000-4000-9000-000000330a01'
  FROM generate_series(1, 2) g;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000330c03', 'DEC0-P01', 'Pelle dec0de00', 0, 'excavator', 'active', '00000000-0000-4000-9000-000000330a01'),
  ('00000000-0000-4000-9000-000000330c04', 'DEC0-CIT', 'Citerne dec0de00', 0, 'tanker', 'active', '00000000-0000-4000-9000-000000330a01');
-- 25 chauffeurs, AUCUN compte (verification 19).
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id)
SELECT ('00000000-0000-4000-9000-' || '000000330d' || lpad(g::text, 2, '0'))::uuid,
       'Chauffeur dec0de00 ' || g, 'DEC0-P' || lpad(g::text, 2, '0'), 'C', '2099-01-01', '2020-01-01',
       '00000000-0000-4000-9000-000000330a01'
  FROM generate_series(1, 25) g;
-- 8 agents : chef de poste, agent HSE, dispatcher, superviseur, peseur, pompiste, maintenance, pointeur.
INSERT INTO auth.users (id, email)
SELECT ('00000000-0000-4000-9000-' || '000000330f' || lpad(g::text, 2, '0'))::uuid,
       'agent' || g || '.jr@exemple.invalid' FROM generate_series(1, 8) g;
INSERT INTO public.profiles (id, role, full_name, status, site_id)
SELECT ('00000000-0000-4000-9000-' || '000000330f' || lpad(g::text, 2, '0'))::uuid,
       CASE g WHEN 1 THEN 'operations_manager'::user_role WHEN 2 THEN 'operations_manager'
              WHEN 3 THEN 'operations_manager' WHEN 4 THEN 'operations_manager'
              WHEN 5 THEN 'operations_manager' WHEN 6 THEN 'logistician'
              WHEN 7 THEN 'maintenance_chief' ELSE 'operations_manager' END,
       'Agent ' || g || ' dec0de00', 'active', '00000000-0000-4000-9000-000000330a01'
  FROM generate_series(1, 8) g
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT '00000000-0000-4000-9000-000000330f01'::uuid, m, 'ecriture' FROM unnest(ARRAY['trips','planning','hse']) m
UNION ALL
SELECT '00000000-0000-4000-9000-000000330f02'::uuid, m, 'ecriture' FROM unnest(ARRAY['hse','trips']) m
UNION ALL
SELECT '00000000-0000-4000-9000-000000330f03'::uuid, m, 'ecriture' FROM unnest(ARRAY['trips','planning']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
-- Objectif du shift A pour la verification 23 (tableau de bord = modules).
-- D-095 applique depuis la contre-revue du 2026-12-07 (tare_applicable filtree
-- sur ta.id) : les camions affectes ici ont une tare de reference validee.
INSERT INTO public.tare_references (vehicle_id, tare_tonnes, statut, motif, valide_par, valide_le) VALUES
  ('00000000-0000-4000-9000-000000330b01', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b02', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b03', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b04', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b05', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b06', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b07', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b08', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b09', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b10', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b11', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b12', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b13', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b14', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b15', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b16', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b17', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b18', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b19', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00'),
  ('00000000-0000-4000-9000-000000330b20', 12, 'validee', 'Tare de test (D-095)', '00000000-0000-4000-9000-000000330f01', '2000-01-01 00:00+00');
INSERT INTO public.objectifs_production (date_plan, site_id, shift_id, version, tonnes_cible)
VALUES (current_date, '00000000-0000-4000-9000-000000330a01', '00000000-0000-4000-9000-000000330e01', 1, 500);

-- ==================== ETAPE 1 : ouverture et preparation ====================
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f01');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000330e01',
  '00000000-0000-4000-9000-000000330a01')$$, 'E1 : le chef de poste ouvre le shift A');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000330e01',
  '00000000-0000-4000-9000-000000330a01'))->>'chauffeurs_en_attente')::int, 25,
  'E1/verif 4 : la preparation compte 25 chauffeurs en attente de prise de poste');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000330e01',
  '00000000-0000-4000-9000-000000330a01'))->>'camions_a_verifier')::int, 20,
  'E1/verif 4 : 20 bennes a verifier (aucun controle du jour)');
SELECT is(((public.preparer_poste(current_date, '00000000-0000-4000-9000-000000330e01',
  '00000000-0000-4000-9000-000000330a01'))->>'engins_disponibles')::int, 4,
  'E1/verif 4 : 4 engins disponibles (2 chargeuses, 1 pelle, 1 citerne)');

-- ==================== ETAPE 2 : HSEC 1, un inapte ====================
-- L'agent HSE (compte 02, droit hse) enregistre la prise de poste.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f02');
SELECT lives_ok($$SELECT public.enregistrer_prise_poste_hse(pg_temp.fiche_pp('00000000-0000-4000-9000-000000330d25',
  jsonb_build_object('decision', 'inapte', 'motif_inaptitude', 'Alcoolemie non realisee au poste')))$$,
  'E2 : chauffeur 25 inapte (alcoolemie non realisee)');

-- ==================== ETAPE 3 : HSEC 2, un camion bloque ====================
INSERT INTO public.points_controle_depart (id, libelle, categorie, bloquant, ordre, actif) VALUES
  ('00000000-0000-4000-9000-000000330f90', 'Freins dec0de00', 'freinage', true, 1, false);
INSERT INTO public.controles_depart (id, vehicle_id, effectue_le, resultat) VALUES
  ('00000000-0000-4000-9000-000000339001', '00000000-0000-4000-9000-000000330b20', now() - interval '1 hour', 'non_conforme');
INSERT INTO public.controles_depart_points (controle_id, point_id, libelle, bloquant, resultat, observation) VALUES
  ('00000000-0000-4000-9000-000000339001', '00000000-0000-4000-9000-000000330f90', 'Freins', true, 'non_conforme', 'Freins inefficaces');

-- ==================== ETAPE 4 : le Dispatch ne passe ni l'inapte ni le bloque ====================
-- Le dispatcher (compte 03) cree les voyages du shift a l'etat planifie avec
-- leurs ressources (la garde du cycle interdit la creation directe a l'etat
-- affecte), puis affecte par transition.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f03');
SELECT throws_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat)
  VALUES ('DEC0-T01', current_date, '00000000-0000-4000-9000-000000330e01',
          '00000000-0000-4000-9000-000000330b20', '00000000-0000-4000-9000-000000330d24',
          '00000000-0000-4000-9000-000000330a01', 'PLANNED')$$,
  '22023', NULL, 'E4/verif 1 : le camion bloque n''est pas affectable');
SELECT throws_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat)
  VALUES ('DEC0-T02', current_date, '00000000-0000-4000-9000-000000330e01',
          '00000000-0000-4000-9000-000000330b01', '00000000-0000-4000-9000-000000330d25',
          '00000000-0000-4000-9000-000000330a01', 'PLANNED')$$,
  '22023', 'Chauffeur inapte (prise de poste HSE) : affectation refusee ; choisir un autre chauffeur',
  'E4/verif 2 : le chauffeur inapte n''est pas affectable');
SELECT lives_ok($$INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat)
  VALUES ('00000000-0000-4000-9000-000000339601', 'DEC0-T03', current_date, '00000000-0000-4000-9000-000000330e01',
          '00000000-0000-4000-9000-000000330b01', '00000000-0000-4000-9000-000000330d01',
          '00000000-0000-4000-9000-000000330a01', '00000000-0000-4000-9000-000000330a02', 'PLANNED')$$,
  'E4 : voyage conforme planifie (benne 01, chauffeur 01)');
SELECT lives_ok($$SELECT public.avancer_voyage('00000000-0000-4000-9000-000000339601', 'ASSIGNED', now() - interval '65 minutes')$$,
  'E4 : affectation conforme acceptee (transition vers affecte)');

-- ==================== ETAPE 5 : sortie base vie ====================
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000330b01', 'sortie',
  now() - interval '1 hour')$$, 'E5 : sortie base vie pointee (scan, heure reelle)');

-- ==================== ETAPE 6 : rotation jouee par transitions ====================
SELECT lives_ok($$SELECT pg_temp.jouer('00000000-0000-4000-9000-000000339601', ARRAY['AT_LOADING'], ARRAY[55])$$,
  'E6 : arrivee au chargement');
SELECT throws_ok($$INSERT INTO public.trips (reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, etat)
  VALUES ('DEC0-T04', current_date, '00000000-0000-4000-9000-000000330e01',
          '00000000-0000-4000-9000-000000330b01', '00000000-0000-4000-9000-000000330d02',
          '00000000-0000-4000-9000-000000330a01', 'PLANNED')$$,
  '22023', 'Camion engage sur un autre voyage avec un autre chauffeur',
  'E4/verif 3 : aucune double affectation incompatible (camion engage, autre chauffeur)');
SELECT lives_ok($$SELECT pg_temp.jouer('00000000-0000-4000-9000-000000339601',
  ARRAY['LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT', 'AT_DESTINATION', 'UNLOADING'],
  ARRAY[50, 45, 42, 35, 25, 20])$$,
  'E6 : premiere rotation jouee jusqu''au dechargement');

-- ==================== ETAPE 7 : ticket CBG au dechargement, doublon refuse ====================
SELECT lives_ok($$SELECT public.rattacher_ticket_cbg('00000000-0000-4000-9000-000000339601',
  'DEC0-TICKET-0001', 42.5, 12.0, now() - interval '15 minutes')$$,
  'E7 : ticket CBG saisi au dechargement de la bonne rotation');
SELECT throws_ok($$SELECT public.rattacher_ticket_cbg('00000000-0000-4000-9000-000000339601',
  'DEC0-TICKET-0001', 42.5, 12.0, now() - interval '15 minutes')$$,
  '22023', 'Ce voyage a deja un ticket CBG : utiliser la rectification motivee',
  'E7/verif 7 : le ticket identique est refuse (doublon)');

-- ==================== ETAPE 6 (suite) : livraison puis rotation enchainee ====================
SELECT lives_ok($$SELECT pg_temp.jouer('00000000-0000-4000-9000-000000339601', ARRAY['DELIVERED'], ARRAY[12])$$,
  'E6 : premiere rotation livree');
SELECT lives_ok($$SELECT public.enchainer_voyage('00000000-0000-4000-9000-000000339601',
  '00000000-0000-4000-9000-000000330c01')$$,
  'E6 : rotation enchainee sans retour base vie');
SELECT is((SELECT count(*)::int FROM public.trips t
   WHERE t.vehicle_id = '00000000-0000-4000-9000-000000330b01'
     AND t.planned_date = current_date AND t.etat <> 'CANCELLED'), 2,
  'E6/verif 6 : deux rotations du meme camion dans le shift');

-- ==================== ETAPE 10 (jouee avant la citerne) : immobilisation ====================
-- La benne 03 tombe en panne : le chef maintenance (compte 07) la declare
-- immobilisee ; l'etape 9 la ravitaille a l'arret sur l'aire (sans derogation).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000330f06', 'fuel', 'ecriture'),
  ('00000000-0000-4000-9000-000000330f04', 'fuel', 'ecriture'),
  ('00000000-0000-4000-9000-000000330f07', 'maintenance', 'ecriture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f07');
SELECT lives_ok($$SELECT public.declarer_immobilisation('00000000-0000-4000-9000-000000330b03',
  now() - interval '30 minutes', 'panne', 'loueur', 'Panne declaree pendant le shift')$$,
  'E10 : immobilisation de la benne 03 declaree');

-- ==================== ETAPES 9 et 14 (R4) : la citerne ====================
-- La cuve fixe est etalonnee (bareme), la livraison CBG est receptionnee avec
-- jauges converties par le serveur, la citerne mobile est chargee avec
-- compteurs, stationnee dans l'aire autorisee et distribue a la benne
-- immobilisee (a l'arret) ; sur un camion en mouvement ou hors aire,
-- refusee ; la fiche est validee par une autre personne (registre), puis au
-- retour de la citerne le stock est rapproche au litre pres, ecart justifie.
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.infrastructures_site (id, site_id, code, libelle, type, statut, aire_distribution) VALUES
  ('00000000-0000-4000-9000-000000339901', '00000000-0000-4000-9000-000000330a01', 'DEC0-AIRE', 'Aire de ravitaillement autorisee', 'station_carburant', 'en_service', true);
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, vehicle_id) VALUES
  ('00000000-0000-4000-9000-000000330c90', 'DEC0-CUVE', 'Cuve fixe dec0de00', 'cuve_fixe',
   '00000000-0000-4000-9000-000000330a01', 50000, NULL),
  ('00000000-0000-4000-9000-000000330c91', 'DEC0-CITERNE', 'Citerne mobile dec0de00', 'citerne_mobile',
   '00000000-0000-4000-9000-000000330a01', 8000, '00000000-0000-4000-9000-000000330c04');
INSERT INTO public.livraisons_carburant_cbg (reference, date_livraison, site_id, volume_litres, prix_litre, devise, document_ref)
VALUES ('DEC0-LIV-CARB', current_date, '00000000-0000-4000-9000-000000330a01', 6000, 8500, 'GNF', 'CERT-DEC0-0001');
-- Ouverture des stockages par un inventaire initial (vides), valide par une autre personne.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f06');
SELECT lives_ok($$SELECT public.saisir_inventaire_carburant('00000000-0000-4000-9000-000000330c90', now() - interval '3 hours', 0, 'jauge'),
  public.saisir_inventaire_carburant('00000000-0000-4000-9000-000000330c91', now() - interval '3 hours', 0, 'jauge')$$,
  'E9 : inventaires d''ouverture de la cuve et de la citerne (vides)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f04');
SELECT is((SELECT count(public.decider_inventaire_carburant(i.id, true))::int FROM public.inventaires_carburant i
            WHERE i.stockage_id IN ('00000000-0000-4000-9000-000000330c90', '00000000-0000-4000-9000-000000330c91')), 2,
  'E9 : inventaires d''ouverture valides par une autre personne');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f06');
SELECT lives_ok($$SELECT public.definir_bareme_cuve('00000000-0000-4000-9000-000000330c90',
  '[{"hauteur_cm": 50, "volume_litres": 10000}, {"hauteur_cm": 150, "volume_litres": 30000},
    {"hauteur_cm": 250, "volume_litres": 50000}]'::jsonb)$$,
  'E9 : bareme de la cuve fixe enregistre (cuve etalonnee)');
SELECT is(public.volume_bareme('00000000-0000-4000-9000-000000330c90', 100), 20000.00,
  'E9 : lecture de jauge convertie par interpolation du bareme');
SELECT lives_ok($$SELECT public.receptionner_livraison_cbg(
  (SELECT id FROM public.livraisons_carburant_cbg WHERE reference = 'DEC0-LIV-CARB'),
  '00000000-0000-4000-9000-000000330c90', now() - interval '40 minutes', 6000, 6000, 'jauge', NULL, 80, 110)$$,
  'E9 : reception CBG avec jauges avant/apres');
SELECT is((SELECT volume_jauge_litres FROM public.receptions_carburant WHERE stockage_id = '00000000-0000-4000-9000-000000330c90'), 6000.00,
  'E9 : volume des jauges converti par le bareme (22000 - 16000)');
SELECT lives_ok($$SELECT public.transferer_carburant('00000000-0000-4000-9000-000000330c90',
  '00000000-0000-4000-9000-000000330c91', 5000, now() - interval '25 minutes', 'DEC0-CHG-1',
  NULL, 400, 5400)$$,
  'E9 : citerne chargee depuis la cuve (compteurs avant/apres)');
SELECT lives_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000330c91',
  '00000000-0000-4000-9000-000000339901', now() - interval '20 minutes')$$,
  'E9 : citerne stationnee dans l''aire de ravitaillement autorisee');
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, stockage_id, agent, etat, version)
VALUES ('DEC0-FC-CARB', 'carburant', current_date, '00000000-0000-4000-9000-000000330a01',
        '00000000-0000-4000-9000-000000330e01', '00000000-0000-4000-9000-000000330c91',
        'Pompiste dec0de00', 'a_saisir', 1);
-- La benne 05 roule (voyage joue par le cycle jusqu'au transit) pendant la distribution.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f03');
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat)
VALUES ('00000000-0000-4000-9000-000000339690', 'DEC0-T90', current_date, '00000000-0000-4000-9000-000000330e01',
        '00000000-0000-4000-9000-000000330b05', '00000000-0000-4000-9000-000000330d05',
        '00000000-0000-4000-9000-000000330a01', '00000000-0000-4000-9000-000000330a02', 'PLANNED');
SELECT pg_temp.jouer('00000000-0000-4000-9000-000000339690',
  ARRAY['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT'], ARRAY[40, 38, 36, 34, 32, 30]);
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f06');
SELECT lives_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'DEC0-FC-CARB'), 1,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000330b03',
                     'distribue_le', now() - interval '5 minutes', 'litres', 300,
                     'index_pompe_debut', 5400, 'index_pompe_fin', 5700, 'compteur_km', 125000))$$,
  'E9/verif 14 : ravitaillement de la benne immobilisee (a l''arret) sur l''aire autorisee');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'DEC0-FC-CARB'), 2,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000330b05',
                     'distribue_le', now() - interval '4 minutes', 'litres', 100, 'compteur_km', 98000))$$,
  '22023', 'Distribution refusee : camion en mouvement (voyage en transit a l''heure de la distribution)',
  'E9/verif 14 : distribution sur un camion en mouvement refusee');
-- La citerne quitte l'aire (sortie a l'heure reelle) : plus aucune distribution.
SELECT lives_ok($$SELECT public.retirer_citerne_aire('00000000-0000-4000-9000-000000330c91', now() - interval '3 minutes',
  'Depart vers le front')$$, 'E9 : sortie d''aire de la citerne a l''heure reelle');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant(
  (SELECT id FROM public.fiches_terrain WHERE numero = 'DEC0-FC-CARB'), 2,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000330b02',
                     'distribue_le', now() - interval '2 minutes', 'litres', 100, 'compteur_km', 87000))$$,
  '22023', 'Distribution hors aire autorisee : stationner la citerne dans une aire de distribution autorisee',
  'E9/verif 14 : distribution hors de l''aire autorisee refusee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f04');
SELECT lives_ok($$SELECT public.decider_mouvement_carburant(
  (SELECT id FROM public.mouvements_carburant WHERE type = 'reception' AND stockage_id = '00000000-0000-4000-9000-000000330c90'), true, 'Volumes jauges et compteur coherents')$$,
  'E14 : la reception carburant est validee par une autre personne');
SELECT lives_ok($$SELECT public.decider_mouvement_carburant(
  (SELECT id FROM public.mouvements_carburant WHERE type = 'transfert_entree' AND stockage_id = '00000000-0000-4000-9000-000000330c91'), true, 'Compteurs de la citerne coherents')$$,
  'E14 : le chargement de la citerne est valide par une autre personne');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f06');
SELECT is(pg_temp.soumettre_fiche('DEC0-FC-CARB'), 'a_controler',
  'E14 : la fiche carburant de la citerne est terminee, soumise et controlee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f04');
SELECT lives_ok($$SELECT public.valider_fiche((SELECT id FROM public.fiches_terrain WHERE numero = 'DEC0-FC-CARB'),
  'Ecarts examines : reception du destinataire confirmee oralement, benne immobilisee')$$,
  'E14 : la fiche est validee par une autre personne (distribution passee au registre)');
SELECT lives_ok($$SELECT public.decider_mouvement_carburant(
  (SELECT id FROM public.mouvements_carburant WHERE type = 'distribution' AND reference_piece = 'DEC0-FC-CARB-01'), true,
  'Distribution de la fiche validee : sortie de la citerne confirmee')$$,
  'E14 : la sortie de stock de la distribution est validee au registre par une autre personne');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f06');
SELECT lives_ok($$SELECT public.saisir_inventaire_carburant('00000000-0000-4000-9000-000000330c91',
  now(), 4697, 'jauge', 'Retour de la citerne : 3 litres de differentiel constates au jaugeage')$$,
  'E14 : inventaire de retour de la citerne (mesure physique)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f04');
SELECT lives_ok($$SELECT public.decider_inventaire_carburant(
  (SELECT id FROM public.inventaires_carburant WHERE stockage_id = '00000000-0000-4000-9000-000000330c91'
    ORDER BY date_mesure DESC LIMIT 1), true,
  'Ecart de 3 litres justifie par le differentiel de jaugeage constate au retour')$$,
  'E14 : l''ecart d''inventaire est justifie et valide par une autre personne');
SELECT is(public.solde_stockage_carburant('00000000-0000-4000-9000-000000330c91'), 4697::numeric,
  'E14/verif 13 : le stock de la citerne est rapproche au litre pres (5000 charges - 300 distribues - 3 d''ecart)');

-- ==================== ETAPE 10 (verification) : jamais annoncee disponible ====================
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f03');
SELECT is((SELECT count(*)::int FROM jsonb_array_elements((public.ressources_dispatch(current_date,
           '00000000-0000-4000-9000-000000330a01', '00000000-0000-4000-9000-000000330e01')->>'camions')::jsonb) c
           WHERE c->>'id' = '00000000-0000-4000-9000-000000330b03' AND c->>'etat' = 'immobilise'), 1,
  'E10 : le camion immobilise est montre immobilise au Dispatch (jamais disponible)');

-- ==================== ETAPE 11 : retours pointes, non revenu en exception ====================
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000330b01', 'retour', now() - interval '2 minutes')$$,
  'E11 : retour base vie pointe pour la benne 01');
SELECT lives_ok($$SELECT public.pointer_base_vie('00000000-0000-4000-9000-000000330b04', 'sortie',
  now() - interval '3 hours')$$, 'E11 : benne 04 sortie sans retour');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330f01');
SELECT is(((public.cloturer_shift((SELECT id FROM public.postes WHERE date_poste = current_date
             AND shift_id = '00000000-0000-4000-9000-000000330e01' AND site_id = '00000000-0000-4000-9000-000000330a01'),
  'Passation dec0de00 : benne 04 non revenue, benne 20 bloquee HSE, chauffeur 25 inapte', NULL,
  'Voyage enchaine du shift reporte au shift B'))->>'camions_non_revenus')::int, 1,
  'E11 : la cloture compte un camion non revenu');
SELECT is((SELECT attribue_a FROM public.exceptions_poste WHERE categorie = 'non_retour' LIMIT 1),
  '00000000-0000-4000-9000-000000330f01'::uuid,
  'E11/verif 5 : la benne non revenue reste en exception attribuee, jamais declaree revenue');
SELECT is((public.etat_operationnel_calcule('00000000-0000-4000-9000-000000330b04')).etat, 'sorti_base_vie',
  'E11/verif 5 : la benne 04 reste sorti_base_vie apres la cloture');

-- ==================== ETAPE 12 : passation au B puis C ====================
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date, '00000000-0000-4000-9000-000000330e02',
  '00000000-0000-4000-9000-000000330a01')$$, 'E12 : passation au shift B (consignes de A reprises)');
SELECT is((SELECT count(*)::int FROM public.exceptions_poste e
   WHERE e.statut = 'reprise' AND e.categorie = 'non_retour'
     AND EXISTS (SELECT 1 FROM public.postes p WHERE p.id = e.reprise_dans_poste
             AND p.shift_id = '00000000-0000-4000-9000-000000330e02')), 1,
  'E12 : l''exception ouverte suit le shift B (reprise structuree)');
SELECT lives_ok($$SELECT public.ouvrir_poste(current_date + 1, '00000000-0000-4000-9000-000000330e03',
  '00000000-0000-4000-9000-000000330a01')$$, 'E12 : le shift C traverse minuit (poste du lendemain ouvert)');

-- ==================== VERIFICATIONS transverses ====================
SELECT is((SELECT count(*)::int FROM public.drivers d
   WHERE d.site_id = '00000000-0000-4000-9000-000000330a01'
     AND EXISTS (SELECT 1 FROM public.profiles p WHERE p.id = d.id)), 0,
  'verif 19 : aucun chauffeur du jeu n''a besoin d''un compte');
SELECT lives_ok($$SELECT public.statut_depuis_etat('AT_LOADING')$$,
  'verif 22 : les anciennes fonctions du cycle restent compatibles');
SELECT is((SELECT o.tonnes_livrees FROM public.v_realisation_objectifs o
   WHERE o.date_plan = current_date AND o.site_id = '00000000-0000-4000-9000-000000330a01'
     AND o.shift_id = '00000000-0000-4000-9000-000000330e01' LIMIT 1), 30.50,
  'verif 23 : le tableau de bord affiche le meme tonnage que les modules (30,5 t livrees)');

-- verif 21 : RLS — un compte sans droit ne lit ni postes ni detail HSE.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000330d01');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.postes), 0, 'verif 21 : sans droit, aucun poste lisible');
SELECT is((SELECT count(*)::int FROM public.hse_prises_poste), 0, 'verif 21/16 : sans droit hse, aucun detail HSE');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
