-- Tests (D-152) : administration securisee des appareils (migration
-- 20261202090000_appareils). Cles hachees, invitation a usage unique,
-- jeton haché, rotation, revocation, expiration, association exclusive,
-- remplacement trace, journal immuable, perimetre, note D-151. Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(48);

-- Regle D-151 testee note exigee (D-212 la rend facultative en production).
INSERT INTO public.settings (key, value) VALUES ('geoloc_note_exigee', '{"value": "true"}')
  ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d152-000000000001', 'chef.parc.d152@exemple.invalid'),
  ('00000000-0000-4000-d152-000000000002', 'lecteur.d152@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d152-0000000000a1', 'Mine S1 D152', 'mine'),
  ('00000000-0000-4000-d152-0000000000a2', 'Mine S2 D152', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d152-000000000001', 'operations_manager', 'Chef de parc D152', 'active', '00000000-0000-4000-d152-0000000000a1'),
  ('00000000-0000-4000-d152-000000000002', 'operations_manager', 'Lecteur S2 D152', 'active', '00000000-0000-4000-d152-0000000000a2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d152-000000000001', 'vehicles', 'ecriture'),
  ('00000000-0000-4000-d152-000000000001', 'drivers', 'ecriture'),
  ('00000000-0000-4000-d152-000000000002', 'vehicles', 'lecture')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d152-0000000000b1', 'TEST-D152-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d152-0000000000a1'),
  ('00000000-0000-4000-d152-0000000000b2', 'TEST-D152-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d152-0000000000a1');
INSERT INTO public.drivers (id, name, license_number, license_category, license_expiry, hire_date, site_id) VALUES
  ('00000000-0000-4000-d152-0000000000d1', 'Chauffeur D152', 'TEST-D152-P1', 'C', '2030-01-01', '2020-01-01', '00000000-0000-4000-d152-0000000000a1');

-- 1. Cles heritees : hachees, jamais en clair -------------------------------------
INSERT INTO public.iot_devices (device_id, device_type, vehicle_id, api_key, status) VALUES
  ('TEST-D152-H1', 'gps_tracker', NULL, 'cle-heritage-d152-0001', 'active');
SELECT is((SELECT api_key FROM public.iot_devices WHERE device_id = 'TEST-D152-H1'), NULL, 'cle ecrite par le service : effacee');
SELECT is((SELECT jeton_hash FROM public.iot_devices WHERE device_id = 'TEST-D152-H1'), public.appareil_hacher('cle-heritage-d152-0001'),
  'cle ecrite par le service : seul son hachage est conserve');
SELECT ok((SELECT jeton_expire_le > now() FROM public.iot_devices WHERE device_id = 'TEST-D152-H1'), 'cle heritee : expiration posee');
SELECT is((SELECT statut || '/' || type_appareil FROM public.iot_devices WHERE device_id = 'TEST-D152-H1'), 'actif/boitier_gps',
  'statut et type derives de l''heritage');
SELECT is((SELECT count(*)::int FROM public.iot_devices WHERE api_key IS NOT NULL), 0, 'aucune cle claire en base');
SELECT ok(NOT has_column_privilege('authenticated', 'public.iot_devices', 'jeton_hash', 'SELECT'), 'hachage du jeton non lisible');
SELECT ok(NOT has_function_privilege('anon', 'public.appareil_creer_invitation(text, uuid, text, integer, uuid)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_echanger_invitation(text, text, text, text, text, text)', 'EXECUTE')
          AND has_function_privilege('anon', 'public.appareil_authentifier(text)', 'EXECUTE'),
  'gestion fermee aux anonymes ; echange et verification ouverts a l''appareil');
SELECT is((SELECT count(*)::int FROM information_schema.role_table_grants WHERE grantee = 'authenticated'
            AND privilege_type IN ('INSERT', 'UPDATE', 'DELETE')
            AND table_name IN ('iot_devices', 'appareils_invitations', 'appareils_associations', 'appareils_evenements', 'notes_information_geoloc')), 0,
  'aucune ecriture directe du navigateur');

-- 2. Invitation -------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT * FROM public.appareil_creer_invitation('tablette', '00000000-0000-4000-d152-0000000000a2')$$, '42501', NULL,
  'lecture seule de la flotte : invitation refusee');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT * FROM public.appareil_creer_invitation('tablette', '00000000-0000-4000-d152-0000000000a2')$$, '42501', NULL,
  'chef de parc : invitation hors de son site refusee');
SELECT set_config('t.code1', code, true) FROM public.appareil_creer_invitation('tablette', '00000000-0000-4000-d152-0000000000a1', 'Tablette 1');
SELECT set_config('t.code2', code, true) FROM public.appareil_creer_invitation('tablette', '00000000-0000-4000-d152-0000000000a1', 'Tablette 2');
SELECT set_config('t.code3', code, true) FROM public.appareil_creer_invitation('tablette', '00000000-0000-4000-d152-0000000000a1', 'Expiree');
SELECT matches(current_setting('t.code1'), '^[A-Z2-9]{4}-[A-Z2-9]{4}-[A-Z2-9]{4}$', 'code affiche une seule fois, 12 caracteres');
RESET ROLE;
SELECT is((SELECT count(*)::int FROM public.appareils_invitations
            WHERE code_hash = public.appareil_hacher(replace(current_setting('t.code1'), '-', ''))), 1,
  'seul le hachage du code est conserve');
SELECT is((SELECT count(*)::int FROM public.appareils_evenements WHERE evenement = 'invitation'
            AND site_id = '00000000-0000-4000-d152-0000000000a1'), 3, 'invitations journalisees');
UPDATE public.appareils_invitations SET expire_le = now() - interval '1 minute'
 WHERE code_hash = public.appareil_hacher(replace(current_setting('t.code3'), '-', ''));

-- 3. Echange par l'application (sans session) -------------------------------------
SELECT pg_temp.se_connecter(NULL);
SET LOCAL ROLE anon;
SELECT throws_ok($$SELECT * FROM public.appareil_echanger_invitation('AAAA-BBBB-CCCC', 'TEST-D152-T1')$$, '28000', NULL, 'code inconnu refuse');
SELECT throws_ok(format('SELECT * FROM public.appareil_echanger_invitation(%L, %L)', current_setting('t.code3'), 'TEST-D152-T9'), '28000', NULL,
  'code expire refuse');
SELECT set_config('t.jeton1', jeton, true)
  FROM public.appareil_echanger_invitation(lower(current_setting('t.code1')), 'TEST-D152-T1', 'Tab A8', 'SN-1', '14', '1.0.0');
SELECT throws_ok(format('SELECT * FROM public.appareil_echanger_invitation(%L, %L)', current_setting('t.code1'), 'TEST-D152-T1B'), '28000', NULL,
  'code a usage unique');
SELECT set_config('t.jeton2', jeton, true) FROM public.appareil_echanger_invitation(current_setting('t.code2'), 'TEST-D152-T2');
SELECT is((SELECT identifiant_materiel || '/' || statut || '/' || coalesce(immatriculation, '-') FROM public.appareil_authentifier(current_setting('t.jeton1'))),
  'TEST-D152-T1/en_attente/-', 'jeton reconnu : appareil en attente, sans camion');
RESET ROLE;
SELECT is((SELECT jeton_hash FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), public.appareil_hacher(current_setting('t.jeton1')),
  'jeton stocke par son seul hachage');
SELECT ok((SELECT derniere_communication IS NOT NULL AND site_id = '00000000-0000-4000-d152-0000000000a1' FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'),
  'derniere communication et site de l''invitation enregistres');

-- 4. Association exclusive ----------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.appareil_associer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), '00000000-0000-4000-d152-0000000000b1', '')$$,
  '22023', NULL, 'motif obligatoire');
SELECT lives_ok($$SELECT public.appareil_associer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), '00000000-0000-4000-d152-0000000000b1', 'Mise en service')$$,
  'tablette 1 associee au camion C1');
SELECT throws_ok($$SELECT public.appareil_associer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T2'), '00000000-0000-4000-d152-0000000000b1', 'Deuxieme tablette')$$,
  '23P01', NULL, 'une seule tablette active par camion');
SELECT throws_ok($$INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif)
  VALUES ((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), '00000000-0000-4000-d152-0000000000b2', 'tablette', now(), 'x')$$,
  '42501', NULL, 'pas d''ecriture directe des associations');
RESET ROLE;
SELECT throws_ok($$INSERT INTO public.appareils_associations (appareil_id, vehicle_id, type_appareil, debut, motif)
  VALUES ((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), '00000000-0000-4000-d152-0000000000b2', 'tablette', now(), 'x')$$,
  '23P01', NULL, 'garde serveur : un appareil sur un seul camion a la fois, meme en ecriture directe');
SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true);
SET LOCAL ROLE anon;
SELECT is((SELECT immatriculation FROM public.appareil_authentifier(current_setting('t.jeton1'))), 'TEST-D152-C1',
  'verification du jeton : camion associe renvoye');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT lives_ok($$SELECT public.appareil_associer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), '00000000-0000-4000-d152-0000000000b2', 'Transfert vers C2')$$,
  'transfert de la tablette 1 vers C2');
SELECT is((SELECT string_agg(v.registration || ':' || (a.fin IS NULL)::text, ',' ORDER BY a.debut, a.cree_le)
             FROM public.appareils_associations a JOIN public.vehicles v ON v.id = a.vehicle_id
            WHERE a.appareil_id = (SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1')),
  'TEST-D152-C1:false,TEST-D152-C2:true', 'historique : association close sur C1, ouverte sur C2');
RESET ROLE;

-- 5. Rotation, diagnostic, suspension -----------------------------------------------
SELECT set_config('request.jwt.claim.sub', '', true), set_config('request.jwt.claims', '{}', true);
SET LOCAL ROLE anon;
SELECT set_config('t.jeton1b', jeton, true) FROM public.appareil_renouveler_jeton(current_setting('t.jeton1'));
SELECT throws_ok(format('SELECT * FROM public.appareil_authentifier(%L)', current_setting('t.jeton1')), '28000', NULL,
  'rotation : l''ancien jeton est refuse');
SELECT lives_ok(format('SELECT public.appareil_diagnostic(%L, 55, %L, NULL, %L)', current_setting('t.jeton1b'), '1.0.1', 'GPS indisponible'),
  'rotation : le nouveau jeton est accepte (diagnostic)');
RESET ROLE;
SELECT is((SELECT niveau_batterie || '/' || version_application || '/' || derniere_erreur FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'),
  '55.00/1.0.1/GPS indisponible', 'diagnostic enregistre');
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT public.appareil_suspendre((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), 'Ecran casse');
RESET ROLE;
SELECT throws_ok(format('SELECT * FROM public.appareil_authentifier(%L)', current_setting('t.jeton1b')), '28000', NULL,
  'appareil suspendu : jeton refuse');
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT public.appareil_reactiver((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'), 'Ecran remplace');

-- 6. Remplacement et revocation ---------------------------------------------------
SELECT lives_ok($$SELECT public.appareil_remplacer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T1'),
  (SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T2'), 'Tablette defectueuse')$$, 'remplacement de T1 par T2');
SELECT is((SELECT string_agg(device_id || ':' || statut || ':' || coalesce(vehicle_id::text, '-'), ',' ORDER BY device_id)
             FROM public.iot_devices WHERE device_id IN ('TEST-D152-T1', 'TEST-D152-T2')),
  'TEST-D152-T1:remplace:-,TEST-D152-T2:actif:00000000-0000-4000-d152-0000000000b2', 'remplacement : transfert trace sur le meme camion');
SELECT throws_ok($$SELECT public.appareil_revoquer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T2'), ' ')$$, '22023', NULL,
  'revocation sans motif refusee');
SELECT public.appareil_revoquer((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T2'), 'Tablette perdue');
RESET ROLE;
SELECT throws_ok(format('SELECT * FROM public.appareil_authentifier(%L)', current_setting('t.jeton2')), '28000', NULL,
  'revocation immediate : jeton refuse');
SELECT throws_ok(format('SELECT * FROM public.appareil_authentifier(%L)', current_setting('t.jeton1b')), '28000', NULL,
  'appareil remplace : jeton refuse');
SELECT is((SELECT motif FROM public.appareils_evenements WHERE evenement = 'revocation'
            AND appareil_id = (SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T2')), 'Tablette perdue',
  'revocation journalisee avec son motif');
SELECT is((SELECT count(*)::int FROM public.appareils_associations WHERE fin IS NULL
            AND appareil_id IN (SELECT id FROM public.iot_devices WHERE device_id LIKE 'TEST-D152-T%')), 0,
  'revocation : association close');

-- 6 bis. Appareil de la requete (raccordement lot 4) : en-tete seulement ----------
SELECT set_config('request.headers', '{}', true);
SELECT is(public.sync_appareil_authentifie(), NULL, 'sans en-tete X-SIGTB-Jeton : aucun appareil');
SELECT set_config('request.headers', json_build_object('x-sigtb-jeton', 'cle-heritage-d152-0001')::text, true);
SELECT is(public.sync_appareil_authentifie(), (SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-H1'),
  'jeton valide en en-tete : appareil reconnu par son hachage');
SELECT set_config('request.headers', json_build_object('x-sigtb-jeton', current_setting('t.jeton2'))::text, true);
SELECT is(public.sync_appareil_authentifie(), NULL, 'jeton d''un appareil revoque : aucun appareil');

-- 7. Expiration, journal immuable, perimetre -------------------------------------
UPDATE public.iot_devices SET jeton_expire_le = now() - interval '1 second' WHERE device_id = 'TEST-D152-H1';
SELECT set_config('request.headers', json_build_object('x-sigtb-jeton', 'cle-heritage-d152-0001')::text, true);
SELECT is(public.sync_appareil_authentifie(), NULL, 'jeton expire en en-tete : aucun appareil');
SELECT set_config('request.headers', '{}', true);
SELECT throws_ok($$SELECT * FROM public.appareil_authentifier('cle-heritage-d152-0001')$$, '28000', NULL, 'jeton expire refuse');
SELECT throws_ok($$UPDATE public.appareils_evenements SET motif = 'efface' WHERE evenement = 'revocation'$$, '42501', NULL,
  'journal des appareils immuable');
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_appareils WHERE identifiant_materiel LIKE 'TEST-D152-%'), 0,
  'compte du site S2 : aucun appareil du site S1');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_appareils WHERE identifiant_materiel LIKE 'TEST-D152-T%'), 2,
  'chef de parc du site S1 : appareils de son site visibles');

-- 8. Note d'information de geolocalisation (D-151) ---------------------------------
RESET ROLE;
INSERT INTO public.iot_devices (device_id, type_appareil, statut) VALUES ('TEST-D152-T3', 'tablette', 'en_attente');
SELECT throws_ok($$SELECT public.appareil_controler_chauffeur((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T3'), '00000000-0000-4000-d152-0000000000d1')$$,
  'P0001', NULL, 'tablette : chauffeur sans note signee refuse');
SELECT pg_temp.se_connecter('00000000-0000-4000-d152-000000000001');
SET LOCAL ROLE authenticated;
SELECT public.enregistrer_note_geolocalisation('00000000-0000-4000-d152-0000000000d1', 'v1', current_date);
RESET ROLE;
SELECT lives_ok($$SELECT public.appareil_controler_chauffeur((SELECT id FROM public.iot_devices WHERE device_id = 'TEST-D152-T3'), '00000000-0000-4000-d152-0000000000d1')$$,
  'tablette : chauffeur avec note signee accepte');

SELECT * FROM finish();
ROLLBACK;
