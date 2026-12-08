-- Tests R4 du recentrage (kit 06 etape 9, kit 07, D-280 ; migration
-- 20270120100000_r4_distribution_aires) : distribution par la citerne mobile.
-- La citerne doit etre stationnee dans une aire de distribution autorisee et
-- en service a l'heure de la distribution (sortie d'aire tracee) ; un camion a
-- l'arret, meme immobilise, est servi ; un camion en mouvement est refuse,
-- meme avec derogation ; un camion charge (ou bloque HSE) est refuse sauf
-- derogation HSE ACCORDEE au prealable par un compte habilite hse autre que
-- le saisisseur ; gardes portees par la table (toute saisie) ; plein direct
-- depuis une citerne refuse ; revenu admis et manque a gagner sur le contrat
-- client. Jeu isole ; fuseau UTC ; tout est annule.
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
CREATE FUNCTION pg_temp.jouer(p_trip uuid, p_etats text[], p_minutes integer[]) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  FOR i IN 1 .. array_length(p_etats, 1) LOOP
    PERFORM public.avancer_voyage(p_trip, p_etats[i], now() - make_interval(mins => p_minutes[i]), NULL,
      CASE WHEN p_etats[i] = 'WEIGHED_OUT' THEN jsonb_build_object('brut', 42.0, 'tare', 12.0)
           ELSE '{}'::jsonb END);
  END LOOP;
END;
$$;

SELECT plan(45);

SELECT pg_temp.se_connecter(NULL);
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'controle_depart_exige';
UPDATE public.settings SET value = jsonb_set(value, '{value}', '"false"') WHERE key = 'pneu_blocage_affectation_actif';
DELETE FROM public.settings WHERE key = 'prise_poste_hse_exigee';
UPDATE public.points_controle_depart SET actif = false;
DELETE FROM public.habilitations_requises;

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-9000-000000332a01', 'Site R4 distribution (test)', 'mine'),
  ('00000000-0000-4000-9000-000000332a02', 'Depot R4 distribution (test)', 'depot');
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-9000-000000332e01', 'test_r4_dist', 'Shift dist R4', '06:00', '18:00', 332);
INSERT INTO public.infrastructures_site (id, site_id, code, libelle, type, statut, aire_distribution) VALUES
  ('00000000-0000-4000-9000-000000332901', '00000000-0000-4000-9000-000000332a01', 'AIRE-DIST', 'Aire de distribution R4', 'station_carburant', 'en_service', true),
  ('00000000-0000-4000-9000-000000332902', '00000000-0000-4000-9000-000000332a01', 'AIRE-HS', 'Aire hors service R4', 'station_carburant', 'suspendue', true),
  ('00000000-0000-4000-9000-000000332903', '00000000-0000-4000-9000-000000332a01', 'AIRE-DIST2', 'Deuxieme aire R4', 'station_carburant', 'en_service', true);
-- b01 a l'arret, b02 immobilisee (panne), b03 tanker de la citerne, b04 et b06
-- chargees (voyage LOADED), b05 en mouvement (voyage IN_TRANSIT).
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id)
SELECT ('00000000-0000-4000-9000-000000332b0' || g)::uuid, 'TEST-D4-B0' || g,
       CASE WHEN g = 3 THEN 'Citerne dist R4' ELSE 'Test' END, CASE WHEN g = 3 THEN 0 ELSE 40 END,
       CASE WHEN g = 3 THEN 'tanker' ELSE 'tipper' END, 'active', '00000000-0000-4000-9000-000000332a01'
  FROM generate_series(1, 6) g;
INSERT INTO public.stockages_carburant (id, code, libelle, type, site_id, capacite_litres, vehicle_id) VALUES
  ('00000000-0000-4000-9000-000000332c01', 'TEST-D4-CIT', 'Citerne mobile dist R4', 'citerne_mobile',
   '00000000-0000-4000-9000-000000332a01', 8000, '00000000-0000-4000-9000-000000332b03');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'fuel.d4@exemple.invalid'),
  ('00000000-0000-4000-9000-000000332d02', 'hse.d4@exemple.invalid'),
  ('00000000-0000-4000-9000-000000332d03', 'fuelhse.d4@exemple.invalid'),
  ('00000000-0000-4000-9000-000000332d04', 'dispatch.d4@exemple.invalid'),
  ('00000000-0000-4000-9000-000000332d05', 'comptable.d4@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'logistician', 'Pompiste R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332d02', 'operations_manager', 'Agent HSE R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332d03', 'operations_manager', 'Pompiste et HSE R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01'),
  ('00000000-0000-4000-9000-000000332d04', 'operations_manager', 'Dispatcher R4 (test)', 'active', '00000000-0000-4000-9000-000000332a01'),
  -- Comptable global ; le rapprochement d'essai porte aussi son site de depart (perimetre reconciliation_site_permise).
  ('00000000-0000-4000-9000-000000332d05', 'accountant', 'Comptable R4 (test)', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-9000-000000332d01', 'fuel', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d01', 'hse', 'aucun'),
  ('00000000-0000-4000-9000-000000332d02', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d03', 'fuel', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d03', 'hse', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d04', 'trips', 'ecriture'),
  ('00000000-0000-4000-9000-000000332d05', 'trips', 'lecture'),
  ('00000000-0000-4000-9000-000000332d05', 'invoices', 'lecture'),
  ('00000000-0000-4000-9000-000000332d05', 'contracts', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.immobilisations (vehicle_id, debut, cause, imputation, description, statut, declare_par) VALUES
  ('00000000-0000-4000-9000-000000332b02', now() - interval '2 hours', 'panne', 'loueur',
   'Immobilisation de test distribution', 'ouverte', '00000000-0000-4000-9000-000000332d01');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id)
SELECT ('00000000-0000-4000-9000-000000332f0' || g)::uuid, 'Chauffeur R4 dist ' || g, 'TEST-D4-P' || g, 'C',
       '2099-01-01', '2020-01-01', '00000000-0000-4000-9000-000000332a01'
  FROM generate_series(1, 3) g;
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, driver_id, departure_site_id, arrival_site_id, etat)
SELECT ('00000000-0000-4000-9000-00000033260' || g)::uuid, 'TEST-D4-T' || g, current_date,
       '00000000-0000-4000-9000-000000332e01', ('00000000-0000-4000-9000-000000332b0' || (g + 3))::uuid,
       ('00000000-0000-4000-9000-000000332f0' || g)::uuid,
       '00000000-0000-4000-9000-000000332a01', '00000000-0000-4000-9000-000000332a02', 'PLANNED'
  FROM generate_series(1, 3) g;

-- Fiche carburant saisissable du quart (distribution par la citerne).
INSERT INTO public.fiches_terrain (numero, type, date_fiche, site_id, shift_id, stockage_id, agent, etat, version)
VALUES ('TEST-D4-FC-1', 'carburant', current_date, '00000000-0000-4000-9000-000000332a01',
        '00000000-0000-4000-9000-000000332e01', '00000000-0000-4000-9000-000000332c01',
        'Pompiste R4', 'a_saisir', 1);
CREATE FUNCTION pg_temp.ligne(p_rang integer, p_vehicule text, p_minutes integer, p_litres numeric) RETURNS uuid
LANGUAGE sql AS $$
  SELECT public.saisir_ligne_carburant((SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), p_rang,
    jsonb_build_object('vehicle_id', p_vehicule, 'distribue_le', now() - make_interval(mins => p_minutes),
                       'litres', p_litres, 'compteur_km', 50000 + p_rang));
$$;

-- 0. Les voyages sont joues par le cycle (journal des voyages) : b04 et b06
--    chargees, b05 partie en transit.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d04');
SELECT lives_ok($$SELECT pg_temp.jouer('00000000-0000-4000-9000-000000332601',
  ARRAY['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED'], ARRAY[60, 55, 50, 45]),
  pg_temp.jouer('00000000-0000-4000-9000-000000332603',
  ARRAY['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED'], ARRAY[60, 55, 50, 45]),
  pg_temp.jouer('00000000-0000-4000-9000-000000332602',
  ARRAY['ASSIGNED', 'AT_LOADING', 'LOADING', 'LOADED', 'WEIGHED_OUT', 'IN_TRANSIT'], ARRAY[60, 55, 50, 45, 42, 35])$$,
  'voyages joues par le cycle : deux bennes chargees, une en transit');

-- 1. Stationner hors d'une aire en service : refuse ; dans l'aire : accepte ;
--    re-scan dans la meme aire : sans effet ; heure anterieure : refusee.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332902', now() - interval '1 hour')$$,
  '22023', NULL, 'stationnement dans une aire hors service : refuse');
SELECT lives_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332901', now() - interval '1 hour')$$,
  'citerne stationnee dans l''aire de distribution autorisee');
SELECT is((SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332901', now() - interval '20 minutes')
            = (SELECT id FROM public.positions_citerne WHERE stockage_id = '00000000-0000-4000-9000-000000332c01'
                AND jusqu_a IS NULL))
          AND (SELECT count(*) FROM public.positions_citerne WHERE stockage_id = '00000000-0000-4000-9000-000000332c01') = 1,
  true, 're-scan dans la meme aire : la position ouverte est conservee (aucune position fermee a tort)');
SELECT throws_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332903', now() - interval '2 hours')$$,
  '22023', 'Stationnement anterieur a la derniere position connue de la citerne : saisir l''heure reelle',
  'stationnement date avant la position connue : refuse');

-- 2. Camion a l'arret dans l'aire : servi ; avant le stationnement : refuse ; l'aire est gardee sur la ligne.
SELECT lives_ok($$SELECT pg_temp.ligne(1, '00000000-0000-4000-9000-000000332b01', 10, 120)$$,
  'distribution a un camion a l''arret dans l''aire autorisee : acceptee');
SELECT is((SELECT l.aire_id FROM public.fiches_carburant_lignes l JOIN public.fiches_terrain f ON f.id = l.fiche_id
            WHERE f.numero = 'TEST-D4-FC-1' AND l.rang = 1),
  '00000000-0000-4000-9000-000000332901'::uuid, 'la ligne garde l''aire de la distribution');
SELECT throws_ok($$SELECT pg_temp.ligne(9, '00000000-0000-4000-9000-000000332b01', 90, 50)$$,
  '22023', 'Distribution hors aire autorisee : stationner la citerne dans une aire de distribution autorisee',
  'distribution datee d''avant le stationnement : refusee (aire a l''heure de la distribution)');

-- 3. Kit 06 etape 9 : benne immobilisee (en panne, a l'arret) servie sans derogation.
SELECT lives_ok($$SELECT pg_temp.ligne(2, '00000000-0000-4000-9000-000000332b02', 10, 80)$$,
  'benne immobilisee sur l''aire : ravitaillee sans derogation');
SELECT is((SELECT coalesce(l.derogation_hse_par::text, 'sans derogation') FROM public.fiches_carburant_lignes l
             JOIN public.fiches_terrain f ON f.id = l.fiche_id WHERE f.numero = 'TEST-D4-FC-1' AND l.rang = 2),
  'sans derogation', 'aucune derogation portee par la ligne d''un camion a l''arret');

-- 4. Camion charge sans derogation : refuse ; le pompiste (sans droit hse)
--    n'accorde pas ; la simple mention d'un agent HSE ne suffit pas.
SELECT throws_ok($$SELECT pg_temp.ligne(3, '00000000-0000-4000-9000-000000332b04', 10, 80)$$,
  '22023', 'Distribution refusee : camion charge ou bloque HSE ; derogation HSE requise (accordee par un compte habilite hse autre que le saisisseur ou l''auteur de la correction, pour cet engin et cette heure)',
  'camion charge sans derogation : refuse');
SELECT throws_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b04',
  'Le pompiste ne decide pas de la HSE')$$,
  '42501', NULL, 'derogation accordee par un compte sans droit hse : refusee');
SELECT throws_ok($$SELECT public.saisir_ligne_carburant((SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 3,
  jsonb_build_object('vehicle_id', '00000000-0000-4000-9000-000000332b04', 'distribue_le', now() - interval '10 minutes',
                     'litres', 80, 'compteur_km', 50003,
                     'derogation_hse_par', '00000000-0000-4000-9000-000000332d02',
                     'derogation_hse_motif', 'Mention sans derogation accordee'))$$,
  '22023', NULL, 'mention d''un agent HSE sans derogation accordee : refusee');

-- 5. L'agent HSE accorde la derogation (motif requis, 12 h au plus) ; la
--    distribution passe et la ligne la porte ; hors fenetre : refusee.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d02');
SELECT throws_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b04', ' ')$$,
  '22023', NULL, 'derogation sans motif : refusee');
SELECT throws_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b04',
  'Fenetre trop longue', now(), now() + interval '13 hours')$$,
  '22023', NULL, 'derogation de plus de 12 h : refusee');
SELECT lives_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b04',
  'Benne chargee bloquee par la file : plein autorise, moteur coupe, bras en securite',
  now() - interval '30 minutes', now() + interval '30 minutes')$$,
  'derogation accordee par l''agent HSE');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT lives_ok($$SELECT pg_temp.ligne(3, '00000000-0000-4000-9000-000000332b04', 10, 80)$$,
  'camion charge avec derogation HSE accordee : distribution acceptee');
SELECT is((SELECT l.derogation_hse_par::text || ' ' || (l.derogation_id IS NOT NULL)::text
             FROM public.fiches_carburant_lignes l JOIN public.fiches_terrain f ON f.id = l.fiche_id
            WHERE f.numero = 'TEST-D4-FC-1' AND l.rang = 3),
  '00000000-0000-4000-9000-000000332d02 true', 'la ligne porte la derogation et son auteur HSE');
SELECT throws_ok($$SELECT pg_temp.ligne(4, '00000000-0000-4000-9000-000000332b04', 45, 50)$$,
  '22023', NULL, 'distribution hors de la fenetre de la derogation : refusee');

-- 6. Camion en mouvement : refuse, meme avec une derogation accordee.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d02');
SELECT lives_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b05',
  'Derogation sans effet sur un camion qui roule', now() - interval '30 minutes')$$,
  'derogation accordee pour le camion en transit');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT pg_temp.ligne(4, '00000000-0000-4000-9000-000000332b05', 10, 60)$$,
  '22023', 'Distribution refusee : camion en mouvement (voyage en transit a l''heure de la distribution)',
  'camion en mouvement : refuse meme avec derogation');

-- 7. Auto-derogation : le saisisseur habilite hse ne se derogue pas lui-meme.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d03');
SELECT lives_ok($$SELECT public.accorder_derogation_distribution_hse('00000000-0000-4000-9000-000000332b06',
  'Auto-derogation (doit rester sans effet pour son auteur)', now() - interval '30 minutes')$$,
  'derogation accordee par le compte pompiste et HSE');
SELECT throws_ok($$SELECT pg_temp.ligne(5, '00000000-0000-4000-9000-000000332b06', 10, 60)$$,
  '22023', NULL, 'auto-derogation : le saisisseur auteur de la derogation est refuse');

-- 7 bis. Contre-revue du 2026-12-07 (constat 4) : l'auteur de la derogation ne
--     reporte pas, par correction, la ligne d'un autre saisisseur sur le camion
--     beneficiaire ; un tiers le peut (temoin), puis remet la ligne en etat.
SELECT throws_ok($$UPDATE public.fiches_carburant_lignes SET vehicle_id = '00000000-0000-4000-9000-000000332b06',
    modifie_par = '00000000-0000-4000-9000-000000332d03'
  WHERE fiche_id = (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1') AND rang = 1$$,
  '22023', 'Distribution refusee : camion charge ou bloque HSE ; derogation HSE requise (accordee par un compte habilite hse autre que le saisisseur ou l''auteur de la correction, pour cet engin et cette heure)',
  'auto-derogation par correction d''une ligne d''un autre saisisseur : refusee');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d04');
SELECT lives_ok($$UPDATE public.fiches_carburant_lignes SET vehicle_id = '00000000-0000-4000-9000-000000332b06',
    modifie_par = '00000000-0000-4000-9000-000000332d04'
  WHERE fiche_id = (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1') AND rang = 1$$,
  'temoin : la meme correction par un tiers est couverte par la derogation');
SELECT lives_ok($$UPDATE public.fiches_carburant_lignes SET vehicle_id = '00000000-0000-4000-9000-000000332b01',
    modifie_par = '00000000-0000-4000-9000-000000332d04'
  WHERE fiche_id = (SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1') AND rang = 1$$,
  'temoin remis en etat (camion a l''arret, sans derogation)');

-- 7 ter. Contre-revue (constat 9) : la position en cours ne se ferme pas avant
--     une distribution deja saisie dans son aire.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332903', now() - interval '15 minutes')$$,
  '22023', 'Stationnement anterieur a une distribution deja saisie dans l''aire precedente : saisir l''heure reelle',
  'stationnement antidate avant une distribution deja saisie dans l''aire en cours : refuse');

-- 8. Derogation annulee : plus aucun effet.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d02');
SELECT lives_ok($$SELECT public.annuler_derogation_distribution_hse(
  (SELECT id FROM public.derogations_distribution_hse WHERE vehicle_id = '00000000-0000-4000-9000-000000332b04'),
  'File debloquee, plein inutile')$$, 'derogation annulee (jamais supprimee)');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT pg_temp.ligne(6, '00000000-0000-4000-9000-000000332b04', 5, 40)$$,
  '22023', NULL, 'derogation annulee : distribution refusee');

-- 9. Garde portee par la table : une ligne ecrite hors fonction (autre saisie) est jugee pareil.
SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$INSERT INTO public.fiches_carburant_lignes (fiche_id, rang, vehicle_id, stockage_id, distribue_le,
    litres, compteur_km, origine)
  VALUES ((SELECT id FROM public.fiches_terrain WHERE numero = 'TEST-D4-FC-1'), 7,
          '00000000-0000-4000-9000-000000332b05', '00000000-0000-4000-9000-000000332c01', now() - interval '5 minutes',
          30, 50007, 'cycle')$$,
  '22023', 'Distribution refusee : camion en mouvement (voyage en transit a l''heure de la distribution)',
  'garde de table : camion en mouvement refuse quelle que soit la saisie');

-- 10. Plein direct depuis la citerne mobile : refuse (declencheur differe rendu immediat).
SET CONSTRAINTS public.mouvements_carburant_citerne_par_fiche IMMEDIATE;
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT throws_ok($$SELECT public.saisir_plein('00000000-0000-4000-9000-000000332b01', current_date, 40, NULL, 50100,
  '00000000-0000-4000-9000-000000332c01', 'Plein direct')$$,
  '22023', 'Distribution depuis une citerne mobile : par une ligne de fiche carburant (aire autorisee, gardes HSE), jamais par un plein direct',
  'plein direct depuis la citerne mobile : refuse');

-- 11. Citerne sortie de l'aire a l'heure reelle : la distribution suivante est refusee.
SELECT lives_ok($$SELECT public.retirer_citerne_aire('00000000-0000-4000-9000-000000332c01', now() - interval '2 minutes',
  'Depart vers le front de taille')$$, 'sortie d''aire de la citerne enregistree a l''heure reelle');
SELECT throws_ok($$SELECT pg_temp.ligne(8, '00000000-0000-4000-9000-000000332b01', 1, 60)$$,
  '22023', 'Distribution hors aire autorisee : stationner la citerne dans une aire de distribution autorisee',
  'distribution apres sortie de l''aire : refusee');

-- 11 bis. Revue du 2026-12-07 : autoriser ou retirer une aire de distribution
--     releve de l'HSE (pas du seul droit carburant) ; aire en service
--     seulement ; motif journalise ; retrait refuse si une citerne y stationne.
SELECT throws_ok($$SELECT public.definir_aire_distribution('00000000-0000-4000-9000-000000332903', false, 'Le pompiste ne decide pas')$$,
  '42501', NULL, 'aire de distribution : le droit carburant seul ne suffit pas');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d02');
SELECT lives_ok($$SELECT public.definir_aire_distribution('00000000-0000-4000-9000-000000332901', false, 'Bac de retention fissure')$$,
  'HSE : autorisation retiree (aucune citerne stationnee dans l''aire)');
SELECT is((SELECT NOT aire_distribution FROM public.infrastructures_site WHERE id = '00000000-0000-4000-9000-000000332901')
          AND EXISTS (SELECT 1 FROM public.infrastructures_site_versions v WHERE v.infrastructure_id = '00000000-0000-4000-9000-000000332901'
                       AND v.motif = 'Aire de distribution retiree : Bac de retention fissure'),
  true, 'retrait applique et journalise dans les versions de la zone avec son motif');
SELECT throws_ok($$SELECT public.definir_aire_distribution('00000000-0000-4000-9000-000000332902', true, 'Aire suspendue')$$,
  '22023', NULL, 'une aire suspendue ne s''autorise pas pour la distribution');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d01');
SELECT lives_ok($$SELECT public.stationner_citerne('00000000-0000-4000-9000-000000332c01',
  '00000000-0000-4000-9000-000000332903', now() - interval '1 minute')$$, 'citerne stationnee dans la deuxieme aire');
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d02');
SELECT throws_ok($$SELECT public.definir_aire_distribution('00000000-0000-4000-9000-000000332903', false, 'Retrait pendant le stationnement')$$,
  '22023', NULL, 'retrait refuse tant qu''une citerne est stationnee dans l''aire');

-- 12. RLS : positions et derogations lisibles avec le droit fuel ou hse seulement.
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332f01');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.positions_citerne), 0,
  'sans droit fuel : aucune position de citerne lisible');
SELECT is((SELECT count(*)::int FROM public.derogations_distribution_hse), 0,
  'sans droit fuel ni hse : aucune derogation lisible');
RESET ROLE;

-- 13. Revenu admis et manque a gagner : contrat CLIENT, tarif de l'engin puis
--     general, devise du contrat (annee 2001, vide en production).
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-9000-0000003320c1', 'TEST-R4-CLIENT', 'Transport R4', 'client', 'CBG', 'GNF', '2001-01-01', 'actif', 30),
  ('00000000-0000-4000-9000-0000003320c2', 'TEST-R4-LOC', 'Location R4', 'location', 'Loueur', 'USD', '2001-01-01', 'actif', 30);
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-9000-0000003320e1', '00000000-0000-4000-9000-0000003320c1', 0, 'Initial', '2001-01-01'),
  ('00000000-0000-4000-9000-0000003320e2', '00000000-0000-4000-9000-0000003320c2', 0, 'Initial', '2001-01-01');
INSERT INTO public.contrat_tarifs (version_id, libelle, unite, prix, engin, ordre) VALUES
  ('00000000-0000-4000-9000-0000003320e1', 'Transport general', 'tonne', 100, NULL, 1),
  ('00000000-0000-4000-9000-0000003320e1', 'Transport benne 02', 'tonne', 150, '00000000-0000-4000-9000-000000332b02', 2),
  ('00000000-0000-4000-9000-0000003320e2', 'Location (ne doit jamais valoriser le revenu)', 'tonne', 999, NULL, 1);
UPDATE public.vehicles SET contrat_id = '00000000-0000-4000-9000-0000003320c2'
 WHERE id IN ('00000000-0000-4000-9000-000000332b01', '00000000-0000-4000-9000-000000332b02');
INSERT INTO public.trips (id, reference, planned_date, shift_id, vehicle_id, departure_site_id, etat)
SELECT ('00000000-0000-4000-9000-00000033271' || g)::uuid, 'TEST-R4-V' || g, '2001-03-05',
       '00000000-0000-4000-9000-000000332e01',
       CASE WHEN g = 2 THEN '00000000-0000-4000-9000-000000332b02' ELSE '00000000-0000-4000-9000-000000332b01' END::uuid,
       '00000000-0000-4000-9000-000000332a01', 'DELIVERED'
  FROM generate_series(1, 4) g;
INSERT INTO public.tickets_pesee_cbg (trip_id, site_id, ticket, brut, tare, mesure_le, origine)
SELECT ('00000000-0000-4000-9000-00000033271' || g)::uuid, '00000000-0000-4000-9000-000000332a01',
       'TEST-R4-TK' || g, 42, 12, '2001-03-05 10:00+00', 'reception'
  FROM generate_series(1, 4) g;
INSERT INTO public.reconciliations (id, contrat_id, periode_debut, periode_fin, base_tonnage, tolerance_ecart_pct, statut, site_depart_id,
  tonnage_facturable, voyages_facturables) VALUES
  ('00000000-0000-4000-9000-0000003320d1', '00000000-0000-4000-9000-0000003320c1', '2001-03-01', '2001-03-31', 'recu', 2,
   'ouverte', '00000000-0000-4000-9000-000000332a01', 58, 2);
INSERT INTO public.reconciliation_lignes (reconciliation_id, trip_id, reference, date_voyage, vehicle_id, tonnage_base,
  decision, motif_decision) VALUES
  ('00000000-0000-4000-9000-0000003320d1', '00000000-0000-4000-9000-000000332711', 'TEST-R4-V1', '2001-03-05',
   '00000000-0000-4000-9000-000000332b01', 30, 'facturable', 'Conforme'),
  ('00000000-0000-4000-9000-0000003320d1', '00000000-0000-4000-9000-000000332712', 'TEST-R4-V2', '2001-03-05',
   '00000000-0000-4000-9000-000000332b02', 28, 'facturable', 'Tonnage retenu a 28 t'),
  ('00000000-0000-4000-9000-0000003320d1', '00000000-0000-4000-9000-000000332713', 'TEST-R4-V3', '2001-03-05',
   '00000000-0000-4000-9000-000000332b01', 30, 'exclue', 'Ticket illisible');
SELECT is((SELECT devise || ' ' || voyages || ' ' || voyages_admis || ' ' || revenu_admis
             FROM public.v_revenu_admis WHERE site_id = '00000000-0000-4000-9000-000000332a01' AND jour = '2001-03-05'),
  'GNF 4 2 7200.00',
  'revenu admis = 30 t x 100 (tarif general) + 28 t x 150 (tarif de la benne 02), contrat client, devise GNF');
SELECT is((SELECT string_agg(reference || ':' || motif || ':' || manque_a_gagner, ' ' ORDER BY reference)
             FROM public.v_manque_a_gagner WHERE jour = '2001-03-05'),
  'TEST-R4-V2:ecart_tonnage:300.00 TEST-R4-V3:exclu:3000.00 TEST-R4-V4:non_rapproche:3000.00',
  'manque a gagner par motif : ecart de tonnage, exclusion, voyage non rapproche (potentiel en attente)');
INSERT INTO public.contrats (id, reference, intitule, nature, contrepartie, devise, date_debut, statut, delai_paiement_jours) VALUES
  ('00000000-0000-4000-9000-0000003320c3', 'TEST-R4-CLIENT2', 'Transport R4 bis', 'client', 'CBG', 'GNF', '2001-01-01', 'actif', 30);
INSERT INTO public.contrat_versions (id, contrat_id, numero, intitule, date_effet) VALUES
  ('00000000-0000-4000-9000-0000003320e3', '00000000-0000-4000-9000-0000003320c3', 0, 'Initial', '2001-01-01');
SELECT is((SELECT coalesce(manque_a_gagner::text, 'sans tarif') FROM public.v_manque_a_gagner WHERE reference = 'TEST-R4-V4'),
  'sans tarif', 'voyage non rapproche avec deux contrats clients possibles : aucun tarif choisi arbitrairement');
-- Contre-revue (constat 6) : sans lecture du module contrats, le prix est
-- « non lisible », jamais compte « sans tarif ».
SELECT pg_temp.se_connecter('00000000-0000-4000-9000-000000332d05');
SET LOCAL ROLE authenticated;
SELECT is((SELECT tarif_lisible::text || ' ' || voyages_admis || ' ' || voyages_admis_sans_tarif || ' '
                  || voyages_admis_tarif_non_lisible || ' ' || coalesce(revenu_admis::text, 'vide')
             FROM public.v_revenu_admis WHERE site_id = '00000000-0000-4000-9000-000000332a01' AND jour = '2001-03-05'),
  'false 2 0 2 vide', 'comptable sans le module contrats : 2 voyages admis au tarif non lisible, aucun « sans tarif », aucun montant');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
