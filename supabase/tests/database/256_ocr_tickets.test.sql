-- Tests (D-243) : lecture OCR des tickets CBG (migration 20270113120000).
-- L'OCR propose, l'humain confirme : aucune ecriture directe, photo exigee,
-- controles serveur (net, camion, ticket connu, releve CBG), ecriture du
-- ticket par rattacher_ticket_cbg seulement, perimetre voyage_permis,
-- gabarits versionnes et immuables. Donnees fabriquees (periode 2001,
-- gabarit d'essai, pas un vrai ticket CBG). Tout est annule.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgtap WITH SCHEMA extensions;
SET LOCAL search_path = public, extensions;

CREATE FUNCTION pg_temp.se_connecter(p_id uuid) RETURNS void
LANGUAGE sql AS $$
  SELECT set_config('request.jwt.claim.sub', coalesce(p_id::text, ''), true),
         set_config('request.jwt.claims',
           CASE WHEN p_id IS NULL THEN '{}'
                ELSE json_build_object('sub', p_id, 'role', 'authenticated')::text END,
           true);
$$;

SELECT plan(47);

-- Structure et droits
SELECT has_table('public', 'ocr_gabarits', 'table des gabarits OCR');
SELECT has_table('public', 'lectures_ocr_tickets', 'table des lectures OCR');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.ocr_gabarits'::regclass), 'RLS active sur les gabarits');
SELECT ok((SELECT relrowsecurity FROM pg_class WHERE oid = 'public.lectures_ocr_tickets'::regclass), 'RLS active sur les lectures');
SELECT is((SELECT count(*)::int FROM unnest(ARRAY['anon', 'authenticated']) u,
                 unnest(ARRAY['public.ocr_gabarits', 'public.lectures_ocr_tickets']) t,
                 unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
            WHERE has_table_privilege(u, t, p)), 0, 'aucune ecriture directe des comptes');
SELECT is((SELECT count(*)::int FROM pg_policies WHERE schemaname = 'public'
            AND tablename IN ('ocr_gabarits', 'lectures_ocr_tickets') AND cmd <> 'SELECT'), 0, 'politiques de lecture seulement');
SELECT is((SELECT count(*)::int FROM unnest(ARRAY[
    'public.definir_gabarit_ocr(text, text, jsonb, text, text)',
    'public.enregistrer_lecture_ocr(uuid, uuid, uuid, text, text, numeric, jsonb)',
    'public.confirmer_lecture_ocr(uuid, jsonb, text)',
    'public.rejeter_lecture_ocr(uuid, text)']) f
  WHERE has_function_privilege('anon', f, 'EXECUTE') OR NOT has_function_privilege('authenticated', f, 'EXECUTE')), 0,
  'fonctions d''ecriture : authenticated seulement');
SELECT is((SELECT count(*)::int FROM unnest(ARRAY['public.controler_lecture_ocr(uuid, jsonb)', 'public.ocr_voyage_ecrivable(uuid)',
    'public.ocr_valeurs_proposees(jsonb)', 'public.ocr_refuser_mutation()']) f
  WHERE has_function_privilege('authenticated', f, 'EXECUTE') OR has_function_privilege('anon', f, 'EXECUTE')), 0,
  'fonctions internes fermees aux comptes');
SELECT is((SELECT count(*)::int FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosecdef
              AND p.proname IN ('definir_gabarit_ocr', 'enregistrer_lecture_ocr', 'confirmer_lecture_ocr', 'rejeter_lecture_ocr',
                                'controler_lecture_ocr', 'ocr_voyage_ecrivable')
              AND NOT (coalesce(p.proconfig, '{}') @> ARRAY['search_path=""'])), 0, 'SECURITY DEFINER avec search_path vide');
SELECT is((SELECT etat FROM public.ocr_gabarits WHERE code = 'essai-generique' AND version = 1), 'essai',
  'gabarit fourni : essai, non calibre');

-- Donnees
DELETE FROM public.settings WHERE key = 'controle_depart_exige';
UPDATE public.work_shifts SET is_active = false;
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-d243-000000000001', 'global.d243@exemple.invalid'),
  ('00000000-0000-4000-d243-000000000002', 'borne.d243@exemple.invalid'),
  ('00000000-0000-4000-d243-000000000003', 'sansdroit.d243@exemple.invalid');
INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-d243-0000000000a1', 'Mine D243', 'mine'),
  ('00000000-0000-4000-d243-0000000000a2', 'Depot CBG D243', 'depot'),
  ('00000000-0000-4000-d243-0000000000a3', 'Autre D243', 'mine');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-d243-000000000001', 'operations_manager', 'Global D243', 'active', NULL),
  ('00000000-0000-4000-d243-000000000002', 'operations_manager', 'Borne D243', 'active', '00000000-0000-4000-d243-0000000000a3'),
  ('00000000-0000-4000-d243-000000000003', 'driver', 'Sans droit D243', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau)
SELECT u, m, 'ecriture' FROM unnest(ARRAY['00000000-0000-4000-d243-000000000001', '00000000-0000-4000-d243-000000000002']::uuid[]) u,
       unnest(ARRAY['settings', 'trips']) m
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.droits_utilisateur (utilisateur, module, niveau) VALUES
  ('00000000-0000-4000-d243-000000000003', 'settings', 'aucun'),
  ('00000000-0000-4000-d243-000000000003', 'trips', 'aucun')
ON CONFLICT (utilisateur, module) DO UPDATE SET niveau = EXCLUDED.niveau;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, status, site_id) VALUES
  ('00000000-0000-4000-d243-0000000000b1', 'TEST-D243 1', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d243-0000000000a1'),
  ('00000000-0000-4000-d243-0000000000b2', 'TEST-D243 2', 'Test', 40, 'tipper', 'active', '00000000-0000-4000-d243-0000000000a1');
INSERT INTO public.trips (id, reference, planned_date, vehicle_id, departure_site_id, arrival_site_id, etat, net_weight) VALUES
  ('00000000-0000-4000-d243-000000000201', 'TEST-D243-DECH', '2001-06-11', '00000000-0000-4000-d243-0000000000b1',
   '00000000-0000-4000-d243-0000000000a1', '00000000-0000-4000-d243-0000000000a2', 'UNLOADING', 40),
  ('00000000-0000-4000-d243-000000000202', 'TEST-D243-LIV', '2001-06-11', '00000000-0000-4000-d243-0000000000b1',
   '00000000-0000-4000-d243-0000000000a1', '00000000-0000-4000-d243-0000000000a2', 'DELIVERED', 40),
  ('00000000-0000-4000-d243-000000000203', 'TEST-D243-LIV2', '2001-06-12', '00000000-0000-4000-d243-0000000000b1',
   '00000000-0000-4000-d243-0000000000a1', '00000000-0000-4000-d243-0000000000a2', 'DELIVERED', 40);
-- Photos : c1 et c2 deposees (voyages 201 et 202), c3 deposee sur 203,
-- c4 en attente (dépôt inacheve) sur 203.
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, statut, depose_par, confirme_le) VALUES
  ('00000000-0000-4000-d243-0000000000c1', 'voyage', '00000000-0000-4000-d243-000000000201', 'trips', '00000000-0000-4000-d243-0000000000a2',
   'test-d243/c1.jpg', 'c1.jpg', 'image/jpeg', 1000, 'deposee', '00000000-0000-4000-d243-000000000001', now()),
  ('00000000-0000-4000-d243-0000000000c2', 'voyage', '00000000-0000-4000-d243-000000000202', 'trips', '00000000-0000-4000-d243-0000000000a2',
   'test-d243/c2.jpg', 'c2.jpg', 'image/jpeg', 1000, 'deposee', '00000000-0000-4000-d243-000000000001', now()),
  ('00000000-0000-4000-d243-0000000000c3', 'voyage', '00000000-0000-4000-d243-000000000203', 'trips', '00000000-0000-4000-d243-0000000000a2',
   'test-d243/c3.jpg', 'c3.jpg', 'image/jpeg', 1000, 'deposee', '00000000-0000-4000-d243-000000000001', now());
INSERT INTO public.pieces_jointes (id, objet_type, objet_id, module, site_id, chemin, nom, type_mime, taille, statut, depose_par) VALUES
  ('00000000-0000-4000-d243-0000000000c4', 'voyage', '00000000-0000-4000-d243-000000000203', 'trips', '00000000-0000-4000-d243-0000000000a2',
   'test-d243/c4.jpg', 'c4.jpg', 'image/jpeg', 1000, 'en_attente', '00000000-0000-4000-d243-000000000001');
-- Releve CBG officiel (fabrique) portant le ticket TEST-D243-T2 : net 36 t.
INSERT INTO public.releves_cbg (id, reference, periode_debut, periode_fin, site_id) VALUES
  ('00000000-0000-4000-d243-0000000000e1', 'TEST-D243-REL', '2001-06-01', '2001-06-30', '00000000-0000-4000-d243-0000000000a2');
INSERT INTO public.releves_cbg_lignes (releve_id, rang, ticket, date_pesee, immatriculation, brut, tare, net) VALUES
  ('00000000-0000-4000-d243-0000000000e1', 1, 'TEST-D243-T2', '2001-06-11', 'TEST-D243 1', 50, 14, 36);

CREATE TEMP TABLE r (cle text PRIMARY KEY, v jsonb) ON COMMIT DROP;
GRANT ALL ON r TO PUBLIC;

-- Gabarits
SELECT pg_temp.se_connecter('00000000-0000-4000-d243-000000000003');
SELECT throws_ok($$SELECT public.definir_gabarit_ocr('test-d243', 'Gabarit D243', '{"champs":{}}')$$,
  '42501', NULL, 'gabarit : reserve a l''administration');
SELECT pg_temp.se_connecter('00000000-0000-4000-d243-000000000001');
SELECT throws_ok($$SELECT public.definir_gabarit_ocr('test-d243', 'Gabarit D243', '{"champs":{"poids":{}}}')$$,
  '22023', NULL, 'gabarit : champ inconnu refuse');
SELECT throws_ok($$SELECT public.definir_gabarit_ocr('test-d243', 'Gabarit D243', '{"champs":{"ticket":{"zone":{"gauche":0,"haut":0,"largeur":2,"hauteur":0.1}}}}')$$,
  '22023', NULL, 'gabarit : zone hors de l''image refusee');
SELECT lives_ok($$SELECT public.definir_gabarit_ocr('test-d243', 'Gabarit D243', '{"champs":{"ticket":{"regex":"N\\s*([0-9]+)"}}}')$$,
  'gabarit : version 1 definie');
SELECT lives_ok($$SELECT public.definir_gabarit_ocr('test-d243', 'Gabarit D243 calibre', '{"champs":{"ticket":{"regex":"T([0-9]+)"}}}', 'calibre')$$,
  'gabarit : version 2 definie');
SELECT is((SELECT version FROM public.v_ocr_gabarits_actifs WHERE code = 'test-d243'), 2, 'la derniere version est la version active');
SELECT throws_ok($$UPDATE public.ocr_gabarits SET libelle = 'modifie' WHERE code = 'test-d243'$$,
  '42501', NULL, 'gabarit immuable (meme pour le proprietaire de la table)');

-- Enregistrement de la proposition
SELECT throws_ok($$SELECT public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000201', NULL,
  '00000000-0000-4000-d243-0000000000c2', 'essai', NULL, 80, '{}')$$,
  '22023', NULL, 'photo d''un autre voyage refusee');
SELECT throws_ok($$SELECT public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000203', NULL,
  '00000000-0000-4000-d243-0000000000c4', 'essai', NULL, 80, '{}')$$,
  '22023', NULL, 'photo au depot inacheve refusee');
SELECT throws_ok($$SELECT public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000201', NULL,
  '00000000-0000-4000-d243-0000000000c1', 'essai', NULL, 80, '{"poids":{"valeur":"1"}}')$$,
  '22023', NULL, 'champ propose inconnu refuse');
SELECT throws_ok($$SELECT public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000201', NULL,
  '00000000-0000-4000-d243-0000000000c1', 'essai', NULL, 80, '{"brut":{"valeur":52}}')$$,
  '22023', NULL, 'valeur proposee non textuelle refusee');
INSERT INTO r SELECT 'l1', public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000201',
  (SELECT id FROM public.ocr_gabarits WHERE code = 'essai-generique' AND version = 1),
  '00000000-0000-4000-d243-0000000000c1', 'tesseract.js 7.0.0 (essai)', 'texte fabrique', 72,
  '{"ticket":{"valeur":"TEST-D243-T1","confiance":90},"brut":{"valeur":"52400","confiance":70},
    "tare":{"valeur":"14300","confiance":65},"net":{"valeur":"38000","confiance":60},"unite":{"valeur":"kg","confiance":90},
    "immatriculation":{"valeur":"TEST-D243 1","confiance":80},"date":{"valeur":null,"confiance":null}}');
SELECT is((SELECT statut FROM public.lectures_ocr_tickets WHERE id = (SELECT (v ->> 'id')::uuid FROM r WHERE cle = 'l1')), 'propose',
  'lecture enregistree au statut propose');
SELECT is((SELECT e ->> 'niveau' FROM r, jsonb_array_elements(r.v -> 'controles') e WHERE r.cle = 'l1' AND e ->> 'code' = 'net_coherent'),
  'bloquant', 'controle : net lu different de brut - tare');
SELECT is((SELECT e ->> 'niveau' FROM r, jsonb_array_elements(r.v -> 'controles') e WHERE r.cle = 'l1' AND e ->> 'code' = 'immatriculation'),
  'ok', 'controle : camion du voyage reconnu (espaces et casse ignores)');
SELECT is((SELECT e ->> 'niveau' FROM r, jsonb_array_elements(r.v -> 'controles') e WHERE r.cle = 'l1' AND e ->> 'code' = 'releve_cbg'),
  'attention', 'controle : ticket absent des releves CBG signale');
SELECT is((SELECT count(*)::int FROM public.tickets_pesee_cbg WHERE trip_id = '00000000-0000-4000-d243-000000000201'), 0,
  'la proposition n''ecrit aucun ticket');

-- Confirmation
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T1","mesure_le":"2001-06-11T10:00:00Z","brut":"52400","tare":"14300","net":"38000","unite":"kg"}')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l1')), '22023', NULL, 'confirmation refusee tant que le net est incoherent');
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T1","mesure_le":"2001-06-11T10:00:00Z","brut":"52400","tare":"14300"}')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l1')), '22023', NULL, 'unite a confirmer explicitement (jamais supposee)');
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T1","mesure_le":"2001-06-11T10:00:00Z","brut":"52400","tare":"14300","unite":"kg","immatriculation":"TEST-D243 2"}')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l1')), '22023', NULL, 'camion different sans motif refuse');
SELECT pg_temp.se_connecter('00000000-0000-4000-d243-000000000002');
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T1","mesure_le":"2001-06-11T10:00:00Z","brut":"52400","tare":"14300","unite":"kg"}')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l1')), 'P0002', 'Voyage introuvable', 'hors perimetre : confirmation refusee');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.lectures_ocr_tickets WHERE trip_id = '00000000-0000-4000-d243-000000000201'), 0,
  'hors perimetre : lecture invisible');
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-d243-000000000001');
INSERT INTO r SELECT 't1', to_jsonb(public.confirmer_lecture_ocr((SELECT (v ->> 'id')::uuid FROM r WHERE cle = 'l1'),
  '{"ticket":"TEST-D243-T1","mesure_le":"2001-06-11T10:00:00Z","brut":"52400","tare":"14300","net":"38100","unite":"kg","immatriculation":"TEST-D243 1"}'));
SET CONSTRAINTS public.garde_reception_cbg DEFERRED;
SELECT is((SELECT (brut, tare, origine)::text FROM public.tickets_pesee_cbg WHERE id = (SELECT (v #>> '{}')::uuid FROM r WHERE cle = 't1')),
  '(52.400,14.300,reception)', 'ticket cree par rattacher_ticket_cbg, kg convertis en tonnes');
SELECT is((SELECT etat FROM public.trips WHERE id = '00000000-0000-4000-d243-000000000201'), 'WEIGHED_IN', 'voyage pese a la reception');
SELECT is((SELECT (statut, champs_corriges)::text FROM public.lectures_ocr_tickets WHERE id = (SELECT (v ->> 'id')::uuid FROM r WHERE cle = 'l1')),
  '(confirme,{net})', 'lecture confirmee, champ corrige trace');
SELECT ok((SELECT valeurs_confirmees ->> 'net' = '38100' AND champs_proposes -> 'net' ->> 'valeur' = '38000'
             FROM public.lectures_ocr_tickets WHERE id = (SELECT (v ->> 'id')::uuid FROM r WHERE cle = 'l1')),
  'valeurs proposees et confirmees conservees cote a cote');
SELECT ok((SELECT document_ref LIKE 'Lecture OCR %' FROM public.tickets_pesee_cbg WHERE id = (SELECT (v #>> '{}')::uuid FROM r WHERE cle = 't1')),
  'le ticket renvoie a la lecture et a la photo');
SELECT throws_ok(format($$SELECT public.rejeter_lecture_ocr(%L, 'trop tard')$$, (SELECT v ->> 'id' FROM r WHERE cle = 'l1')),
  '22023', NULL, 'lecture decidee : plus de rejet');
SELECT throws_ok(format($$DELETE FROM public.lectures_ocr_tickets WHERE id = %L$$, (SELECT v ->> 'id' FROM r WHERE cle = 'l1')),
  '42501', NULL, 'lecture jamais supprimee');

-- Voyage livre : motif obligatoire (rattacher_ticket_cbg), ticket deja connu, concordance au releve
INSERT INTO r SELECT 'l2', public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000202', NULL,
  '00000000-0000-4000-d243-0000000000c2', 'essai', NULL, NULL, '{"ticket":{"valeur":"TEST-D243-T1"}}');
SELECT is((SELECT e ->> 'niveau' FROM r, jsonb_array_elements(r.v -> 'controles') e WHERE r.cle = 'l2' AND e ->> 'code' = 'ticket'),
  'bloquant', 'controle : ticket deja rattache a un autre voyage');
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T2","mesure_le":"2001-06-11T12:00:00Z","brut":"50","tare":"14","unite":"t"}')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l2')), '22023', NULL, 'voyage livre : motif obligatoire (controle de rattacher_ticket_cbg)');
SELECT lives_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T2","mesure_le":"2001-06-11T12:00:00Z","brut":"50","tare":"14","unite":"t"}', 'Ticket photographie apres la livraison')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l2')), 'voyage livre : confirmation motivee');
SELECT is((SELECT e ->> 'niveau' FROM public.lectures_ocr_tickets x, jsonb_array_elements(x.controles_confirmes) e
            WHERE x.id = (SELECT (v ->> 'id')::uuid FROM r WHERE cle = 'l2') AND e ->> 'code' = 'releve_cbg'),
  'ok', 'controle : concordant avec le releve CBG importe');

-- Rejet
INSERT INTO r SELECT 'l3', public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000203', NULL,
  '00000000-0000-4000-d243-0000000000c3', 'essai', 'illisible', 12, '{}');
SELECT throws_ok(format($$SELECT public.confirmer_lecture_ocr(%L, '{"ticket":"TEST-D243-T3","mesure_le":"2999-01-01T00:00:00Z","brut":"50","tare":"14","unite":"t"}', 'motif')$$,
  (SELECT v ->> 'id' FROM r WHERE cle = 'l3')), '22023', NULL, 'heure de pesee dans le futur refusee (rattacher_ticket_cbg)');
SELECT throws_ok(format($$SELECT public.rejeter_lecture_ocr(%L, 'non')$$, (SELECT v ->> 'id' FROM r WHERE cle = 'l3')),
  '22023', NULL, 'rejet sans motif suffisant refuse');
SELECT lives_ok(format($$SELECT public.rejeter_lecture_ocr(%L, 'Photo floue, ticket illisible')$$, (SELECT v ->> 'id' FROM r WHERE cle = 'l3')),
  'rejet motive');
SELECT is((SELECT count(*)::int FROM public.tickets_pesee_cbg WHERE trip_id = '00000000-0000-4000-d243-000000000203'), 0,
  'le rejet n''ecrit aucun ticket');

-- Sans droit
SELECT pg_temp.se_connecter('00000000-0000-4000-d243-000000000003');
SELECT throws_ok($$SELECT public.enregistrer_lecture_ocr('00000000-0000-4000-d243-000000000203', NULL,
  '00000000-0000-4000-d243-0000000000c3', 'essai', NULL, NULL, '{}')$$, '42501', NULL, 'sans droit voyages : enregistrement refuse');

SELECT * FROM finish();
ROLLBACK;
