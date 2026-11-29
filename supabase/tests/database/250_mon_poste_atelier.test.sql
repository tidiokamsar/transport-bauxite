-- Tests (D-240) : cloture du poste avec consignes structurees et reprise au poste
-- suivant ; demandes d'intervention interne a l'atelier KOGON (creation,
-- idempotence, perimetre, prise en charge, transformation en ordre de travail,
-- rejet, orientation vers le loueur, aucune suppression, pieces, file hors
-- ligne). Migration 20270113090000_mon_poste_atelier. Tout est annule en fin.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

SELECT plan(42);

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.headers', '{}', true),
         set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}' ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END, true);
$$;
GRANT EXECUTE ON FUNCTION pg_temp.se_connecter(uuid) TO anon, authenticated;

INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d240-000000000001', 'chef.poste.d240@exemple.invalid'),
  ('00000000-0000-4000-d240-000000000002', 'atelier.d240@exemple.invalid'),
  ('00000000-0000-4000-d240-000000000003', 'terrain.d240@exemple.invalid'),
  ('00000000-0000-4000-d240-000000000004', 'sans.droit.d240@exemple.invalid'),
  ('00000000-0000-4000-d240-000000000005', 'atelier.port.d240@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d240-0000000000a1', 'Mine D240', 'mine'),
  ('00000000-0000-4000-d240-0000000000a2', 'Port D240', 'depot');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d240-000000000001', 'operations_manager', 'Chef de poste D240', 'active', NULL),
  ('00000000-0000-4000-d240-000000000002', 'maintenance_chief', 'Atelier D240', 'active', NULL),
  ('00000000-0000-4000-d240-000000000003', 'accountant', 'Terrain D240', 'active', NULL),
  ('00000000-0000-4000-d240-000000000004', 'accountant', 'Sans droit D240', 'active', NULL),
  ('00000000-0000-4000-d240-000000000005', 'maintenance_chief', 'Atelier port D240', 'active', '00000000-0000-4000-d240-0000000000a2')
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
-- Terrain : lit la flotte, n'ecrit pas la maintenance ; sans droit : ni flotte ni maintenance.
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d240-000000000003', 'vehicles', 'lecture'),
  ('00000000-0000-4000-d240-000000000003', 'maintenance', 'aucun'),
  ('00000000-0000-4000-d240-000000000003', 'trips', 'aucun'),
  ('00000000-0000-4000-d240-000000000004', 'vehicles', 'aucun'),
  ('00000000-0000-4000-d240-000000000004', 'maintenance', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.work_shifts (id, name, display_name, start_time, end_time, shift_order) VALUES
  ('00000000-0000-4000-d240-0000000000e1', 'test_jour_d240', 'Jour D240', '06:00', '18:00', 93),
  ('00000000-0000-4000-d240-0000000000e2', 'test_nuit_d240', 'Nuit D240', '18:00', '06:00', 94);
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d240-0000000000b1', 'TEST-D240-C1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d240-0000000000a1'),
  ('00000000-0000-4000-d240-0000000000b2', 'TEST-D240-C2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d240-0000000000a1');

-- 1. Socle et droits ---------------------------------------------------------------------------------------
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.demandes_atelier'::regclass)
          AND (SELECT relrowsecurity FROM pg_class WHERE oid = 'public.demandes_atelier_journal'::regclass)
          AND NOT has_table_privilege('authenticated', 'public.demandes_atelier', 'INSERT,UPDATE,DELETE')
          AND NOT has_table_privilege('authenticated', 'public.demandes_atelier_journal', 'INSERT,UPDATE,DELETE'),
  'RLS active, aucune ecriture directe');
SELECT is((SELECT count(*)::int FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
            AND p.proname IN ('cloturer_poste_consignes', 'creer_demande_atelier', 'prendre_en_charge_demande_atelier',
                              'transformer_demande_atelier', 'rejeter_demande_atelier', 'orienter_demande_atelier_loueur',
                              'demande_atelier_a_traiter', 'postes_reprendre_consignes', 'demande_atelier_lisible')
            AND p.prosecdef AND p.proconfig @> ARRAY['search_path=""']), 9, 'SECURITY DEFINER avec search_path vide');
SELECT ok(NOT has_function_privilege('anon', 'public.creer_demande_atelier(text, uuid, text, text, text, timestamptz, boolean, double precision, double precision, numeric, timestamptz, uuid, uuid)', 'EXECUTE')
          AND NOT has_function_privilege('authenticated', 'public.demande_atelier_a_traiter(uuid, integer)', 'EXECUTE')
          AND NOT has_function_privilege('anon', 'public.cloturer_poste_consignes(uuid, text, uuid[], text, text, text, text, integer)', 'EXECUTE'),
  'anon exclu, verrou interne ferme aux comptes');
SELECT is((SELECT emetteurs FROM public.sync_operations_autorisees WHERE fonction = 'creer_demande_atelier' AND actif AND decision = 'D-240'),
  ARRAY['compte'], 'liste blanche hors ligne : emetteur compte seul');
SELECT is((SELECT count(*)::int FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname = 'creer_demande_atelier'), 1,
  'une seule signature (exigence de la porte de synchronisation)');

-- 2. Cloture structuree et reprise au poste suivant ---------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.p1', public.ouvrir_poste(current_date, '00000000-0000-4000-d240-0000000000e1', '00000000-0000-4000-d240-0000000000a1')::text, true);
SELECT throws_ok($$SELECT public.cloturer_poste_consignes(current_setting('t.p1')::uuid, '  ', NULL, NULL, ' ')$$,
  '22023', NULL, 'cloture sans aucun champ refusee');
SELECT throws_ok($$SELECT public.cloturer_poste_consignes(current_setting('t.p1')::uuid, 'RAS', ARRAY[gen_random_uuid()], NULL, NULL)$$,
  '22023', NULL, 'camion indisponible inconnu refuse');
SELECT throws_ok($$SELECT public.cloturer_poste_consignes(current_setting('t.p1')::uuid, 'RAS', NULL, NULL, NULL, NULL, NULL, 999)$$,
  '40001', NULL, 'version perimee refusee (cloturer_shift)');
SELECT ok((SELECT (r ->> 'consignes_sortie') LIKE 'Points d''attention : Piste nord degradee%'
             AND (r ->> 'consignes_sortie') LIKE '%Camions indisponibles : TEST-D240-C1, TEST-D240-C2%'
             AND (r ->> 'consignes_sortie') LIKE '%Consignes de securite : Vitesse 20 km/h%'
             AND (r ->> 'consignes_sortie') NOT LIKE '%Remarque%'
           FROM (SELECT public.cloturer_poste_consignes(current_setting('t.p1')::uuid, ' Piste nord degradee ',
                   ARRAY['00000000-0000-4000-d240-0000000000b2', '00000000-0000-4000-d240-0000000000b1', '00000000-0000-4000-d240-0000000000b1']::uuid[],
                   'Vitesse 20 km/h', '  ', 'Production normale') AS r) x),
  'cloture : texte compose des champs renseignes, camions dedoublonnes et tries');
RESET ROLE;
SELECT ok((SELECT statut = 'cloture' AND rapport = 'Production normale'
             AND consignes_sortie_detail ->> 'points_attention' = 'Piste nord degradee'
             AND jsonb_array_length(consignes_sortie_detail -> 'camions_indisponibles') = 2
             AND consignes_sortie_detail -> 'remarque' = 'null'::jsonb
           FROM public.postes WHERE id = current_setting('t.p1')::uuid),
  'poste clos, detail structure enregistre (champ vide = null)');
SELECT throws_ok($$SELECT public.cloturer_poste_consignes(current_setting('t.p1')::uuid, 'RAS', NULL, NULL, NULL)$$,
  NULL, NULL, 'un poste clos ne se recloture pas');
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000001');
SET LOCAL ROLE authenticated;
SELECT set_config('t.p2', public.ouvrir_poste(current_date, '00000000-0000-4000-d240-0000000000e2', '00000000-0000-4000-d240-0000000000a1')::text, true);
RESET ROLE;
SELECT ok((SELECT consignes_recues LIKE '%Points d''attention : Piste nord degradee%'
             AND consignes_recues_detail ->> 'poste_source' = current_setting('t.p1')
             AND consignes_recues_detail ->> 'consignes_securite' = 'Vitesse 20 km/h'
             AND jsonb_array_length(consignes_recues_detail -> 'camions_indisponibles') = 2
           FROM public.postes WHERE id = current_setting('t.p2')::uuid),
  'poste suivant : texte et detail structure repris du poste clos');
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.cloturer_poste_consignes(current_setting('t.p2')::uuid, 'RAS', NULL, NULL, NULL)$$,
  '42501', NULL, 'cloture refusee sans ecriture sur l''exploitation');
RESET ROLE;

-- 3. Creation d'une demande d'atelier -------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000004');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.creer_demande_atelier('cli-x', '00000000-0000-4000-d240-0000000000b1', 'freinage', 'elevee', 'Pedale molle', now())$$,
  '42501', NULL, 'creation refusee sans lecture flotte ni maintenance');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$SELECT public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'inconnue', 'elevee', 'Pedale molle', now())$$,
  '22023', NULL, 'categorie hors liste refusee');
SELECT throws_ok($$SELECT public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'freinage', 'elevee', 'abc', now())$$,
  '22023', NULL, 'description trop courte refusee');
SELECT throws_ok($$SELECT public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'freinage', 'elevee', 'Pedale molle', now() + interval '1 hour')$$,
  '22023', NULL, 'constat dans le futur refuse');
SELECT throws_ok($$SELECT public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'freinage', 'elevee', 'Pedale molle', now(), false, 9.5, NULL)$$,
  '22023', NULL, 'latitude sans longitude refusee');
SELECT set_config('t.d1', public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'freinage', 'elevee',
  ' Pedale de frein molle ', now() - interval '10 minutes', true, 10.5, -13.7, 8, now() - interval '10 minutes')::text, true);
SELECT is(public.creer_demande_atelier('cli-a', '00000000-0000-4000-d240-0000000000b1', 'moteur', 'faible', 'Renvoi de la file', now())::text,
  current_setting('t.d1'), 'idempotence : meme client_id, meme demande');
SELECT ok((SELECT numero ~ '^DIA-[0-9]{4}-[0-9]{5}$' AND statut = 'nouvelle' AND description = 'Pedale de frein molle' AND immobilisant
             AND latitude = 10.5 AND site_id = '00000000-0000-4000-d240-0000000000a1' AND demande_par = '00000000-0000-4000-d240-000000000003'
           FROM public.demandes_atelier WHERE id = current_setting('t.d1')::uuid),
  'demande : numero, constat, position, site du camion, demandeur');
SELECT is((SELECT count(*)::int FROM public.v_demandes_atelier WHERE id = current_setting('t.d1')::uuid), 1, 'le demandeur lit sa demande');
SELECT throws_ok($$SELECT public.prendre_en_charge_demande_atelier(current_setting('t.d1')::uuid)$$,
  '42501', NULL, 'le terrain ne traite pas la demande');
SELECT set_config('t.d2', public.creer_demande_atelier('cli-b', '00000000-0000-4000-d240-0000000000b2', 'eclairage', 'faible', 'Feu arriere casse', now())::text, true);
SELECT set_config('t.d3', public.creer_demande_atelier('cli-c', '00000000-0000-4000-d240-0000000000b2', 'hydraulique', 'critique', 'Verin de benne qui fuit', now())::text, true);
SELECT set_config('t.d4', public.creer_demande_atelier(NULL, '00000000-0000-4000-d240-0000000000b2', 'autre', 'moyenne', 'Bruit au demarrage', now())::text, true);
SELECT is((SELECT journal.action FROM public.demandes_atelier_journal journal WHERE journal.demande_id = current_setting('t.d1')::uuid), 'creation',
  'journal : creation');
RESET ROLE;

-- 4. Perimetre de l'atelier -------------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000005');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.demandes_atelier WHERE id = current_setting('t.d1')::uuid), 0, 'atelier d''un autre site : demande invisible');
SELECT throws_ok($$SELECT public.prendre_en_charge_demande_atelier(current_setting('t.d1')::uuid)$$,
  'P0002', NULL, 'atelier d''un autre site : traitement refuse');
RESET ROLE;

-- 5. Traitement par l'atelier ----------------------------------------------------------------------------------
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.v_demandes_atelier WHERE vehicle_id IN ('00000000-0000-4000-d240-0000000000b1', '00000000-0000-4000-d240-0000000000b2')),
  4, 'l''atelier lit les demandes de son perimetre');
SELECT throws_ok($$SELECT public.prendre_en_charge_demande_atelier(current_setting('t.d1')::uuid, NULL, 99)$$,
  '40001', NULL, 'prise en charge : version perimee refusee');
SELECT is(public.prendre_en_charge_demande_atelier(current_setting('t.d1')::uuid, 'Vu au parc'), 2, 'prise en charge : nouvelle version');
SELECT throws_ok($$SELECT public.prendre_en_charge_demande_atelier(current_setting('t.d1')::uuid)$$,
  '22023', NULL, 'deja prise en charge');
SELECT throws_ok($$SELECT public.transformer_demande_atelier(current_setting('t.d1')::uuid, '  ')$$,
  '22023', NULL, 'transformation sans titre refusee');
SELECT set_config('t.o1', public.transformer_demande_atelier(current_setting('t.d1')::uuid, 'Reprise du freinage')::text, true);
SELECT ok((SELECT m.vehicle_id = '00000000-0000-4000-d240-0000000000b1' AND m.status = 'open' AND m.workshop = 'internal'
             AND m.maintenance_type = 'corrective' AND m.priority = 'high' AND m.title = 'Reprise du freinage'
             AND m.description LIKE 'Pedale de frein molle%' AND m.site_id = '00000000-0000-4000-d240-0000000000a1'
           FROM public.maintenance_orders m WHERE m.id = current_setting('t.o1')::uuid),
  'ordre de travail cree : camion, atelier interne, priorite deduite de la gravite, constat repris');
SELECT ok((SELECT statut = 'transformee' AND ordre_travail_id = current_setting('t.o1')::uuid AND traite_par = '00000000-0000-4000-d240-000000000002'
           FROM public.demandes_atelier WHERE id = current_setting('t.d1')::uuid),
  'demande transformee et rattachee a l''ordre');
SELECT throws_ok($$SELECT public.rejeter_demande_atelier(current_setting('t.d1')::uuid, 'Trop tard pour rejeter')$$,
  '22023', NULL, 'demande traitee : plus de changement');
SELECT throws_ok($$SELECT public.rejeter_demande_atelier(current_setting('t.d2')::uuid, 'non')$$,
  '22023', NULL, 'rejet sans motif suffisant refuse');
SELECT lives_ok($$SELECT public.rejeter_demande_atelier(current_setting('t.d2')::uuid, 'Doublon de la demande precedente')$$, 'rejet motive');
SELECT lives_ok($$SELECT public.orienter_demande_atelier_loueur(current_setting('t.d3')::uuid, 'Verin sous garantie Neemba : immobilisation et demande au loueur')$$,
  'orientation vers le loueur motivee');
SELECT is((SELECT array_agg(statut ORDER BY numero) FROM public.demandes_atelier WHERE id IN (current_setting('t.d2')::uuid, current_setting('t.d3')::uuid)),
  ARRAY['rejetee', 'orientee_loueur'], 'issues : rejetee, orientee vers le loueur (aucun ordre KOGON)');
SELECT is((SELECT count(*)::int FROM public.interventions_loueur WHERE vehicle_id = '00000000-0000-4000-d240-0000000000b2'), 0,
  'orientation : aucune intervention du loueur creee automatiquement');
RESET ROLE;

-- 6. Aucune suppression, journal immuable, pieces -------------------------------------------------------------------
SELECT throws_ok($$DELETE FROM public.demandes_atelier WHERE id = current_setting('t.d4')::uuid$$,
  '42501', NULL, 'suppression refusee meme hors RLS');
SELECT throws_ok($$UPDATE public.demandes_atelier_journal SET motif = 'x' WHERE demande_id = current_setting('t.d1')::uuid$$,
  '42501', NULL, 'journal immuable');
SELECT pg_temp.se_connecter('00000000-0000-4000-d240-000000000002');
SET LOCAL ROLE authenticated;
SELECT ok((public.enregistrer_piece_jointe('demande_atelier', current_setting('t.d4')::uuid, 'photo.jpg', 'image/jpeg', 1000) ->> 'chemin')
            LIKE 'demande_atelier/%', 'photo deposee par l''atelier sur la demande');
SELECT ok(public.piece_objet_lisible('demande_atelier', current_setting('t.d4')::uuid), 'piece lisible selon la regle de la demande');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
