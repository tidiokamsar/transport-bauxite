-- Tests T2-07 et T2-09 (D-200 proposee) : documents d'engin et cuves de
-- carburant par fonctions serveur. Droit refuse, perimetre de site, liste
-- blanche, motif exige, solde nul avant desactivation, journal ecrit et
-- borne au perimetre. Tout est annule.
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

SELECT plan(26);

INSERT INTO public.sites (id, name, type) VALUES
  ('00000000-0000-4000-b140-0000000000a1', 'Mine T140', 'mine'),
  ('00000000-0000-4000-b140-0000000000a2', 'Port T140', 'port');
INSERT INTO auth.users (id, email) VALUES
  ('00000000-0000-4000-b140-000000000001', 'direction.t140@exemple.invalid'),
  ('00000000-0000-4000-b140-000000000002', 'borne.t140@exemple.invalid'),
  ('00000000-0000-4000-b140-000000000003', 'comptable.t140@exemple.invalid');
INSERT INTO public.profiles (id, role, full_name, status, site_id) VALUES
  ('00000000-0000-4000-b140-000000000001', 'director', 'Direction T140', 'active', NULL),
  ('00000000-0000-4000-b140-000000000002', 'director', 'Direction bornee T140', 'active', '00000000-0000-4000-b140-0000000000a1'),
  ('00000000-0000-4000-b140-000000000003', 'accountant', 'Comptable T140', 'active', NULL)
ON CONFLICT (id) DO UPDATE SET role = EXCLUDED.role, status = EXCLUDED.status, site_id = EXCLUDED.site_id;
INSERT INTO public.vehicles (id, registration, brand_model, capacity_tonnes, vehicle_type, site_id) VALUES
  ('00000000-0000-4000-b140-0000000000e1', 'T140-A', 'Camion T140', 40, 'tipper', '00000000-0000-4000-b140-0000000000a1'),
  ('00000000-0000-4000-b140-0000000000e2', 'T140-B', 'Camion T140', 40, 'tipper', '00000000-0000-4000-b140-0000000000a2');

SELECT ok(NOT has_function_privilege('anon', 'public.definir_document_vehicule(uuid, jsonb, text)', 'execute'),
  'anon n''execute pas definir_document_vehicule');
SELECT ok(NOT has_function_privilege('anon', 'public.changer_statut_stockage_carburant(uuid, boolean, text)', 'execute'),
  'anon n''execute pas changer_statut_stockage_carburant');

-- Droit refuse (comptable : lecture seule sur la flotte et le carburant).
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000003');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e1","document_type":"insurance","document_name":"Assurance"}'::jsonb) $$,
  '42501', NULL, 'sans ecriture flotte : document refuse');
SELECT throws_ok($$ SELECT public.definir_stockage_carburant(NULL,
  '{"code":"C140","libelle":"Cuve","type":"cuve_fixe","site_id":"00000000-0000-4000-b140-0000000000a1","capacite_litres":1000}'::jsonb) $$,
  '42501', NULL, 'sans ecriture carburant : cuve refusee');
RESET ROLE;

-- Documents : creation, liste blanche, motif, archivage.
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d140 AS SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e1","document_type":"insurance","document_name":"Assurance 2001","issue_date":"2001-01-01","expiry_date":"2001-12-31"}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e1","document_type":"insurance","document_name":"X","status":"archived"}'::jsonb) $$,
  '42501', NULL, 'statut non saisissable (liste blanche)');
SELECT throws_ok($$ SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e1","document_type":"insurance","document_name":"X","issue_date":"2001-06-01","expiry_date":"2001-01-01"}'::jsonb) $$,
  '22023', 'Echeance anterieure a la date d''emission', 'echeance avant emission refusee');
SELECT throws_ok($$ SELECT public.definir_document_vehicule((SELECT id FROM d140), '{"reference_number":"POL-1"}'::jsonb) $$,
  '22023', 'Motif obligatoire pour modifier un document d''engin enregistre', 'modification sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_document_vehicule((SELECT id FROM d140), '{"reference_number":"POL-1"}'::jsonb, 'Numero de police recu') $$,
  'modification motivee');
SELECT throws_ok($$ SELECT public.archiver_document_vehicule((SELECT id FROM d140), ' ') $$,
  '22023', NULL, 'archivage sans motif refuse');
SELECT lives_ok($$ SELECT public.archiver_document_vehicule((SELECT id FROM d140), 'Police remplacee') $$, 'archivage motive');
SELECT throws_ok($$ SELECT public.definir_document_vehicule((SELECT id FROM d140), '{"notes":"x"}'::jsonb, 'Correction') $$,
  '22023', 'Document archive : il ne se modifie plus', 'document archive fige');
RESET ROLE;
SELECT is((SELECT status || '|' || reference_number || '|' || (uploaded_by = '00000000-0000-4000-b140-000000000001')::text
             FROM public.vehicle_documents WHERE id = (SELECT id FROM d140)), 'archived|POL-1|true',
  'document archive, reference enregistree, auteur pose par le serveur');
SELECT is((SELECT string_agg(operation || ':' || coalesce(motif, '-'), ',' ORDER BY le) FROM public.journal_referentiels
            WHERE table_cible = 'vehicle_documents' AND ligne_id = (SELECT id FROM d140)::text),
  'creation:-,modification:Numero de police recu,archivage:Police remplacee', 'journal du document avec motifs');

-- Perimetre : profil borne au site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e2","document_type":"insurance","document_name":"Autre site"}'::jsonb) $$,
  '42501', NULL, 'profil borne : document d''un engin d''un autre site refuse');
SELECT throws_ok($$ SELECT public.definir_stockage_carburant(NULL,
  '{"code":"C140B","libelle":"Cuve port","type":"cuve_fixe","site_id":"00000000-0000-4000-b140-0000000000a2","capacite_litres":1000}'::jsonb) $$,
  '42501', NULL, 'profil borne : cuve d''un autre site refusee');
CREATE TEMP TABLE c140 AS SELECT public.definir_stockage_carburant(NULL,
  '{"code":"C140A","libelle":"Cuve mine","type":"cuve_fixe","site_id":"00000000-0000-4000-b140-0000000000a1","capacite_litres":5000}'::jsonb) AS id;
SELECT throws_ok($$ SELECT public.definir_stockage_carburant((SELECT id FROM c140), '{"site_id":"00000000-0000-4000-b140-0000000000a2"}'::jsonb, 'Deplacement') $$,
  '42501', NULL, 'site d''une cuve fige (liste blanche)');
SELECT throws_ok($$ SELECT public.definir_stockage_carburant((SELECT id FROM c140), '{"seuil_alerte_litres":500}'::jsonb) $$,
  '22023', NULL, 'modification de cuve sans motif refusee');
SELECT lives_ok($$ SELECT public.definir_stockage_carburant((SELECT id FROM c140), '{"seuil_alerte_litres":500}'::jsonb, 'Seuil fixe par l''exploitation') $$,
  'modification de cuve motivee');
SELECT throws_ok($$ SELECT public.changer_statut_stockage_carburant((SELECT id FROM c140), false, NULL) $$,
  '22023', NULL, 'desactivation sans motif refusee');
RESET ROLE;

-- Solde non nul : desactivation refusee (inventaire d'ouverture valide sur
-- une seconde cuve, pose hors API).
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000002');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE c140s AS SELECT public.definir_stockage_carburant(NULL,
  '{"code":"C140S","libelle":"Cuve pleine","type":"cuve_fixe","site_id":"00000000-0000-4000-b140-0000000000a1","capacite_litres":5000}'::jsonb) AS id;
RESET ROLE;
SELECT pg_temp.se_connecter(NULL);
INSERT INTO public.inventaires_carburant (id, stockage_id, date_mesure, volume_mesure, methode_mesure, statut)
VALUES ('00000000-0000-4000-b140-0000000000f1', (SELECT id FROM c140s), '2001-01-02T08:00:00Z', 1200, 'jauge', 'valide');
INSERT INTO public.mouvements_carburant (stockage_id, type, variation, date_mouvement, inventaire_id, statut)
VALUES ((SELECT id FROM c140s), 'ajustement_inventaire', 1200, '2001-01-02T08:00:00Z', '00000000-0000-4000-b140-0000000000f1', 'valide');
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000002');
SET LOCAL ROLE authenticated;
SELECT throws_ok($$ SELECT public.changer_statut_stockage_carburant((SELECT id FROM c140s), false, 'Cuve vidangee') $$,
  '22023', NULL, 'desactivation refusee tant que le solde n''est pas nul');
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'stockages_carburant' AND ligne_id = (SELECT id FROM c140)::text),
  2, 'profil borne : journal de sa cuve lisible (creation, modification)');
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'vehicle_documents' AND ligne_id = (SELECT id FROM d140)::text),
  3, 'profil borne : journal d''un document de son site lisible');
-- Cuve sans solde (aucun inventaire valide) : desactivation motivee acceptee.
SELECT lives_ok($$ SELECT public.changer_statut_stockage_carburant((SELECT id FROM c140), false, 'Cuve vidangee') $$,
  'desactivation motivee a solde nul');
RESET ROLE;
SELECT is((SELECT actif FROM public.stockages_carburant WHERE id = (SELECT id FROM c140)), false, 'cuve inactive');
SELECT is((SELECT cree_par FROM public.stockages_carburant WHERE id = (SELECT id FROM c140)),
  '00000000-0000-4000-b140-000000000002'::uuid, 'auteur de la cuve pose par le serveur');

-- Journal borne : un document d'un engin du site B n'est pas lisible du site A.
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000001');
SET LOCAL ROLE authenticated;
CREATE TEMP TABLE d140b AS SELECT public.definir_document_vehicule(NULL,
  '{"vehicle_id":"00000000-0000-4000-b140-0000000000e2","document_type":"registration","document_name":"Carte grise B"}'::jsonb) AS id;
RESET ROLE;
SELECT pg_temp.se_connecter('00000000-0000-4000-b140-000000000002');
SET LOCAL ROLE authenticated;
SELECT is((SELECT count(*)::int FROM public.journal_referentiels WHERE table_cible = 'vehicle_documents' AND ligne_id = (SELECT id FROM d140b)::text),
  0, 'profil borne : journal d''un document d''un autre site illisible');
RESET ROLE;

SELECT * FROM finish();
ROLLBACK;
