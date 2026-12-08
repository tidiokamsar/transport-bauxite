-- Tests (D-216) : declarations techniques detaillees et leur routage
-- (migration 20261230100000_declarations_techniques). Catalogue, compatibilite
-- des types existants, declaration par la tablette et par un compte,
-- liste blanche hors ligne, routage vers les roles decides par le proprietaire
-- (dossier et notifications), aucune ecriture metier automatique, droits et
-- perimetre. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;
-- R6 (D-283) : ce test couvre le parcours de la tablette camion, retire par
-- defaut ; il le rouvre pour sa seule transaction (retour arriere par reglage).
INSERT INTO public.settings (key, value) VALUES ('tablette_mode_camion_actif', '{"value": "true"}')
ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

SELECT plan(38);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
CREATE FUNCTION pg_temp.tablette(p_jeton text) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true),
         set_config('request.headers', CASE WHEN p_jeton IS NULL THEN '{}' ELSE json_build_object('x-sigtb-jeton', p_jeton)::text END, true);
$$;
-- Comptes de test notifies pour un evenement, par role.
CREATE FUNCTION pg_temp.notifies(p_evenement text) RETURNS text[]
LANGUAGE sql AS $$
  SELECT coalesce(array_agg(DISTINCT pr.role::text ORDER BY pr.role::text), '{}')
    FROM public.dossiers_controle d
    JOIN public.notifications n ON n.reference_type = 'dossier_controle' AND n.reference_id = d.id
    JOIN public.profiles pr ON pr.id = n.user_id
   WHERE d.evenement_id = p_evenement::uuid AND pr.full_name LIKE '% D216';
$$;
-- Destinataires de la regle appliquee a un type.
CREATE FUNCTION pg_temp.roles_regle(p_type text) RETURNS text[]
LANGUAGE sql AS $$
  SELECT ARRAY(SELECT x FROM unnest((public.regle_controle_pour('evenement', p_type, 'chauffeur', NULL, NULL)).roles_destinataires) x ORDER BY x);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.tablette(text) TO anon;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d216-000000000001', 'chauffeur.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000002', 'exploitation.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000003', 'maintenance.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000004', 'parc.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000005', 'direction.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000006', 'hors.perimetre.d216@exemple.invalid'),
  ('00000000-0000-4000-d216-000000000007', 'sans.droit.d216@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d216-0000000000a1', 'Mine D216', 'mine'),
  ('00000000-0000-4000-d216-0000000000a2', 'Autre site D216', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d216-000000000001', 'driver', 'Chauffeur D216', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-000000000002', 'operations_manager', 'Exploitation D216', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-000000000003', 'maintenance_chief', 'Maintenance D216', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-000000000004', 'fleet_manager', 'Parc D216', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-000000000005', 'director', 'Direction D216', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-000000000006', 'operations_manager', 'Hors perimetre D216', 'active', '00000000-0000-4000-d216-0000000000a2'),
  ('00000000-0000-4000-d216-000000000007', 'driver', 'Sans droit D216', 'active', '00000000-0000-4000-d216-0000000000a1')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id, full_name = EXCLUDED.full_name;
-- Droits explicites (independants de la matrice des roles) : le chauffeur lit l'exploitation ;
-- le compte sans droit n'a ni exploitation ni maintenance.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d216-000000000001', 'trips', 'lecture'),
  ('00000000-0000-4000-d216-000000000007', 'trips', 'aucun'),
  ('00000000-0000-4000-d216-000000000007', 'maintenance', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d216-0000000000b1', 'TEST-D216-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d216-0000000000a1'),
  ('00000000-0000-4000-d216-0000000000b2', 'TEST-D216-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d216-0000000000a2');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id, profile_id) VALUES
  ('00000000-0000-4000-d216-0000000000d1', 'Chauffeur D216', 'TEST-D216-P1', 'C', '2030-01-01', '2020-01-01',
   '00000000-0000-4000-d216-0000000000a1', '00000000-0000-4000-d216-000000000001');
INSERT INTO public.iot_devices (id, device_id, device_type, type_appareil, api_key, status, site_id) VALUES
  ('00000000-0000-4000-d216-0000000000e1', 'TEST-D216-TAB1', 'telematic_unit', 'tablette', 'jeton-tablette-d216-0001', 'active', '00000000-0000-4000-d216-0000000000a1');
INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif) VALUES
  ('00000000-0000-4000-d216-0000000000e1', '00000000-0000-4000-d216-0000000000b1', 'tablette', now() - interval '1 day', 'Test D216');

SELECT set_config('t.immo', (SELECT count(*) FROM public.immobilisations)::text, true);
SELECT set_config('t.incidents', (SELECT count(*) FROM public.incidents)::text, true);
SELECT set_config('t.ot', (SELECT count(*) FROM public.maintenance_orders)::text, true);
SELECT set_config('t.interv', (SELECT count(*) FROM public.interventions_loueur)::text, true);

-- 1. Catalogue ------------------------------------------------------------------------------------
SELECT is((SELECT count(*)::int FROM public.evenements_types WHERE declarable_terrain AND declaration_libre AND type IN (
            'probleme_freinage', 'probleme_direction', 'probleme_pneumatique', 'probleme_electrique', 'probleme_moteur',
            'fuite', 'anomalie_securite', 'immobilisation_signalee')), 8, 'huit types techniques ajoutes, declarables');
SELECT is((SELECT count(*)::int FROM public.evenements_types WHERE declaration_libre AND type IN (
            'panne', 'accident', 'anomalie', 'probleme_chargement', 'observation')), 5, 'types libres existants conserves (APK 0.2.0 et 0.3.0)');
SELECT ok((SELECT libelle = 'Panne mecanique' AND module = 'maintenance' FROM public.evenements_types WHERE type = 'panne')
          AND (SELECT libelle = 'Autre anomalie' FROM public.evenements_types WHERE type = 'anomalie'),
  'panne = panne mecanique, anomalie = autre anomalie');
SELECT is((SELECT count(*)::int FROM public.evenements_types WHERE declaration_libre AND type IN (
            'ticket_pesee', 'releve_compteur', 'reception_carburant', 'immobilisation_debut', 'immobilisation_fin', 'etape_voyage',
            'pause_debut', 'pause_fin', 'arrivee_declaree', 'arret_prolonge')), 0, 'saisies structurees et types GPS hors declaration libre');
SELECT ok((SELECT qualification_requise FROM public.evenements_types WHERE type = 'immobilisation_signalee'),
  'immobilisation signalee : evenement a qualifier');

-- 2. Routage (decision du proprietaire du 2026-11-24) ---------------------------------------------
SELECT is(pg_temp.roles_regle('panne'), ARRAY['maintenance_chief', 'operations_manager'], 'panne mecanique -> maintenance et exploitation');
SELECT ok(pg_temp.roles_regle('probleme_freinage') = ARRAY['maintenance_chief', 'operations_manager']
          AND pg_temp.roles_regle('probleme_direction') = ARRAY['maintenance_chief', 'operations_manager']
          AND pg_temp.roles_regle('probleme_moteur') = ARRAY['maintenance_chief', 'operations_manager']
          AND pg_temp.roles_regle('probleme_electrique') = ARRAY['maintenance_chief', 'operations_manager']
          AND pg_temp.roles_regle('fuite') = ARRAY['maintenance_chief', 'operations_manager'],
  'freins, direction, moteur, electrique, fuite -> maintenance et exploitation');
SELECT is(pg_temp.roles_regle('probleme_pneumatique'), ARRAY['fleet_manager', 'maintenance_chief'], 'pneu -> parc et maintenance');
SELECT ok(pg_temp.roles_regle('accident') = ARRAY['director', 'operations_manager']
          AND pg_temp.roles_regle('anomalie_securite') = ARRAY['director', 'operations_manager'],
  'accident, securite -> exploitation et direction');
SELECT ok(pg_temp.roles_regle('immobilisation_signalee') = ARRAY['fleet_manager', 'maintenance_chief', 'operations_manager']
          AND pg_temp.roles_regle('immobilisation_debut') = ARRAY['fleet_manager', 'maintenance_chief', 'operations_manager'],
  'immobilisation (signalee et debut D-221) -> exploitation, maintenance et parc');
SELECT is(pg_temp.roles_regle('anomalie'), ARRAY['operations_manager'], 'autre anomalie -> exploitation');
SELECT ok((SELECT bool_and(r.ouvrir_dossier AND r.actif AND r.delai_prise_en_charge_minutes = p.delai_prise_en_charge_minutes
                           AND r.escalade_roles = p.escalade_roles)
             FROM public.regles_controle r JOIN public.centre_controle_priorites p ON p.priorite = r.priorite WHERE r.decision = 'D-216'),
  'regles D-216 : dossier ouvert, delais et escalade de la priorite (D-161)');

-- 3. Droits --------------------------------------------------------------------------------------
SELECT ok(NOT has_function_privilege('anon', 'public.declarer_evenement_compte(uuid, text, uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid)', 'EXECUTE')
          AND has_function_privilege('authenticated', 'public.declarer_evenement_compte(uuid, text, uuid, timestamptz, text, text, double precision, double precision, numeric, timestamptz, uuid)', 'EXECUTE'),
  'declaration par compte : authenticated seulement');
SELECT ok((SELECT prosecdef AND proconfig @> ARRAY['search_path=""'] FROM pg_proc WHERE oid = 'public.declarer_evenement_compte'::regproc),
  'declaration par compte : SECURITY DEFINER, search_path vide');
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'declarer_evenement_compte' AND actif),
  ARRAY['compte'], 'liste blanche hors ligne : declaration par compte, emetteur compte seul');

-- 4. Declaration par un compte -------------------------------------------------------------------
SELECT pg_temp.se_connecter(NULL);
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'fuite', '00000000-0000-4000-d216-0000000000b1', now())$$,
  '42501', NULL, 'sans compte : refus');
SELECT pg_temp.se_connecter('00000000-0000-4000-d216-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.client', gen_random_uuid()::text, true);
SELECT set_config('t.pneu', public.declarer_evenement_compte(current_setting('t.client')::uuid, 'probleme_pneumatique',
  '00000000-0000-4000-d216-0000000000b1', now() - interval '3 minutes', 'Pneu avant gauche degonfle')::text, true);
SELECT is(public.declarer_evenement_compte(current_setting('t.client')::uuid, 'probleme_pneumatique',
  '00000000-0000-4000-d216-0000000000b1', now() - interval '3 minutes', 'Renvoi')::text, current_setting('t.pneu'),
  'idempotence : meme client_id, meme evenement');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'ticket_pesee', '00000000-0000-4000-d216-0000000000b1', now())$$,
  '22023', NULL, 'saisie structuree refusee a la declaration libre');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'anomalie', '00000000-0000-4000-d216-0000000000b1', now())$$,
  '22023', NULL, 'autre anomalie sans description : refus');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'fuite', NULL, now())$$,
  '22023', NULL, 'camion requis');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'fuite', '00000000-0000-4000-d216-0000000000b2', now())$$,
  'P0002', NULL, 'camion hors perimetre du compte : introuvable');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'fuite', '00000000-0000-4000-d216-0000000000b1', now() + interval '1 hour')$$,
  '22023', NULL, 'heure de capture dans le futur : refus');
SELECT set_config('t.sync', public.synchroniser_saisies_mobile(jsonb_build_array(
  jsonb_build_object('client_id', 'd216-sync-1', 'fonction', 'declarer_evenement_compte', 'capture_le', now() - interval '2 minutes',
    'args', jsonb_build_object('p_client_id', gen_random_uuid(), 'p_type', 'immobilisation_signalee',
      'p_vehicle_id', '00000000-0000-4000-d216-0000000000b1', 'p_capture_le', now() - interval '2 minutes',
      'p_description', 'Camion arrete, ne redemarre pas'))))::text, true);
SELECT ok((current_setting('t.sync')::jsonb -> 0 ->> 'accuse') = 'accepte'
          AND (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id') IS NOT NULL,
  'file hors ligne du compte : declaration acceptee, resultat.id cible des photos');
SELECT pg_temp.se_connecter('00000000-0000-4000-d216-000000000007');
SELECT throws_ok($$SELECT public.declarer_evenement_compte(gen_random_uuid(), 'probleme_moteur', '00000000-0000-4000-d216-0000000000b1', now())$$,
  '42501', NULL, 'compte sans droit de lecture du module : refus');
RESET ROLE;
SELECT set_config('t.immo_ev', (current_setting('t.sync')::jsonb -> 0 -> 'resultat' ->> 'id'), true);

SELECT ok((SELECT type = 'probleme_pneumatique' AND source = 'chauffeur' AND statut = 'a_qualifier' AND gravite = 'moyenne'
             AND module = 'maintenance' AND vehicle_id = '00000000-0000-4000-d216-0000000000b1'
             AND site_id = '00000000-0000-4000-d216-0000000000a1' AND driver_id = '00000000-0000-4000-d216-0000000000d1'
             AND appareil_id IS NULL AND auteur = '00000000-0000-4000-d216-000000000001'
             AND emetteur = 'compte:00000000-0000-4000-d216-000000000001' AND donnees ->> 'emetteur_type' = 'compte'
             FROM public.evenements_operationnels WHERE id = current_setting('t.pneu')::uuid),
  'evenement a qualifier : camion, site du camion, chauffeur du compte, auteur, emetteur compte');
SELECT ok((SELECT count(*) = 1 FROM public.evenements_operationnels_journal WHERE evenement_id = current_setting('t.pneu')::uuid AND action = 'creation'),
  'creation journalisee');

-- 5. Dossier et notifications selon le type -------------------------------------------------------
SELECT ok((SELECT etat = 'a_qualifier' AND regle_id = (SELECT id FROM public.regles_controle WHERE code = 'probleme_pneumatique')
             FROM public.dossiers_controle WHERE evenement_id = current_setting('t.pneu')::uuid),
  'pneu : dossier a qualifier ouvert par la regle du type');
SELECT is(pg_temp.notifies(current_setting('t.pneu')), ARRAY['fleet_manager', 'maintenance_chief'],
  'pneu : notifies parc et maintenance du site, pas l''exploitation ni le declarant');
SELECT is(pg_temp.notifies(current_setting('t.immo_ev')), ARRAY['fleet_manager', 'maintenance_chief', 'operations_manager'],
  'immobilisation signalee : notifies exploitation, maintenance et parc du site');

-- 6. Declaration par la tablette (porte existante, signature inchangee) ---------------------------
SELECT pg_temp.tablette('jeton-tablette-d216-0001');
SET LOCAL ROLE anon;
SELECT set_config('t.frein', public.declarer_evenement_terrain(gen_random_uuid(), 'probleme_freinage', now() - interval '1 minute',
  'Pedale molle')::text, true);
SELECT set_config('t.panne', public.declarer_evenement_terrain(gen_random_uuid(), 'panne', now() - interval '1 minute')::text, true);
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'releve_compteur', now())$$,
  '22023', NULL, 'tablette : saisie structuree refusee a la declaration libre');
SELECT throws_ok($$SELECT public.declarer_evenement_terrain(gen_random_uuid(), 'type_inconnu', now())$$,
  '22023', NULL, 'tablette : type inconnu refuse');
SELECT is(public.appareil_synchroniser(jsonb_build_array(jsonb_build_object('client_id', 'd216-tab-1', 'fonction', 'declarer_evenement_compte',
  'args', jsonb_build_object('p_type', 'fuite')))) -> 0 ->> 'code', 'operation_interdite',
  'porte de la tablette : declaration par compte refusee');
RESET ROLE;
SELECT ok((SELECT type = 'probleme_freinage' AND gravite = 'critique' AND statut = 'a_qualifier'
             AND appareil_id = '00000000-0000-4000-d216-0000000000e1' AND vehicle_id = '00000000-0000-4000-d216-0000000000b1'
             FROM public.evenements_operationnels WHERE id = current_setting('t.frein')::uuid),
  'tablette : probleme de freinage accepte, critique, a qualifier');
SELECT ok((SELECT priorite = 'critique' FROM public.dossiers_controle WHERE evenement_id = current_setting('t.frein')::uuid)
          AND pg_temp.notifies(current_setting('t.frein')) = ARRAY['maintenance_chief', 'operations_manager'],
  'freinage : dossier critique, notifies maintenance et exploitation');
SELECT is(pg_temp.notifies(current_setting('t.panne')), ARRAY['maintenance_chief', 'operations_manager'],
  'panne mecanique de la tablette (code existant) : routage inchange');

-- 7. Aucune ecriture metier automatique ------------------------------------------------------------
SELECT ok((SELECT count(*) FROM public.immobilisations)::text = current_setting('t.immo')
          AND (SELECT count(*) FROM public.incidents)::text = current_setting('t.incidents')
          AND (SELECT count(*) FROM public.maintenance_orders)::text = current_setting('t.ot')
          AND (SELECT count(*) FROM public.interventions_loueur)::text = current_setting('t.interv'),
  'aucune immobilisation, aucun incident, aucun ordre de travail, aucune intervention creee');
SELECT is((SELECT status::text FROM public.vehicles WHERE id = '00000000-0000-4000-d216-0000000000b1'), 'active',
  'statut du camion inchange apres une immobilisation signalee');
SELECT ok((SELECT bool_and(objet_id IS NULL) FROM public.evenements_operationnels
            WHERE id IN (current_setting('t.pneu')::uuid, current_setting('t.immo_ev')::uuid, current_setting('t.frein')::uuid)),
  'declarations non rattachees a un objet metier (decision humaine)');

SELECT * FROM finish();
ROLLBACK;
